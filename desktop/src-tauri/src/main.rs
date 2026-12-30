#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod profiles;
mod server;

use profiles::{
    evaluate_navigation, is_bundled_ui_url, may_open_in_browser, plan_switch, NavigationDecision,
    ProfileStore, RemoteProfileRecord, RuntimeSnapshot, ServerMode, ServerProfile, SwitchPlan,
};
use serde::Serialize;
use server::{
    check_health, configure_rails_cmd, exit_reason, judge_exit, load_or_create_secret, read_tail,
    resolve_ruby_and_app, stopped_message, Control, ExitVerdict, ExitWatch, Exited, Lifecycle,
    ServerProcess, STOP_TIMEOUT,
};
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::menu::{Menu, MenuBuilder, MenuItemBuilder, SubmenuBuilder};
use tauri::{AppHandle, Manager, RunEvent, State, WebviewWindowBuilder};
use url::Url;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

const MENU_SWITCH_SERVER: &str = "switch_server";
const MENU_RELOAD_VIEW: &str = "reload_view";
const MENU_QUIT: &str = "quit_datum";
const LOCAL_START_TIMEOUT: Duration = Duration::from_secs(60);

struct RuntimeState {
    store: ProfileStore,
    lifecycle: Arc<Lifecycle>,
    child: Option<ServerProcess>,
    /// Port of the bundled local server this app started, once it is listening.
    local_port: Option<u16>,

    /// The origin the webview last reached successfully.
    active_origin: Option<String>,
    /// Bumped on every switch; background work from an older switch gives up.
    generation: u64,
    status_message: String,
    last_error: Option<String>,
    /// The local server stopped on its own; the failure screen says so.
    server_stopped: bool,
    /// Where the window was when the local server stopped, to go back to
    /// once it has started again.
    resume_url: Option<Url>,
    bundled_ui_base: String,
}

#[derive(Clone)]
struct AppState {
    runtime: Arc<Mutex<RuntimeState>>,
    config_path: PathBuf,
    app_data_dir: PathBuf,
    lifecycle: Arc<Lifecycle>,
    /// Set once quitting has begun, so the exit it asks for goes through.
    quitting: Arc<AtomicBool>,
}

#[derive(Debug, Clone, Serialize)]
struct DesktopStateSnapshot {
    profiles: Vec<ServerProfile>,
    /// Saved servers whose address is no longer accepted.
    rejected_profiles: Vec<RemoteProfileRecord>,
    /// The person has still to choose a server: show the list, open nothing.
    choice_pending: bool,
    active_profile_id: String,
    active_profile: ServerProfile,
    active_origin: Option<String>,
    local_running: bool,
    status_message: String,
    last_error: Option<String>,
    server_stopped: bool,
}

impl AppState {
    // A failed disk write must leave the current profile and navigation policy intact.
    fn edit_store<T>(
        &self,
        edit: impl FnOnce(&mut ProfileStore) -> Result<T, String>,
    ) -> Result<T, String> {
        let mut rt = self.runtime.lock().unwrap();
        rt.store.change_and_save(&self.config_path, edit)
    }

    fn snapshot(&self) -> DesktopStateSnapshot {
        let rt = self.runtime.lock().expect("runtime mutex poisoned");
        let active_profile = rt.store.active_profile();
        DesktopStateSnapshot {
            profiles: rt.store.all_profiles(),
            rejected_profiles: rt.store.rejected_profiles.clone(),
            choice_pending: rt.store.choice_pending,
            active_profile_id: active_profile.id.clone(),
            active_profile,
            active_origin: rt.active_origin.clone(),
            local_running: rt.local_port.is_some(),
            status_message: rt.status_message.clone(),
            last_error: rt.last_error.clone(),
            server_stopped: rt.server_stopped,
        }
    }

    fn bundled_ui_url(&self, query: Option<&str>) -> Url {
        let base = self
            .runtime
            .lock()
            .map(|rt| rt.bundled_ui_base.clone())
            .unwrap_or_else(|_| default_bundled_ui_base().to_string());
        let trimmed = base.trim_end_matches('/');
        let full = match query {
            Some(q) if !q.is_empty() => format!("{trimmed}/index.html?{q}"),
            _ => format!("{trimmed}/index.html"),
        };
        Url::parse(&full).expect("valid bundled UI URL")
    }
}

/// The app data and config folders. A debug build takes both from
/// `DATUM_DESKTOP_DIR` when it is set, so it can run beside a real workspace.
fn app_dirs(handle: &AppHandle) -> tauri::Result<(PathBuf, PathBuf)> {
    #[cfg(debug_assertions)]
    if let Some(dir) = std::env::var_os("DATUM_DESKTOP_DIR") {
        let dir = PathBuf::from(dir);
        return Ok((dir.clone(), dir));
    }
    Ok((
        handle.path().app_data_dir()?,
        handle.path().app_config_dir()?,
    ))
}

fn focus_main_window(handle: &AppHandle) {
    if let Some(win) = handle.get_webview_window("main") {
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
}

/// Starts quitting: hides the windows, stops the local server in the
/// background, giving it up to STOP_TIMEOUT to finish its requests and stop
/// Solid Queue, and exits once it has stopped. False when there is nothing
/// to wait for, or quitting has already begun: the exit may go ahead.
fn begin_quit(handle: &AppHandle) -> bool {
    let state = handle.state::<AppState>();
    if state.quitting.swap(true, Ordering::SeqCst) {
        return false;
    }
    {
        let mut rt = state.runtime.lock().unwrap();
        rt.cancel_pending();
        rt.stop_local();
    }
    if state.lifecycle.stops.wait_idle(Duration::ZERO) {
        return false;
    }
    for win in handle.webview_windows().values() {
        let _ = win.hide();
    }
    let lifecycle = Arc::clone(&state.lifecycle);
    let handle = handle.clone();
    thread::spawn(move || {
        lifecycle
            .stops
            .wait_idle(STOP_TIMEOUT + Duration::from_secs(2));
        handle.exit(0);
    });
    true
}

fn default_bundled_ui_base() -> &'static str {
    if cfg!(target_os = "windows") {
        "http://tauri.localhost"
    } else {
        "tauri://localhost"
    }
}

// ---------------------------------------------------------------------------
// Remote servers
// ---------------------------------------------------------------------------

/// Checks that a remote origin answers before the webview goes there, so an
/// unreachable server shows datum's recovery screen instead of a blank
/// browser error page.
fn probe_remote_origin(origin: &str) -> Result<(), String> {
    let parsed = Url::parse(origin).map_err(|e| format!("The server URL is not valid: {e}."))?;
    let host = parsed
        .host_str()
        .ok_or_else(|| "The server URL has no hostname.".to_string())?;
    let port = parsed
        .port_or_known_default()
        .ok_or_else(|| "The server URL has no port.".to_string())?;

    // url keeps IPv6 hosts bracketed; the resolver wants them bare.
    let lookup_host = host.trim_start_matches('[').trim_end_matches(']');
    let addrs: Vec<_> = (lookup_host, port)
        .to_socket_addrs()
        .map_err(|e| format!("Could not look up {host}: {e}."))?
        .collect();
    if addrs.is_empty() {
        return Err(format!("No network address was found for {host}."));
    }

    let mut last_err = None;
    let mut connected = None;
    for addr in addrs {
        match TcpStream::connect_timeout(&addr, Duration::from_secs(5)) {
            Ok(stream) => {
                connected = Some(stream);
                break;
            }
            Err(e) => last_err = Some(e),
        }
    }

    let Some(mut stream) = connected else {
        let detail = last_err
            .map(|e| e.to_string())
            .unwrap_or_else(|| "connection failed".to_string());
        return Err(format!("Could not reach {origin} ({detail})."));
    };

    // Plain http (localhost and 127.0.0.1 only): confirm an HTTP server answers.
    // For https the TLS handshake happens in the webview; a TCP connect is
    // enough to tell "offline" from "online".
    if parsed.scheme() == "http" {
        let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(3)));
        let host_header = match parsed.port() {
            Some(p) => format!("{host}:{p}"),
            None => host.to_string(),
        };
        let req = format!("GET /up HTTP/1.1\r\nHost: {host_header}\r\nConnection: close\r\n\r\n");
        if let Err(e) = stream.write_all(req.as_bytes()) {
            return Err(format!(
                "Connected to {origin}, but the request failed: {e}."
            ));
        }
        let mut buf = [0u8; 64];
        match stream.read(&mut buf) {
            Ok(n) if n > 0 => {
                if !String::from_utf8_lossy(&buf[..n]).starts_with("HTTP/") {
                    return Err(format!("{origin} did not answer as a web server."));
                }
            }
            Ok(_) => return Err(format!("{origin} closed the connection without answering.")),
            Err(e) => return Err(format!("{origin} did not answer in time: {e}.")),
        }
    }

    Ok(())
}

fn open_external_url(url: &Url) {
    if !may_open_in_browser(url) {
        return;
    }

    // The URL is one argument to the opener, never part of a shell string.
    #[cfg(target_os = "macos")]
    {
        let _ = Command::new("open").arg(url.as_str()).spawn();
    }
    #[cfg(target_os = "linux")]
    {
        let _ = Command::new("xdg-open").arg(url.as_str()).spawn();
    }
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new("rundll32");
        cmd.args(["url.dll,FileProtocolHandler", url.as_str()])
            .creation_flags(CREATE_NO_WINDOW);
        let _ = cmd.spawn();
    }
}

// ---------------------------------------------------------------------------
// Webview helpers
// ---------------------------------------------------------------------------

fn js_string(s: &str) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "\"\"".to_string())
}

fn update_window_title(handle: &AppHandle, profile: &ServerProfile) {
    if let Some(win) = handle.get_webview_window("main") {
        let title = match profile.mode {
            ServerMode::Local => "Datum".to_string(),
            ServerMode::Remote => format!("Datum — {}", profile.name),
        };
        let _ = win.set_title(&title);
    }
}

fn navigate_webview(handle: &AppHandle, url: &Url) {
    if let Some(win) = handle.get_webview_window("main") {
        let _ = win.navigate(url.clone());
    }
}

/// Status and errors are drawn by the bundled UI. If the webview is showing a
/// server page, go back to the bundled UI; on load it reads the state and
/// shows the latest status or error itself.
fn show_in_bundled_ui(handle: &AppHandle, state: &AppState, js: &str) {
    let Some(win) = handle.get_webview_window("main") else {
        return;
    };
    let on_bundled_ui = win.url().map(|u| is_bundled_ui_url(&u)).unwrap_or(false);
    if on_bundled_ui {
        let _ = win.eval(js);
    } else {
        let _ = win.navigate(state.bundled_ui_url(None));
    }
}

impl RuntimeState {
    // A switch can interrupt either db:prepare or Puma startup.
    fn cancel_pending(&mut self) {
        self.generation = self.generation.wrapping_add(1);
        if self.local_port.is_none() {
            self.stop_local();
        }
    }

    /// Stops the local server gently on another thread, so the window never
    /// waits for it; the next start waits until it has stopped.
    fn stop_local(&mut self) {
        self.local_port = None;
        if let Some(child) = self.child.take() {
            self.lifecycle.stop_in_background(child);
        }
    }
}

fn activate_profile(handle: AppHandle, state: AppState, target: ServerProfile) {
    update_window_title(&handle, &target);
    let (generation, snapshot) = {
        let mut rt = state.runtime.lock().unwrap();
        rt.cancel_pending();
        let snapshot = RuntimeSnapshot {
            local_port: rt.local_port,
        };
        rt.active_origin = None;
        if target.mode == ServerMode::Remote {
            rt.stop_local();
        }
        rt.last_error = None;
        rt.server_stopped = false;
        rt.status_message = match &target.url {
            Some(origin) => format!("Connecting to {origin}…"),
            None => "Starting Local Workspace…".into(),
        };
        (rt.generation, snapshot)
    };
    show_in_bundled_ui(&handle, &state, "window.__setStatus?.('Connecting…')");
    thread::spawn(move || {
        // The navigation guard needs the runtime lock even while /up is slow.
        let healthy =
            target.mode == ServerMode::Local && snapshot.local_port.is_some_and(check_health);
        let result = plan_switch(&snapshot, &target, healthy).and_then(|plan| match plan {
            SwitchPlan::ReuseLocal { port, origin } => Ok((Some(port), origin)),
            SwitchPlan::StartLocal => start_local(&handle, &state, generation)
                .map(|port| (Some(port), format!("http://127.0.0.1:{port}"))),
            SwitchPlan::ConnectRemote { origin } => {
                probe_remote_origin(&origin)?;
                Ok((None, origin))
            }
        });

        // Serialize completion with native menu events and the switcher commands.
        let app = handle.clone();
        let _ = handle.run_on_main_thread(move || {
            let mut rt = state.runtime.lock().unwrap();
            if rt.generation != generation {
                return;
            }
            // A server that went away between answering and now is not used.
            let gone = |rt: &RuntimeState| {
                rt.child
                    .as_ref()
                    .is_none_or(|child| child.exited().is_some())
            };
            let result = match result {
                Ok((Some(_), _)) if gone(&rt) => Err(stopped_message(None)),
                other => other,
            };
            match result {
                Ok((port, origin)) => {
                    rt.local_port = port;
                    rt.active_origin = Some(origin.clone());
                    rt.status_message = format!("Connected to {}.", target.name);
                    let resumed = rt.resume_url.take();
                    let url = resume_target(resumed.clone(), &origin);
                    if resumed.is_some() {
                        state
                            .lifecycle
                            .log(&format!("back where the window was: {}", url.path()));
                    }
                    drop(rt);
                    navigate_webview(&app, &url);
                }
                Err(message) => {
                    rt.stop_local();
                    rt.last_error = Some(message.clone());
                    drop(rt);
                    show_in_bundled_ui(
                        &app,
                        &state,
                        &format!("window.__showError?.({})", js_string(&message)),
                    );
                }
            }
        });
    });
}

fn start_local(handle: &AppHandle, state: &AppState, generation: u64) -> Result<u16, String> {
    let app_data_dir = &state.app_data_dir;
    let lifecycle = Arc::clone(&state.lifecycle);
    let resource_dir = handle.path().resource_dir().map_err(|e| e.to_string())?;
    let data_dir = lifecycle.data_dir.clone();
    let tmp_dir = app_data_dir.join("tmp");
    let log_path = lifecycle.log_path.clone();
    let log_dir = log_path.parent().unwrap_or(app_data_dir).to_path_buf();
    for dir in [&data_dir, &tmp_dir, &log_dir] {
        fs::create_dir_all(dir).map_err(|e| format!("Could not prepare {}: {e}", dir.display()))?;
    }
    let (ruby_bin, app_dir) = resolve_ruby_and_app(&resource_dir)?;
    let current = || {
        let rt = state.runtime.lock().unwrap();
        if rt.generation != generation {
            return Err("Startup cancelled".to_string());
        }
        Ok(rt)
    };
    let secret = {
        let mut rt = current()?;
        rt.stop_local();
        load_or_create_secret(app_data_dir)?
    };

    // Never start beside a server that is still stopping, or one an earlier
    // run of the app left behind on this data folder.
    if !lifecycle
        .stops
        .wait_idle(STOP_TIMEOUT + Duration::from_secs(5))
    {
        return Err("The previous local server is still stopping. Try again.".into());
    }
    drop(current()?);
    lifecycle.stop_leftover();
    let port = lifecycle.choose_port()?;
    drop(current()?);

    let spawn = |mut cmd: Command, control: Option<Control>, is_server: bool| {
        let (app, watched) = (handle.clone(), state.clone());
        configure_rails_cmd(
            &mut cmd, &ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port,
        );
        if let Ok(f) = OpenOptions::new().create(true).append(true).open(&log_path) {
            if let Ok(f2) = f.try_clone() {
                cmd.stdout(Stdio::from(f)).stderr(Stdio::from(f2));
            }
        }
        // Publish the handle before a switch can advance the generation.
        let mut rt = current()?;
        let child = cmd
            .spawn()
            .map_err(|e| format!("Failed launching Ruby: {e}"))?;
        let process = if is_server {
            ServerProcess::watch(child, control, true, move |pid, watch, exited| {
                let handle = app.clone();
                let _ = app.run_on_main_thread(move || {
                    server_exited(&handle, &watched, pid, &watch, &exited);
                });
            })
        } else {
            ServerProcess::new(child, control, false)
        };
        if is_server {
            lifecycle.record(&process, port);
        }
        rt.child = Some(process);
        Ok::<(), String>(())
    };
    let poll = || {
        Ok::<_, String>(
            current()?
                .child
                .as_ref()
                .ok_or("Missing Ruby process")?
                .exited(),
        )
    };

    let mut prep = Command::new(&ruby_bin);
    prep.args(["bin/rails", "db:prepare"]);
    spawn(prep, None, false)?;
    loop {
        if let Some(exited) = poll()? {
            if !exited.success {
                return Err(format!(
                    "Database setup failed ({}). See {}",
                    exited.status,
                    log_path.display()
                ));
            }
            break;
        }
        thread::sleep(Duration::from_millis(100));
    }

    let mut srv = Command::new(&ruby_bin);
    // Invoke Puma directly instead of `bin/rails server` so
    // Rails::Server#create_tmp_directories never attempts to mkdir
    // inside the read-only .app bundle (Errno::EROFS on macOS).
    srv.arg("-r")
        .arg("bundler/setup")
        .arg("-e")
        .arg("load Gem.bin_path('puma', 'puma')")
        .arg("--")
        .arg("-C")
        .arg("config/puma.rb")
        .arg("-b")
        .arg(format!("tcp://127.0.0.1:{port}"))
        .arg("-e")
        .arg("production")
        .arg("--pidfile")
        .arg(tmp_dir.join("server.pid"));
    // Windows has no SIGTERM: the app asks Puma's control app, on loopback
    // with a random token, to stop instead.
    let control = if cfg!(windows) {
        let control = Control::new()?;
        srv.arg("--control-url")
            .arg(format!("tcp://127.0.0.1:{}", control.port))
            .arg("--control-token")
            .arg(&control.token);
        Some(control)
    } else {
        None
    };

    spawn(srv, control, true)?;
    let deadline = Instant::now() + LOCAL_START_TIMEOUT;
    while Instant::now() < deadline {
        if let Some(exited) = poll()? {
            return Err(format!(
                "Datum stopped during startup ({}). See {}",
                exited.status,
                log_path.display()
            ));
        }
        if check_health(port) {
            lifecycle.remember_port(port);
            lifecycle.log(&format!("the local server is ready on port {port}"));
            return Ok(port);
        }
        thread::sleep(Duration::from_millis(250));
    }
    Err(format!(
        "Timed out waiting for Datum on port {port}. See {}",
        log_path.display()
    ))
}

/// Where to go once connected: back where the window was when the local
/// server stopped, if that was on this origin; otherwise the origin itself.
fn resume_target(resume: Option<Url>, origin: &str) -> Url {
    let home = Url::parse(origin).expect("validated origin");
    match resume {
        Some(url) if url.origin() == home.origin() => url,
        _ => home,
    }
}

/// Runs on the main thread when the local server exits, for whatever reason.
/// Only an exit nobody asked for while the window used the server is
/// reported: the window goes to the failure screen, whose Retry starts the
/// server again (on the same port, once what it left behind has stopped) and
/// returns to the page the person was on.
fn server_exited(
    handle: &AppHandle,
    state: &AppState,
    pid: u32,
    watch: &Arc<ExitWatch>,
    exited: &Exited,
) {
    let mut rt = state.runtime.lock().unwrap();
    let current = rt.child.as_ref().is_some_and(|child| child.is(watch));
    let verdict = judge_exit(
        current,
        rt.local_port.is_some(),
        state.quitting.load(Ordering::SeqCst),
    );
    if verdict != ExitVerdict::Unexpected {
        return;
    }
    let lifecycle = Arc::clone(&state.lifecycle);
    let reason = exit_reason(&read_tail(&lifecycle.log_path, 64 * 1024));
    let message = stopped_message(reason.as_deref());
    let was_at = handle
        .get_webview_window("main")
        .and_then(|win| win.url().ok())
        .filter(|url| !is_bundled_ui_url(url));
    lifecycle.log(&format!(
        "the local server (pid {pid}) stopped on its own ({}); the window says so{}",
        exited.status,
        was_at
            .as_ref()
            .map(|url| format!(" (it was on {})", url.path()))
            .unwrap_or_default()
    ));
    rt.child = None;
    rt.local_port = None;
    rt.active_origin = None;
    rt.generation = rt.generation.wrapping_add(1);
    rt.resume_url = was_at;
    rt.last_error = Some(message.clone());
    rt.server_stopped = true;
    drop(rt);
    lifecycle.clean_up_after(pid);
    show_in_bundled_ui(
        handle,
        state,
        &format!("window.__showError?.({})", js_string(&message)),
    );
}

/// SIGTERM (`kill`, `killall`), SIGINT (Ctrl-C in a terminal) and SIGHUP (its
/// terminal closed) quit the way the Quit menu does: the server is asked to
/// stop and given up to STOP_TIMEOUT before the app exits.
#[cfg(unix)]
fn quit_on_signals(handle: &AppHandle) -> std::io::Result<()> {
    use signal_hook::consts::{SIGHUP, SIGINT, SIGTERM};
    let mut signals = signal_hook::iterator::Signals::new([SIGTERM, SIGINT, SIGHUP])?;
    let handle = handle.clone();
    thread::spawn(move || {
        for signal in signals.forever() {
            handle.state::<AppState>().lifecycle.log(&format!(
                "asked to quit (signal {signal}); quitting as Quit does"
            ));
            let app = handle.clone();
            let _ = handle.run_on_main_thread(move || {
                if !begin_quit(&app) {
                    app.exit(0);
                }
            });
        }
    });
    Ok(())
}

fn build_menu(handle: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let switch_item = MenuItemBuilder::with_id(MENU_SWITCH_SERVER, "Switch Server / Workspace…")
        .accelerator("CmdOrCtrl+Shift+S")
        .build(handle)?;
    // Datum's own Quit, not the system one: on macOS that one ends the app
    // at once, leaving the window on screen while the server stops.
    let quit_label = if cfg!(target_os = "macos") {
        "Quit Datum"
    } else {
        "Quit"
    };
    let quit_item = MenuItemBuilder::with_id(MENU_QUIT, quit_label)
        .accelerator("CmdOrCtrl+Q")
        .build(handle)?;
    let reload_item = MenuItemBuilder::with_id(MENU_RELOAD_VIEW, "Reload")
        .accelerator("CmdOrCtrl+R")
        .build(handle)?;

    let edit_menu = SubmenuBuilder::new(handle, "Edit")
        .undo()
        .redo()
        .separator()
        .cut()
        .copy()
        .paste()
        .select_all()
        .build()?;

    #[cfg(target_os = "macos")]
    {
        let app_menu = SubmenuBuilder::new(handle, "Datum")
            .about(None)
            .separator()
            .services()
            .separator()
            .hide()
            .hide_others()
            .show_all()
            .separator()
            .item(&quit_item)
            .build()?;

        let workspace_menu = SubmenuBuilder::new(handle, "Workspace")
            .item(&switch_item)
            .item(&reload_item)
            .separator()
            .close_window()
            .build()?;

        let window_menu = SubmenuBuilder::new(handle, "Window")
            .minimize()
            .maximize()
            .build()?;

        MenuBuilder::new(handle)
            .item(&app_menu)
            .item(&workspace_menu)
            .item(&edit_menu)
            .item(&window_menu)
            .build()
    }

    #[cfg(not(target_os = "macos"))]
    {
        let workspace_menu = SubmenuBuilder::new(handle, "Workspace")
            .item(&switch_item)
            .item(&reload_item)
            .separator()
            .item(&quit_item)
            .build()?;

        MenuBuilder::new(handle)
            .item(&workspace_menu)
            .item(&edit_menu)
            .build()
    }
}

// ---------------------------------------------------------------------------
// Commands for the bundled UI (capabilities/default.json grants them to local
// assets only; remote pages never get IPC)
// ---------------------------------------------------------------------------

#[tauri::command]
fn open_switcher(state: State<'_, AppState>) -> DesktopStateSnapshot {
    state.runtime.lock().unwrap().cancel_pending();
    state.snapshot()
}

#[tauri::command]
fn get_desktop_state(state: State<'_, AppState>) -> DesktopStateSnapshot {
    state.snapshot()
}

#[tauri::command]
fn connect_profile(
    handle: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<DesktopStateSnapshot, String> {
    let target = state.edit_store(|store| store.select_profile(&id))?;
    activate_profile(handle, state.inner().clone(), target);
    Ok(state.snapshot())
}

#[tauri::command]
fn retry_active(handle: AppHandle, state: State<'_, AppState>) -> DesktopStateSnapshot {
    let target = {
        let rt = state.runtime.lock().expect("runtime mutex poisoned");
        rt.store.startup_profile()
    };
    if let Some(target) = target {
        activate_profile(handle, state.inner().clone(), target);
    }
    state.snapshot()
}

#[tauri::command]
fn add_remote_profile(
    state: State<'_, AppState>,
    name: String,
    url: String,
) -> Result<DesktopStateSnapshot, String> {
    state.edit_store(|store| store.add_remote(&name, &url))?;
    Ok(state.snapshot())
}

#[tauri::command]
fn update_remote_profile(
    state: State<'_, AppState>,
    id: String,
    name: String,
    url: String,
) -> Result<DesktopStateSnapshot, String> {
    let updated = state.edit_store(|store| store.update_remote(&id, &name, &url))?;
    {
        let mut rt = state.runtime.lock().unwrap();
        if rt.store.active_profile_id == updated.id {
            // The old origin is no longer trusted; connecting again probes the new one.
            rt.cancel_pending();
            rt.active_origin = None;
        }
    }
    Ok(state.snapshot())
}

#[tauri::command]
fn remove_remote_profile(
    handle: AppHandle,
    state: State<'_, AppState>,
    id: String,
) -> Result<DesktopStateSnapshot, String> {
    let was_active = state.edit_store(|store| store.remove_remote(&id))?;
    let fallback_profile = {
        let mut rt = state.runtime.lock().expect("runtime mutex poisoned");
        if was_active {
            rt.cancel_pending();
            rt.active_origin = None;
        }
        rt.store.active_profile()
    };
    if was_active {
        update_window_title(&handle, &fallback_profile);
    }
    Ok(state.snapshot())
}

fn main() {
    let app = tauri::Builder::default()
        // First, so a second launch hands over to this one before it starts
        // anything: the open window comes to the front instead.
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            focus_main_window(app);
        }))
        .invoke_handler(tauri::generate_handler![
            open_switcher,
            get_desktop_state,
            connect_profile,
            retry_active,
            add_remote_profile,
            update_remote_profile,
            remove_remote_profile,
        ])
        .setup(move |app| {
            let handle = app.handle().clone();

            let (app_data_dir, app_config_dir) = app_dirs(&handle)?;
            fs::create_dir_all(&app_config_dir)?;
            fs::create_dir_all(&app_data_dir)?;
            let lifecycle = Arc::new(Lifecycle::new(&app_data_dir));

            let config_path = app_config_dir.join("server-profiles.json");
            let store = ProfileStore::load(&config_path);
            let startup_profile = store.startup_profile();

            let runtime = Arc::new(Mutex::new(RuntimeState {
                store,
                lifecycle: Arc::clone(&lifecycle),
                local_port: None,
                child: None,
                active_origin: None,
                generation: 0,
                status_message: "Starting Datum…".to_string(),
                last_error: None,
                server_stopped: false,
                resume_url: None,
                bundled_ui_base: default_bundled_ui_base().to_string(),
            }));

            let state = AppState {
                runtime: Arc::clone(&runtime),
                config_path,
                app_data_dir,
                lifecycle,
                quitting: Arc::new(AtomicBool::new(false)),
            };

            app.manage(state.clone());
            app.set_menu(build_menu(&handle)?)?;
            #[cfg(unix)]
            quit_on_signals(&handle)?;

            // The window is created here, not from tauri.conf.json
            // ("create": false), so the navigation guard is in place before
            // the first page loads.
            let win_cfg = app
                .config()
                .app
                .windows
                .iter()
                .find(|w| w.label == "main")
                .cloned()
                .ok_or("missing main window configuration")?;

            let runtime_for_nav = Arc::clone(&runtime);
            let window = WebviewWindowBuilder::from_config(&handle, &win_cfg)?
                .on_new_window(|url, _| {
                    open_external_url(&url);
                    tauri::webview::NewWindowResponse::Deny
                })
                .on_navigation(move |url| {
                    let allowed = runtime_for_nav
                        .lock()
                        .ok()
                        .and_then(|rt| rt.active_origin.clone());
                    match evaluate_navigation(url, allowed.as_deref()) {
                        NavigationDecision::AllowInWebview => true,
                        NavigationDecision::OpenExternal => {
                            open_external_url(url);
                            false
                        }
                        NavigationDecision::Block => false,
                    }
                })
                .build()?;

            // Record the bundled UI origin Tauri uses on this platform.
            if let Ok(initial_url) = window.url() {
                if is_bundled_ui_url(&initial_url) {
                    if let Some(host) = initial_url.host_str() {
                        let scheme = initial_url.scheme();
                        let base = match initial_url.port() {
                            Some(p) => format!("{scheme}://{host}:{p}"),
                            None => format!("{scheme}://{host}"),
                        };
                        if let Ok(mut rt) = runtime.lock() {
                            rt.bundled_ui_base = base;
                        }
                    }
                }
            }

            let state_for_menu = state.clone();
            app.on_menu_event(move |app_handle, event| match event.id().as_ref() {
                MENU_SWITCH_SERVER => {
                    state_for_menu.runtime.lock().unwrap().cancel_pending();
                    let switcher_url = state_for_menu.bundled_ui_url(Some("view=switcher"));
                    navigate_webview(app_handle, &switcher_url);
                }
                MENU_QUIT => {
                    if !begin_quit(app_handle) {
                        app_handle.exit(0);
                    }
                }
                MENU_RELOAD_VIEW => {
                    if let Some(win) = app_handle.get_webview_window("main") {
                        let _ = win.eval("window.location.reload();");
                    }
                }
                _ => {}
            });

            // With the server in use refused, the person chooses what to open.
            if let Some(profile) = startup_profile {
                activate_profile(handle, state, profile);
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building Datum desktop application");

    app.run(move |app_handle, event| match event {
        RunEvent::ExitRequested { api, .. } => {
            if begin_quit(app_handle) {
                api.prevent_exit();
            }
        }
        RunEvent::Exit => {
            // Quitting from the Dock or by AppleScript on macOS comes straight
            // here: the app ends when this returns, so the stop is waited for
            // here, with the window still drawn.
            let state = app_handle.state::<AppState>();
            {
                let mut rt = state.runtime.lock().unwrap();
                rt.cancel_pending();
                rt.stop_local();
            }
            state
                .lifecycle
                .stops
                .wait_idle(STOP_TIMEOUT + Duration::from_secs(2));
        }
        _ => {}
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use server::pick_free_port;
    use std::net::TcpListener;

    #[cfg(unix)]
    #[test]
    fn cancelling_startup_stops_child_but_keeps_a_ready_server() {
        let dir = std::env::temp_dir().join(format!("datum-main-test-{}", std::process::id()));
        fs::create_dir_all(dir.join("logs")).unwrap();
        let lifecycle = Arc::new(Lifecycle::new(&dir));
        let child = Command::new("sleep").arg("60").spawn().unwrap();
        let mut rt = RuntimeState {
            store: ProfileStore::default(),
            lifecycle: Arc::clone(&lifecycle),
            child: Some(ServerProcess::new(child, None, false)),
            local_port: Some(12345),
            active_origin: None,
            generation: 0,
            status_message: String::new(),
            last_error: None,
            server_stopped: false,
            resume_url: None,
            bundled_ui_base: default_bundled_ui_base().into(),
        };
        rt.cancel_pending();
        assert!(rt.child.is_some());
        rt.local_port = None;
        rt.cancel_pending();
        assert!(rt.child.is_none());
        assert_eq!(rt.generation, 2);
        assert!(lifecycle.stops.wait_idle(Duration::from_secs(5)));
        let log = fs::read_to_string(dir.join("logs").join("desktop.log")).unwrap();
        assert!(log.contains("the setup stopped in"), "{log}");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn after_a_restart_the_window_goes_back_where_it_was_on_the_same_origin() {
        let origin = "http://127.0.0.1:4321";
        let was = Url::parse("http://127.0.0.1:4321/pages/12?view=3").unwrap();
        assert_eq!(resume_target(Some(was.clone()), origin), was);
        assert_eq!(
            resume_target(None, origin).as_str(),
            "http://127.0.0.1:4321/"
        );
        // Another port (the old one was taken) or another server: its home.
        let elsewhere = Url::parse("http://127.0.0.1:5555/pages/12").unwrap();
        assert_eq!(
            resume_target(Some(elsewhere), origin).as_str(),
            "http://127.0.0.1:4321/"
        );
        assert_eq!(
            resume_target(Some(was), "https://datum.example.org").as_str(),
            "https://datum.example.org/"
        );
    }

    #[test]
    fn probe_remote_origin_detects_reachable_and_unreachable_http_servers() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut req = [0u8; 256];
                let _ = stream.read(&mut req);
                let _ = stream.write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
            }
        });

        assert!(probe_remote_origin(&format!("http://127.0.0.1:{port}")).is_ok());
        let _ = server.join();

        let closed_port = pick_free_port().unwrap();
        assert!(probe_remote_origin(&format!("http://127.0.0.1:{closed_port}")).is_err());
    }

    #[test]
    fn probe_rejects_a_non_http_answer() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut req = [0u8; 256];
                let _ = stream.read(&mut req);
                let _ = stream.write_all(b"SSH-2.0-OpenSSH\r\n");
            }
        });
        assert!(probe_remote_origin(&format!("http://127.0.0.1:{port}")).is_err());
        let _ = server.join();
    }
}

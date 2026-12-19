#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod profiles;

use profiles::{
    evaluate_navigation, is_bundled_ui_url, plan_switch, NavigationDecision, ProfileStore,
    RuntimeSnapshot, ServerMode, ServerProfile, SwitchPlan,
};
use rand::RngCore;
use serde::Serialize;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, ToSocketAddrs};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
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
const LOCAL_START_TIMEOUT: Duration = Duration::from_secs(60);

struct RuntimeState {
    store: ProfileStore,
    child: Option<Child>,
    /// Port of the bundled local server this app started, once it is listening.
    local_port: Option<u16>,

    /// The origin the webview last reached successfully.
    active_origin: Option<String>,
    /// Bumped on every switch; background work from an older switch gives up.
    generation: u64,
    status_message: String,
    last_error: Option<String>,
    bundled_ui_base: String,
}

#[derive(Clone)]
struct AppState {
    runtime: Arc<Mutex<RuntimeState>>,
    config_path: PathBuf,
    app_data_dir: PathBuf,
}

#[derive(Debug, Clone, Serialize)]
struct DesktopStateSnapshot {
    profiles: Vec<ServerProfile>,
    active_profile_id: String,
    active_profile: ServerProfile,
    active_origin: Option<String>,
    local_running: bool,
    status_message: String,
    last_error: Option<String>,
}

impl AppState {
    // A failed disk write must leave the current profile and navigation policy intact.
    fn edit_store<T>(
        &self,
        edit: impl FnOnce(&mut ProfileStore) -> Result<T, String>,
    ) -> Result<T, String> {
        let mut rt = self.runtime.lock().unwrap();
        let mut store = rt.store.clone();
        let result = edit(&mut store)?;
        store.save(&self.config_path)?;
        rt.store = store;
        Ok(result)
    }

    fn snapshot(&self) -> DesktopStateSnapshot {
        let rt = self.runtime.lock().expect("runtime mutex poisoned");
        let active_profile = rt.store.active_profile();
        DesktopStateSnapshot {
            profiles: rt.store.all_profiles(),
            active_profile_id: active_profile.id.clone(),
            active_profile,
            active_origin: rt.active_origin.clone(),
            local_running: rt.local_port.is_some(),
            status_message: rt.status_message.clone(),
            last_error: rt.last_error.clone(),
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

fn default_bundled_ui_base() -> &'static str {
    if cfg!(target_os = "windows") {
        "http://tauri.localhost"
    } else {
        "tauri://localhost"
    }
}

// ---------------------------------------------------------------------------
fn pick_free_port() -> Result<u16, String> {
    let listener = TcpListener::bind("127.0.0.1:0").map_err(|e| format!("bind failed: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("local_addr failed: {e}"))?
        .port();
    Ok(port)
}

fn load_or_create_secret(app_data_dir: &Path) -> Result<String, String> {
    let secret_path = app_data_dir.join("secret_key_base");
    if let Ok(existing) = fs::read_to_string(&secret_path) {
        let trimmed = existing.trim();
        if trimmed.len() >= 64 {
            return Ok(trimmed.to_string());
        }
    }
    let mut bytes = [0u8; 64];
    rand::thread_rng().fill_bytes(&mut bytes);
    let mut hex = String::with_capacity(128);
    for b in bytes {
        use std::fmt::Write as _;
        let _ = write!(&mut hex, "{b:02x}");
    }
    fs::write(&secret_path, &hex).map_err(|e| format!("failed writing secret_key_base: {e}"))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&secret_path, fs::Permissions::from_mode(0o600));
    }
    Ok(hex)
}

fn resolve_ruby_and_app(resource_dir: &Path) -> Result<(PathBuf, PathBuf), String> {
    let base = resource_dir.join("resources");
    let ruby_bin = if cfg!(target_os = "windows") {
        base.join("ruby").join("bin").join("ruby.exe")
    } else {
        base.join("ruby").join("bin").join("ruby")
    };
    let app_dir = base.join("app");

    if !ruby_bin.exists() {
        return Err(format!(
            "Bundled Ruby runtime not found at {}",
            ruby_bin.display()
        ));
    }
    if !app_dir.join("bin").join("rails").exists() {
        return Err(format!(
            "Bundled Datum app not found at {}",
            app_dir.display()
        ));
    }
    Ok((ruby_bin, app_dir))
}

fn configure_rails_cmd(
    cmd: &mut Command,
    ruby_bin: &Path,
    app_dir: &Path,
    data_dir: &Path,
    tmp_dir: &Path,
    secret_key_base: &str,
    port: u16,
) {
    let ruby_bin_dir = ruby_bin.parent().unwrap_or_else(|| Path::new(""));
    let existing_path = std::env::var_os("PATH").unwrap_or_default();
    let mut path_entries = vec![ruby_bin_dir.to_path_buf()];
    path_entries.extend(std::env::split_paths(&existing_path));
    if let Ok(joined) = std::env::join_paths(path_entries) {
        cmd.env("PATH", joined);
    }

    let bootsnap_dir = tmp_dir.join("bootsnap");
    let _ = fs::create_dir_all(&bootsnap_dir);

    cmd.current_dir(app_dir)
        .env("RAILS_ENV", "production")
        .env("RACK_ENV", "production")
        .env("DATUM_DATA", data_dir)
        .env("DATUM_URL", format!("http://127.0.0.1:{port}"))
        .env("SECRET_KEY_BASE", secret_key_base)
        .env("SOLID_QUEUE_IN_PUMA", "1")
        .env("RAILS_SERVE_STATIC_FILES", "true")
        .env("RAILS_LOG_TO_STDOUT", "true")
        .env("PORT", port.to_string())
        .env("BUNDLE_GEMFILE", app_dir.join("Gemfile"))
        .env("BUNDLE_PATH", app_dir.join("vendor").join("bundle"))
        .env("BUNDLE_DEPLOYMENT", "true")
        .env("BUNDLE_WITHOUT", "development:test")
        .env("TMPDIR", tmp_dir)
        .env("TEMP", tmp_dir)
        .env("TMP", tmp_dir)
        .env("BOOTSNAP_CACHE_DIR", bootsnap_dir)
        .env("PIDFILE", tmp_dir.join("server.pid"))
        .env_remove("GEM_HOME")
        .env_remove("GEM_PATH")
        .env_remove("RUBYOPT");

    #[cfg(target_os = "windows")]
    cmd.creation_flags(CREATE_NO_WINDOW);
}

fn check_health(port: u16) -> bool {
    let addr = format!("127.0.0.1:{port}");
    let Ok(mut stream) =
        TcpStream::connect_timeout(&addr.parse().unwrap(), Duration::from_millis(250))
    else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(500)));
    let req = format!("GET /up HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n");
    if stream.write_all(req.as_bytes()).is_err() {
        return false;
    }
    let mut buf = [0u8; 128];
    if let Ok(n) = stream.read(&mut buf) {
        let head = String::from_utf8_lossy(&buf[..n]);
        return head.starts_with("HTTP/1.1 200") || head.starts_with("HTTP/1.0 200");
    }
    false
}

fn kill_child(mut child: Child) {
    let _ = child.kill();
    let _ = child.wait();
}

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
    let scheme = url.scheme();
    if (scheme != "http" && scheme != "https")
        || !url.username().is_empty()
        || url.password().is_some()
    {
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

    fn stop_local(&mut self) {
        self.local_port = None;
        if let Some(child) = self.child.take() {
            kill_child(child);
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
            active_origin: rt.active_origin.take(),
        };
        if target.mode == ServerMode::Remote {
            rt.stop_local();
        }
        rt.last_error = None;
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
            SwitchPlan::ConnectRemote { origin, .. } => {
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
            match result {
                Ok((port, origin)) => {
                    rt.local_port = port;
                    rt.active_origin = Some(origin.clone());
                    rt.status_message = format!("Connected to {}.", target.name);
                    drop(rt);
                    navigate_webview(&app, &Url::parse(&origin).expect("validated origin"));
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
    let resource_dir = handle.path().resource_dir().map_err(|e| e.to_string())?;
    let data_dir = app_data_dir.join("data");
    let tmp_dir = app_data_dir.join("tmp");
    let log_dir = app_data_dir.join("logs");
    for dir in [&data_dir, &tmp_dir, &log_dir] {
        fs::create_dir_all(dir).map_err(|e| format!("Could not prepare {}: {e}", dir.display()))?;
    }
    let log_path = log_dir.join("desktop.log");
    let port = pick_free_port()?;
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
    let spawn = |mut cmd: Command| -> Result<(), String> {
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
        rt.child = Some(
            cmd.spawn()
                .map_err(|e| format!("Failed launching Ruby: {e}"))?,
        );
        Ok(())
    };
    let poll = || {
        current()?
            .child
            .as_mut()
            .ok_or("Missing Ruby process")?
            .try_wait()
            .map_err(|e| e.to_string())
    };

    let mut prep = Command::new(&ruby_bin);
    prep.args(["bin/rails", "db:prepare"]);
    spawn(prep)?;
    loop {
        if let Some(status) = poll()? {
            if !status.success() {
                return Err(format!(
                    "Database setup failed ({status}). See {}",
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

    spawn(srv)?;
    let deadline = Instant::now() + LOCAL_START_TIMEOUT;
    while Instant::now() < deadline {
        if let Some(status) = poll()? {
            return Err(format!(
                "Datum stopped during startup ({status}). See {}",
                log_path.display()
            ));
        }
        if check_health(port) {
            return Ok(port);
        }
        thread::sleep(Duration::from_millis(250));
    }
    Err(format!(
        "Timed out waiting for Datum on port {port}. See {}",
        log_path.display()
    ))
}
fn build_menu(handle: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let switch_item = MenuItemBuilder::with_id(MENU_SWITCH_SERVER, "Switch Server / Workspace…")
        .accelerator("CmdOrCtrl+Shift+S")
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
            .quit()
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
            .item(&tauri::menu::PredefinedMenuItem::quit(handle, None)?)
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
        rt.store.active_profile()
    };
    activate_profile(handle, state.inner().clone(), target);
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

            let app_data_dir = handle.path().app_data_dir()?;
            let app_config_dir = handle.path().app_config_dir()?;
            fs::create_dir_all(&app_config_dir)?;

            let config_path = app_config_dir.join("server-profiles.json");
            let store = ProfileStore::load(&config_path);
            let initial_profile = store.active_profile();

            let runtime = Arc::new(Mutex::new(RuntimeState {
                store,
                local_port: None,
                child: None,
                active_origin: None,
                generation: 0,
                status_message: "Starting Datum…".to_string(),
                last_error: None,
                bundled_ui_base: default_bundled_ui_base().to_string(),
            }));

            let state = AppState {
                runtime: Arc::clone(&runtime),
                config_path,
                app_data_dir,
            };

            app.manage(state.clone());
            app.set_menu(build_menu(&handle)?)?;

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
                MENU_RELOAD_VIEW => {
                    if let Some(win) = app_handle.get_webview_window("main") {
                        let _ = win.eval("window.location.reload();");
                    }
                }
                _ => {}
            });

            activate_profile(handle, state, initial_profile);
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building Datum desktop application");

    app.run(move |app_handle, event| {
        if let RunEvent::Exit = event {
            let state = app_handle.state::<AppState>();
            let mut rt = state.runtime.lock().unwrap();
            rt.cancel_pending();
            rt.stop_local();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(unix)]
    #[test]
    fn cancelling_startup_reaps_child_but_keeps_a_ready_server() {
        let mut rt = RuntimeState {
            store: ProfileStore::default(),
            child: Some(Command::new("sleep").arg("60").spawn().unwrap()),
            local_port: Some(12345),
            active_origin: None,
            generation: 0,
            status_message: String::new(),
            last_error: None,
            bundled_ui_base: default_bundled_ui_base().into(),
        };
        rt.cancel_pending();
        assert!(rt.child.is_some());
        rt.local_port = None;
        rt.cancel_pending();
        assert!(rt.child.is_none());
        assert_eq!(rt.generation, 2);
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

    #[test]
    fn local_health_check_accepts_only_ok() {
        for (reply, expected) in [
            (&b"HTTP/1.1 200 OK\r\n\r\n"[..], true),
            (&b"HTTP/1.1 302 Found\r\n\r\n"[..], false),
            (&b"HTTP/1.1 503 Service Unavailable\r\n\r\n"[..], false),
        ] {
            let listener = TcpListener::bind("127.0.0.1:0").unwrap();
            let port = listener.local_addr().unwrap().port();
            let body = reply.to_vec();
            let server = thread::spawn(move || {
                if let Ok((mut stream, _)) = listener.accept() {
                    let mut req = [0u8; 256];
                    let _ = stream.read(&mut req);
                    let _ = stream.write_all(&body);
                }
            });
            assert_eq!(check_health(port), expected);
            let _ = server.join();
        }
        assert!(!check_health(pick_free_port().unwrap()));
    }
}

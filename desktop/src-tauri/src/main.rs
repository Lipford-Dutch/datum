#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use rand::RngCore;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::{Manager, RunEvent};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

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
    let Ok(mut stream) = TcpStream::connect_timeout(
        &addr.parse().unwrap(),
        Duration::from_millis(250),
    ) else {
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

fn escape_js_string(s: &str) -> String {
    serde_json::to_string(s).unwrap_or_else(|_| "\"Startup error\"".to_string())
}

fn show_ui_status(handle: &tauri::AppHandle, msg: &str) {
    if let Some(win) = handle.get_webview_window("main") {
        let js = format!("window.__setStatus && window.__setStatus({});", escape_js_string(msg));
        let _ = win.eval(&js);
    }
}

fn show_ui_error(handle: &tauri::AppHandle, msg: &str) {
    if let Some(win) = handle.get_webview_window("main") {
        let js = format!("window.__showError && window.__showError({});", escape_js_string(msg));
        let _ = win.eval(&js);
    }
}

fn stop_server(child_slot: &Arc<Mutex<Option<Child>>>) {
    if let Ok(mut guard) = child_slot.lock() {
        if let Some(mut child) = guard.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

fn main() {
    let child_slot: Arc<Mutex<Option<Child>>> = Arc::new(Mutex::new(None));
    let child_for_setup = Arc::clone(&child_slot);
    let child_for_exit = Arc::clone(&child_slot);

    let app = tauri::Builder::default()
        .setup(move |app| {
            let handle = app.handle().clone();
            let resource_dir = app
                .path()
                .resource_dir()
                .map_err(|e| format!("resource_dir failed: {e}"))?;
            let app_data_dir = app
                .path()
                .app_data_dir()
                .map_err(|e| format!("app_data_dir failed: {e}"))?;

            let data_dir = app_data_dir.join("data");
            let tmp_dir = app_data_dir.join("tmp");
            let log_dir = app_data_dir.join("logs");
            fs::create_dir_all(&data_dir)?;
            fs::create_dir_all(&tmp_dir)?;
            fs::create_dir_all(&log_dir)?;

            let log_path = log_dir.join("desktop.log");

            thread::spawn(move || {
                let port = match pick_free_port() {
                    Ok(p) => p,
                    Err(e) => {
                        show_ui_error(&handle, &e);
                        return;
                    }
                };
                let secret = match load_or_create_secret(&app_data_dir) {
                    Ok(s) => s,
                    Err(e) => {
                        show_ui_error(&handle, &e);
                        return;
                    }
                };
                let (ruby_bin, app_dir) = match resolve_ruby_and_app(&resource_dir) {
                    Ok(pair) => pair,
                    Err(e) => {
                        show_ui_error(&handle, &e);
                        return;
                    }
                };

                let open_log = || {
                    OpenOptions::new()
                        .create(true)
                        .append(true)
                        .open(&log_path)
                        .ok()
                };

                show_ui_status(&handle, "Preparing local SQLite database…");
                let mut prep = Command::new(&ruby_bin);
                prep.arg("bin/rails").arg("db:prepare");
                configure_rails_cmd(&mut prep, &ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port);
                if let Some(f) = open_log() {
                    if let Ok(f2) = f.try_clone() {
                        prep.stdout(Stdio::from(f)).stderr(Stdio::from(f2));
                    }
                }
                match prep.status() {
                    Ok(status) if status.success() => {}
                    Ok(status) => {
                        show_ui_error(
                            &handle,
                            &format!(
                                "Database setup failed (exit {}). See log: {}",
                                status.code().unwrap_or(-1),
                                log_path.display()
                            ),
                        );
                        return;
                    }
                    Err(e) => {
                        show_ui_error(&handle, &format!("Failed launching Ruby: {e}"));
                        return;
                    }
                }

                show_ui_status(&handle, "Starting Datum server…");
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
                configure_rails_cmd(&mut srv, &ruby_bin, &app_dir, &data_dir, &tmp_dir, &secret, port);
                if let Some(f) = open_log() {
                    if let Ok(f2) = f.try_clone() {
                        srv.stdout(Stdio::from(f)).stderr(Stdio::from(f2));
                    }
                }

                let child = match srv.spawn() {
                    Ok(c) => c,
                    Err(e) => {
                        show_ui_error(&handle, &format!("Failed starting Datum server: {e}"));
                        return;
                    }
                };

                if let Ok(mut guard) = child_for_setup.lock() {
                    *guard = Some(child);
                }

                let deadline = Instant::now() + Duration::from_secs(60);
                while Instant::now() < deadline {
                    if check_health(port) {
                        let url = format!("http://127.0.0.1:{port}/");
                        if let Some(win) = handle.get_webview_window("main") {
                            let _ = win.eval(&format!("window.location.replace({});", escape_js_string(&url)));
                        }
                        return;
                    }
                    thread::sleep(Duration::from_millis(250));
                }

                show_ui_error(
                    &handle,
                    &format!(
                        "Timed out waiting for Datum server on port {port}. See log: {}",
                        log_path.display()
                    ),
                );
            });

            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building Datum desktop application");

    app.run(move |_app_handle, event| {
        if let RunEvent::Exit = event {
            stop_server(&child_for_exit);
        }
    });
}

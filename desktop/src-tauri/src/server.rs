//! The local server's lifecycle: which port it gets, the record of the
//! server this app started, and stopping it gently.
//!
//! The app keeps two files in its data folder: `local-port`, the port the
//! local workspace used last, so its origin (and with it the webview's
//! `localStorage`) survives a restart; and `local-server.json`, the pid and
//! port of the server it is running, so a launch after a crash can find and
//! stop a server the crashed app left behind. A process is only ever stopped
//! when it can be shown to be that server.

use rand::RngCore;
use serde::{Deserialize, Serialize};
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::{Duration, Instant};

/// How long a server is given to finish what it is doing before it is killed.
pub const STOP_TIMEOUT: Duration = Duration::from_secs(10);
const STOP_POLL: Duration = Duration::from_millis(100);

// ---------------------------------------------------------------------------
// Launching Rails
// ---------------------------------------------------------------------------

pub fn load_or_create_secret(app_data_dir: &Path) -> Result<String, String> {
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

pub fn resolve_ruby_and_app(resource_dir: &Path) -> Result<(PathBuf, PathBuf), String> {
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

pub fn configure_rails_cmd(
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
        // Nothing may be written in the app's own folder (config/puma.rb).
        .env("DATUM_DESKTOP", "1")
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

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt as _;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
    // Its own process group, so Puma and the Solid Queue processes it forks
    // can be stopped together and a terminal's Ctrl-C does not reach them.
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt as _;
        cmd.process_group(0);
    }
}

pub fn check_health(port: u16) -> bool {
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

// ---------------------------------------------------------------------------
// Port
// ---------------------------------------------------------------------------

/// The port the local server should use: the one it used last when that is
/// still free, otherwise a fresh free one.
pub fn choose_port(
    last: Option<u16>,
    is_available: impl Fn(u16) -> bool,
    fresh: impl FnOnce() -> Result<u16, String>,
) -> Result<u16, String> {
    match last {
        Some(port) if port != 0 && is_available(port) => Ok(port),
        _ => fresh(),
    }
}

pub fn pick_free_port() -> Result<u16, String> {
    let listener = TcpListener::bind("127.0.0.1:0").map_err(|e| format!("bind failed: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("local_addr failed: {e}"))?
        .port();
    Ok(port)
}

/// A port is free when this app can bind it on 127.0.0.1 and nothing answers
/// there. The connect catches a server bound to every address, which some
/// systems let a loopback bind sit beside.
pub fn port_is_available(port: u16) -> bool {
    if port == 0 || TcpListener::bind(("127.0.0.1", port)).is_err() {
        return false;
    }
    let addr = std::net::SocketAddr::from(([127, 0, 0, 1], port));
    TcpStream::connect_timeout(&addr, Duration::from_millis(200)).is_err()
}

pub fn read_last_port(path: &Path) -> Option<u16> {
    let raw = fs::read_to_string(path).ok()?;
    match raw.trim().parse::<u16>() {
        Ok(0) | Err(_) => None,
        Ok(port) => Some(port),
    }
}

pub fn write_last_port(path: &Path, port: u16) -> Result<(), String> {
    fs::write(path, format!("{port}\n")).map_err(|e| format!("Could not save the port: {e}"))
}

// ---------------------------------------------------------------------------
// The record of the running server
// ---------------------------------------------------------------------------

/// Puma's control app, used to stop the server on Windows, where a console
/// child of a windowless app cannot be sent CTRL_BREAK.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Control {
    pub port: u16,
    pub token: String,
}

impl Control {
    pub fn new() -> Result<Self, String> {
        let mut bytes = [0u8; 24];
        rand::thread_rng().fill_bytes(&mut bytes);
        let token = bytes.iter().map(|b| format!("{b:02x}")).collect();
        Ok(Self {
            port: pick_free_port()?,
            token,
        })
    }

    /// Sends a control command; true when Puma accepted it.
    fn send(&self, command: &str) -> bool {
        let addr = std::net::SocketAddr::from(([127, 0, 0, 1], self.port));
        let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(500)) else {
            return false;
        };
        let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
        let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
        let req = format!(
            "GET /{command}?token={} HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nConnection: close\r\n\r\n",
            self.token, self.port
        );
        if stream.write_all(req.as_bytes()).is_err() {
            return false;
        }
        let mut buf = [0u8; 32];
        match stream.read(&mut buf) {
            Ok(n) => {
                let head = String::from_utf8_lossy(&buf[..n]);
                head.starts_with("HTTP/1.1 200") || head.starts_with("HTTP/1.0 200")
            }
            Err(_) => false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ServerRecord {
    pub pid: u32,
    pub port: u16,
    pub data_dir: PathBuf,
    /// The process's start time as `ps` gives it, to tell it from a later
    /// process that got the same pid (macOS and Linux).
    #[serde(default)]
    pub started: Option<String>,
    #[serde(default)]
    pub control: Option<Control>,
}

/// A record is usable only if it names a real pid (never 0 or 1, which
/// `kill` reads as a process group or init), a port, this data folder, and
/// some way to prove the process is the server.
pub fn validate_record(record: &ServerRecord, data_dir: &Path) -> Result<(), String> {
    if record.pid <= 1 || record.pid > i32::MAX as u32 {
        return Err(format!("pid {} is not a server's", record.pid));
    }
    if record.port == 0 {
        return Err("port 0".into());
    }
    if record.data_dir != data_dir {
        return Err(format!(
            "it is for another data folder ({})",
            record.data_dir.display()
        ));
    }
    let proof = if cfg!(windows) {
        record
            .control
            .as_ref()
            .is_some_and(|c| c.port != 0 && !c.token.is_empty())
    } else {
        record
            .started
            .as_ref()
            .is_some_and(|s| !s.trim().is_empty())
    };
    if !proof {
        return Err("it has nothing to prove the process is the server".into());
    }
    Ok(())
}

/// The record in `path`, if it parses and is valid for `data_dir`.
pub fn read_record(path: &Path, data_dir: &Path) -> Result<Option<ServerRecord>, String> {
    let raw = match fs::read_to_string(path) {
        Ok(raw) => raw,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(format!("unreadable: {e}")),
    };
    let record: ServerRecord =
        serde_json::from_str(&raw).map_err(|e| format!("not a server record: {e}"))?;
    validate_record(&record, data_dir)?;
    Ok(Some(record))
}

pub fn write_record(path: &Path, record: &ServerRecord) -> Result<(), String> {
    let json = serde_json::to_string_pretty(record).map_err(|e| e.to_string())?;
    fs::write(path, json).map_err(|e| format!("Could not save the server record: {e}"))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o600));
    }
    Ok(())
}

// ---------------------------------------------------------------------------
// Processes (by pid, through the system's own tools, so no unsafe code)
// ---------------------------------------------------------------------------

fn quiet(cmd: &mut Command) -> &mut Command {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
    cmd.stdin(Stdio::null()).stderr(Stdio::null())
}

fn ps_field(pid: u32, field: &str) -> Option<String> {
    let out = quiet(Command::new("ps").env("LC_ALL", "C").args([
        "-o",
        &format!("{field}="),
        "-p",
        &pid.to_string(),
    ]))
    .output()
    .ok()?;
    let value = String::from_utf8_lossy(&out.stdout).trim().to_string();
    (out.status.success() && !value.is_empty()).then_some(value)
}

/// The start time of a live process, as recorded in [`ServerRecord::started`].
pub fn process_started(pid: u32) -> Option<String> {
    if cfg!(windows) {
        return None;
    }
    ps_field(pid, "lstart")
}

fn signal(target: &str, sig: &str) -> bool {
    quiet(Command::new("kill").args([&format!("-{sig}"), "--", target]))
        .stdout(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

fn pid_alive(pid: u32) -> bool {
    if cfg!(windows) {
        quiet(Command::new("tasklist").args(["/FI", &format!("PID eq {pid}"), "/NH", "/FO", "CSV"]))
            .output()
            .is_ok_and(|o| String::from_utf8_lossy(&o.stdout).contains(&format!("\"{pid}\"")))
    } else {
        signal(&pid.to_string(), "0")
    }
}

fn kill_tree(pid: u32, own_group: bool) {
    if cfg!(windows) {
        let _ = quiet(Command::new("taskkill").args(["/PID", &pid.to_string(), "/T", "/F"]))
            .stdout(Stdio::null())
            .status();
    } else if own_group {
        // Puma and its Solid Queue processes share the group the app gave it.
        signal(&format!("-{pid}"), "KILL");
    } else {
        signal(&pid.to_string(), "KILL");
    }
}

/// Whether the process the record names is still the server it describes.
pub fn is_recorded_server(record: &ServerRecord) -> bool {
    if cfg!(windows) {
        // Only the server holds the control token.
        return record.control.as_ref().is_some_and(|c| c.send("stats"));
    }
    let Some(started) = process_started(record.pid) else {
        return false;
    };
    let command = ps_field(record.pid, "command").unwrap_or_default();
    Some(started) == record.started && command.contains("puma")
}

// ---------------------------------------------------------------------------
// Stopping
// ---------------------------------------------------------------------------

pub trait Stoppable {
    /// Asks the process to stop; false when it cannot be asked.
    fn request_stop(&mut self) -> bool;
    fn has_exited(&mut self) -> bool;
    fn force_kill(&mut self);
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StopOutcome {
    AlreadyExited,
    Exited(Duration),
    Killed,
}

/// Asks the process to stop and gives it `timeout` to do so before killing it.
pub fn stop_within(p: &mut impl Stoppable, timeout: Duration, poll: Duration) -> StopOutcome {
    if p.has_exited() {
        return StopOutcome::AlreadyExited;
    }
    let started = Instant::now();
    if !p.request_stop() {
        p.force_kill();
        return StopOutcome::Killed;
    }
    let deadline = started + timeout;
    loop {
        if p.has_exited() {
            return StopOutcome::Exited(started.elapsed());
        }
        if Instant::now() >= deadline {
            break;
        }
        thread::sleep(poll);
    }
    p.force_kill();
    StopOutcome::Killed
}

/// How a process this app started ended.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Exited {
    pub success: bool,
    /// As the system says it: "exit status: 1", "signal: 9 (SIGKILL)".
    pub status: String,
}

impl Exited {
    fn from_wait(result: std::io::Result<ExitStatus>) -> Self {
        match result {
            Ok(status) => Self {
                success: status.success(),
                status: status.to_string(),
            },
            Err(e) => Self {
                success: false,
                status: format!("unknown ({e})"),
            },
        }
    }
}

/// Filled in once, by the thread that waits on the process.
#[derive(Default)]
pub struct ExitWatch {
    exited: Mutex<Option<Exited>>,
    done: Condvar,
}

impl ExitWatch {
    fn set(&self, exited: Exited) {
        *self.exited.lock().unwrap() = Some(exited);
        self.done.notify_all();
    }

    pub fn get(&self) -> Option<Exited> {
        self.exited.lock().unwrap().clone()
    }

    /// Waits up to `timeout` for the process to exit.
    pub fn wait(&self, timeout: Duration) -> Option<Exited> {
        let exited = self.exited.lock().unwrap();
        let (exited, _) = self
            .done
            .wait_timeout_while(exited, timeout, |e| e.is_none())
            .unwrap();
        exited.clone()
    }
}

/// A Ruby process this app started: `db:prepare` or Puma. A thread of its
/// own waits on it from the start, so its exit is known the moment it
/// happens, whoever caused it.
pub struct ServerProcess {
    pid: u32,
    exit: Arc<ExitWatch>,
    control: Option<Control>,
    pub is_server: bool,
}

impl ServerProcess {
    /// Takes the child and waits on it on another thread; `on_exit` runs
    /// there once it has exited, after [`ServerProcess::exited`] says so.
    pub fn watch(
        mut child: Child,
        control: Option<Control>,
        is_server: bool,
        on_exit: impl FnOnce(u32, Arc<ExitWatch>, Exited) + Send + 'static,
    ) -> Self {
        let pid = child.id();
        let exit = Arc::new(ExitWatch::default());
        let watch = Arc::clone(&exit);
        thread::spawn(move || {
            let exited = Exited::from_wait(child.wait());
            watch.set(exited.clone());
            on_exit(pid, watch, exited);
        });
        Self {
            pid,
            exit,
            control,
            is_server,
        }
    }

    pub fn new(child: Child, control: Option<Control>, is_server: bool) -> Self {
        Self::watch(child, control, is_server, |_, _, _| {})
    }

    pub fn id(&self) -> u32 {
        self.pid
    }

    /// How it ended, once it has.
    pub fn exited(&self) -> Option<Exited> {
        self.exit.get()
    }

    /// The same process: its watch is the same one.
    pub fn is(&self, exit: &Arc<ExitWatch>) -> bool {
        Arc::ptr_eq(&self.exit, exit)
    }
}

impl Stoppable for ServerProcess {
    fn request_stop(&mut self) -> bool {
        if cfg!(windows) {
            self.control.as_ref().is_some_and(|c| c.send("stop"))
        } else {
            signal(&self.pid.to_string(), "TERM")
        }
    }

    fn has_exited(&mut self) -> bool {
        self.exit.get().is_some()
    }

    fn force_kill(&mut self) {
        kill_tree(self.pid, true);
        if !cfg!(windows) {
            signal(&self.pid.to_string(), "KILL");
        }
        self.exit.wait(Duration::from_secs(5));
    }
}

// ---------------------------------------------------------------------------
// When the server exits on its own
// ---------------------------------------------------------------------------

/// What the app does when a process it started exits.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExitVerdict {
    /// The app asked it to stop (quit, a switch, a retry): nothing to say.
    Asked,
    /// It was still starting: the start reports it.
    Starting,
    /// The server the window was using went away: say so.
    Unexpected,
}

/// `current`: it is still the process the app holds (a stop the app asks
/// for takes it away first). `ready`: it had answered and the window was
/// using it. `quitting`: the app is on its way out.
pub fn judge_exit(current: bool, ready: bool, quitting: bool) -> ExitVerdict {
    if quitting || !current {
        ExitVerdict::Asked
    } else if !ready {
        ExitVerdict::Starting
    } else {
        ExitVerdict::Unexpected
    }
}

pub const STOPPED_SENTENCE: &str = "Datum's local server stopped. Start it again?";

/// What the failure screen says when the server stopped on its own.
pub fn stopped_message(reason: Option<&str>) -> String {
    match reason {
        Some(reason) => format!("{STOPPED_SENTENCE}\n\nThe log's last error: {reason}"),
        None => STOPPED_SENTENCE.to_string(),
    }
}

/// The marker the app writes once the server answers; only what the server
/// logged after the last one can say why it stopped.
pub const READY_LINE: &str = "the local server is ready on port";
const REASON_LINES: usize = 40;
const REASON_CHARS: usize = 300;

/// The last error the server logged since it was ready, if any, from the
/// tail of `desktop.log`: a line naming an error, an exception or a fatal
/// one, among the last lines the server wrote. The app's own lines are not
/// reasons.
pub fn exit_reason(log_tail: &str) -> Option<String> {
    let since_ready = match log_tail.rfind(READY_LINE) {
        Some(at) => &log_tail[at..],
        None => log_tail,
    };
    let server_lines: Vec<&str> = since_ready
        .lines()
        .skip(1)
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with("[datum desktop]"))
        .collect();
    let recent = &server_lines[server_lines.len().saturating_sub(REASON_LINES)..];
    recent
        .iter()
        .rev()
        .find(|line| {
            let lower = line.to_ascii_lowercase();
            ["error", "exception", "fatal"]
                .iter()
                .any(|word| lower.contains(word))
        })
        .map(|line| {
            let mut reason: String = line.chars().take(REASON_CHARS).collect();
            if line.chars().count() > REASON_CHARS {
                reason.push('…');
            }
            reason
        })
}

/// The end of a file, at most `bytes` of it, as text.
pub fn read_tail(path: &Path, bytes: u64) -> String {
    use std::io::{Seek, SeekFrom};
    let Ok(mut f) = fs::File::open(path) else {
        return String::new();
    };
    let len = f.metadata().map(|m| m.len()).unwrap_or(0);
    let _ = f.seek(SeekFrom::Start(len.saturating_sub(bytes)));
    let mut buf = Vec::new();
    let _ = f.read_to_end(&mut buf);
    String::from_utf8_lossy(&buf).into_owned()
}

/// A server a previous run of the app started and did not stop.
struct Leftover<'a> {
    record: &'a ServerRecord,
    own_group: bool,
}

impl Stoppable for Leftover<'_> {
    fn request_stop(&mut self) -> bool {
        if cfg!(windows) {
            self.record.control.as_ref().is_some_and(|c| c.send("stop"))
        } else {
            signal(&self.record.pid.to_string(), "TERM")
        }
    }

    fn has_exited(&mut self) -> bool {
        !pid_alive(self.record.pid)
    }

    fn force_kill(&mut self) {
        // Checked again: never kill a pid that is no longer the server.
        if is_recorded_server(self.record) {
            kill_tree(self.record.pid, self.own_group);
        }
    }
}

// ---------------------------------------------------------------------------
// The lifecycle the app holds
// ---------------------------------------------------------------------------

/// Counts stops still running in the background, so a new server never
/// starts beside one that is still finishing.
#[derive(Default)]
pub struct Stops {
    count: Mutex<usize>,
    idle: Condvar,
}

impl Stops {
    fn begin(&self) {
        *self.count.lock().unwrap() += 1;
    }

    fn end(&self) {
        let mut count = self.count.lock().unwrap();
        *count = count.saturating_sub(1);
        self.idle.notify_all();
    }

    /// Waits until no stop is running; false if `timeout` passed first.
    pub fn wait_idle(&self, timeout: Duration) -> bool {
        let count = self.count.lock().unwrap();
        let (count, _) = self
            .idle
            .wait_timeout_while(count, timeout, |c| *c > 0)
            .unwrap();
        *count == 0
    }
}

pub struct Lifecycle {
    pub data_dir: PathBuf,
    pub log_path: PathBuf,
    pub record_path: PathBuf,
    pub port_path: PathBuf,
    pub stops: Stops,
}

impl Lifecycle {
    pub fn new(app_data_dir: &Path) -> Self {
        Self {
            data_dir: app_data_dir.join("data"),
            log_path: app_data_dir.join("logs").join("desktop.log"),
            record_path: app_data_dir.join("local-server.json"),
            port_path: app_data_dir.join("local-port"),
            stops: Stops::default(),
        }
    }

    pub fn log(&self, message: &str) {
        if let Ok(mut f) = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.log_path)
        {
            let _ = writeln!(f, "[datum desktop] {message}");
        }
    }

    /// The port for the next start: the last one if free, else a new one.
    pub fn choose_port(&self) -> Result<u16, String> {
        let last = read_last_port(&self.port_path);
        let port = choose_port(last, port_is_available, pick_free_port)?;
        match last {
            Some(l) if l != port => self.log(&format!("port {l} is taken; using {port} instead")),
            _ => {}
        }
        Ok(port)
    }

    pub fn remember_port(&self, port: u16) {
        if let Err(e) = write_last_port(&self.port_path, port) {
            self.log(&e);
        }
    }

    /// Records the Puma process just started, for a later launch to find.
    pub fn record(&self, server: &ServerProcess, port: u16) {
        let record = ServerRecord {
            pid: server.id(),
            port,
            data_dir: self.data_dir.clone(),
            started: process_started(server.id()),
            control: server.control.clone(),
        };
        if let Err(e) = write_record(&self.record_path, &record) {
            self.log(&e);
        }
    }

    /// Stops `server` gently and waits for it, then forgets its record.
    pub fn stop(&self, mut server: ServerProcess) {
        let what = if server.is_server { "server" } else { "setup" };
        let pid = server.id();
        let how = if cfg!(windows) {
            "Puma's control app"
        } else {
            "SIGTERM"
        };
        self.log(&format!("stopping the {what} (pid {pid}) with {how}"));
        match stop_within(&mut server, STOP_TIMEOUT, STOP_POLL) {
            StopOutcome::AlreadyExited => self.log(&format!("the {what} had already exited")),
            StopOutcome::Exited(took) => {
                self.log(&format!("the {what} stopped in {:.1}s", took.as_secs_f32()))
            }
            StopOutcome::Killed => self.log(&format!(
                "the {what} did not stop in {}s; killed it",
                STOP_TIMEOUT.as_secs()
            )),
        }
        if server.is_server {
            let _ = fs::remove_file(&self.record_path);
        }
    }

    /// Stops `server` on another thread; [`Stops::wait_idle`] waits for it.
    pub fn stop_in_background(self: &std::sync::Arc<Self>, server: ServerProcess) {
        self.stops.begin();
        let this = std::sync::Arc::clone(self);
        thread::spawn(move || {
            this.stop(server);
            this.stops.end();
        });
    }

    /// After the server exited on its own: stops what it started and left
    /// behind (the Solid Queue processes in its group, which keep its port
    /// open until they go), gently, then forgets its record, so starting it
    /// again finds its port free. A start waits for this ([`Stops`]).
    pub fn clean_up_after(self: &std::sync::Arc<Self>, pid: u32) {
        self.stops.begin();
        let this = std::sync::Arc::clone(self);
        thread::spawn(move || {
            if !cfg!(windows) {
                let group = format!("-{pid}");
                // The group outlives its leader while any member is alive, so
                // its id cannot have been given to another process.
                if signal(&group, "0") {
                    this.log(&format!(
                        "stopping what the server left running (process group {pid})"
                    ));
                    signal(&group, "TERM");
                    let deadline = Instant::now() + STOP_TIMEOUT;
                    while signal(&group, "0") && Instant::now() < deadline {
                        thread::sleep(STOP_POLL);
                    }
                    if signal(&group, "0") {
                        signal(&group, "KILL");
                        this.log("they did not stop in time; killed them");
                    }
                }
            }
            let _ = fs::remove_file(&this.record_path);
            this.stops.end();
        });
    }

    /// Stops a server an earlier run of the app left running on this data
    /// folder, if the record proves the process is that server.
    pub fn stop_leftover(&self) {
        let record = match read_record(&self.record_path, &self.data_dir) {
            Ok(Some(record)) => record,
            Ok(None) => return,
            Err(why) => {
                self.log(&format!("ignoring local-server.json: {why}"));
                let _ = fs::remove_file(&self.record_path);
                return;
            }
        };
        if !is_recorded_server(&record) {
            self.log(&format!(
                "pid {} is no longer the server an earlier run started; leaving it alone",
                record.pid
            ));
            let _ = fs::remove_file(&self.record_path);
            return;
        }
        let own_group = !cfg!(windows)
            && ps_field(record.pid, "pgid").as_deref() == Some(&record.pid.to_string());
        self.log(&format!(
            "an earlier run left its server running (pid {}, port {}); stopping it",
            record.pid, record.port
        ));
        let mut leftover = Leftover {
            record: &record,
            own_group,
        };
        match stop_within(&mut leftover, STOP_TIMEOUT, STOP_POLL) {
            StopOutcome::Killed => self.log(
                "the earlier server did not stop in time; killed it if it was still the server",
            ),
            _ => self.log("the earlier server stopped"),
        }
        let _ = fs::remove_file(&self.record_path);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    fn temp_dir(label: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "datum-server-test-{label}-{}-{}",
            std::process::id(),
            rand::random::<u32>()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn the_server_is_told_that_the_desktop_app_runs_it() {
        let dir = temp_dir("env");
        let mut cmd = Command::new("ruby");
        configure_rails_cmd(&mut cmd, Path::new("ruby"), &dir, &dir, &dir, "key", 1);
        let desktop = cmd.get_envs().find(|(name, _)| *name == "DATUM_DESKTOP");
        assert_eq!(desktop.unwrap().1, Some("1".as_ref()));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn choose_port_prefers_the_last_port_while_it_is_free() {
        let fresh = || Ok(5555);
        assert_eq!(choose_port(Some(4242), |_| true, fresh), Ok(4242));
        assert_eq!(choose_port(Some(4242), |p| p != 4242, fresh), Ok(5555));
        assert_eq!(choose_port(None, |_| true, fresh), Ok(5555));
        assert_eq!(choose_port(Some(0), |_| true, fresh), Ok(5555));
        assert!(choose_port(None, |_| true, || Err("no".into())).is_err());
    }

    #[test]
    fn a_port_in_use_is_not_available() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        assert!(!port_is_available(port));
        assert!(!port_is_available(0));
        // (Not checked after the drop: a parallel test may take the port.)
        drop(listener);
    }

    #[test]
    fn last_port_round_trips_and_rejects_junk() {
        let dir = temp_dir("port");
        let path = dir.join("local-port");
        assert_eq!(read_last_port(&path), None);
        write_last_port(&path, 4321).unwrap();
        assert_eq!(read_last_port(&path), Some(4321));
        for junk in ["", "0", "70000", "-1", "abc"] {
            fs::write(&path, junk).unwrap();
            assert_eq!(read_last_port(&path), None, "{junk:?}");
        }
        fs::remove_dir_all(dir).unwrap();
    }

    fn record(data_dir: &Path) -> ServerRecord {
        ServerRecord {
            pid: 4321,
            port: 3999,
            data_dir: data_dir.to_path_buf(),
            started: Some("Mon Dec 21 10:00:00 2026".into()),
            control: Some(Control {
                port: 4000,
                token: "abc".into(),
            }),
        }
    }

    #[test]
    fn record_round_trips_and_is_validated() {
        let dir = temp_dir("record");
        let data = dir.join("data");
        let path = dir.join("local-server.json");
        assert_eq!(read_record(&path, &data), Ok(None));

        let rec = record(&data);
        write_record(&path, &rec).unwrap();
        assert_eq!(read_record(&path, &data), Ok(Some(rec.clone())));
        assert!(read_record(&path, &dir.join("elsewhere")).is_err());

        for bad in [
            ServerRecord {
                pid: 0,
                ..rec.clone()
            },
            ServerRecord {
                pid: 1,
                ..rec.clone()
            },
            ServerRecord {
                pid: u32::MAX,
                ..rec.clone()
            },
            ServerRecord {
                port: 0,
                ..rec.clone()
            },
            ServerRecord {
                started: None,
                control: None,
                ..rec.clone()
            },
        ] {
            assert!(validate_record(&bad, &data).is_err(), "{bad:?}");
        }

        fs::write(&path, "{not json").unwrap();
        assert!(read_record(&path, &data).is_err());
        fs::write(&path, r#"{"pid": -5, "port": 1}"#).unwrap();
        assert!(read_record(&path, &data).is_err());
        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn a_recycled_pid_is_not_the_server() {
        let mut child = Command::new("sleep").arg("30").spawn().unwrap();
        let data = PathBuf::from("/nonexistent");
        let mut rec = ServerRecord {
            pid: child.id(),
            port: 1,
            data_dir: data,
            started: process_started(child.id()),
            control: None,
        };
        // Alive and started when recorded, but not Puma.
        assert!(rec.started.is_some());
        assert!(!is_recorded_server(&rec));
        // A different start time is a different process.
        rec.started = Some("Thu Jan  1 00:00:00 1970".into());
        assert!(!is_recorded_server(&rec));
        child.kill().unwrap();
        child.wait().unwrap();
    }

    /// Exits after `exits_after` polls once asked; `None` never exits.
    struct FakeChild {
        can_ask: bool,
        asked: bool,
        exits_after: Option<u32>,
        polls: Cell<u32>,
        killed: bool,
        exited: bool,
    }

    impl FakeChild {
        fn new(can_ask: bool, exits_after: Option<u32>) -> Self {
            Self {
                can_ask,
                asked: false,
                exits_after,
                polls: Cell::new(0),
                killed: false,
                exited: false,
            }
        }
    }

    impl Stoppable for FakeChild {
        fn request_stop(&mut self) -> bool {
            self.asked = true;
            self.can_ask
        }
        fn has_exited(&mut self) -> bool {
            if self.asked {
                self.polls.set(self.polls.get() + 1);
                if self.exits_after.is_some_and(|n| self.polls.get() > n) {
                    self.exited = true;
                }
            }
            self.exited || self.killed
        }
        fn force_kill(&mut self) {
            self.killed = true;
        }
    }

    const POLL: Duration = Duration::from_millis(5);

    #[test]
    fn a_child_that_stops_in_time_is_not_killed() {
        let mut child = FakeChild::new(true, Some(3));
        let outcome = stop_within(&mut child, Duration::from_secs(5), POLL);
        assert!(matches!(outcome, StopOutcome::Exited(_)), "{outcome:?}");
        assert!(child.asked && !child.killed);
    }

    #[test]
    fn a_child_that_ignores_the_request_is_killed_after_the_timeout() {
        let mut child = FakeChild::new(true, None);
        let started = Instant::now();
        let timeout = Duration::from_millis(150);
        assert_eq!(stop_within(&mut child, timeout, POLL), StopOutcome::Killed);
        assert!(started.elapsed() >= timeout);
        assert!(started.elapsed() < Duration::from_secs(5));
        assert!(child.killed);
    }

    #[test]
    fn a_child_that_cannot_be_asked_is_killed_at_once() {
        let mut child = FakeChild::new(false, None);
        let started = Instant::now();
        assert_eq!(
            stop_within(&mut child, Duration::from_secs(5), POLL),
            StopOutcome::Killed
        );
        assert!(started.elapsed() < Duration::from_secs(1));
    }

    #[test]
    fn a_child_already_gone_is_left_alone() {
        let mut child = FakeChild::new(true, None);
        child.exited = true;
        assert_eq!(
            stop_within(&mut child, Duration::from_secs(5), POLL),
            StopOutcome::AlreadyExited
        );
        assert!(!child.asked && !child.killed);
    }

    #[cfg(unix)]
    #[test]
    fn a_real_child_stops_on_sigterm() {
        let child = Command::new("sleep").arg("30").spawn().unwrap();
        let mut server = ServerProcess::new(child, None, false);
        let outcome = stop_within(&mut server, Duration::from_secs(5), POLL);
        assert!(matches!(outcome, StopOutcome::Exited(_)), "{outcome:?}");
    }

    #[test]
    fn stops_wait_until_background_work_ends() {
        let stops = std::sync::Arc::new(Stops::default());
        assert!(stops.wait_idle(Duration::from_millis(1)));
        stops.begin();
        assert!(!stops.wait_idle(Duration::from_millis(20)));
        let s = std::sync::Arc::clone(&stops);
        let t = thread::spawn(move || {
            thread::sleep(Duration::from_millis(30));
            s.end();
        });
        assert!(stops.wait_idle(Duration::from_secs(5)));
        t.join().unwrap();
    }

    #[test]
    fn only_an_exit_nobody_asked_for_while_in_use_is_reported() {
        use ExitVerdict::*;
        // (current, ready, quitting)
        for (args, expected) in [
            ((true, true, false), Unexpected),
            // Quit, a switch to a remote server, a retry: the app took it away first.
            ((false, true, false), Asked),
            ((true, true, true), Asked),
            ((false, false, true), Asked),
            // Still starting: start_local reports it.
            ((true, false, false), Starting),
        ] {
            assert_eq!(judge_exit(args.0, args.1, args.2), expected, "{args:?}");
        }
    }

    #[test]
    fn the_failure_screen_says_the_server_stopped_and_why_if_the_log_knows() {
        assert_eq!(
            stopped_message(None),
            "Datum's local server stopped. Start it again?"
        );
        assert_eq!(
            stopped_message(Some("Errno::ENOSPC: No space left on device")),
            "Datum's local server stopped. Start it again?\n\nThe log's last error: Errno::ENOSPC: No space left on device"
        );
    }

    #[test]
    fn the_reason_is_the_last_error_the_server_logged_since_it_was_ready() {
        let log = "\
Puma starting in single mode...
ActiveRecord::ConnectionNotEstablished: an error from an earlier start
[datum desktop] the local server is ready on port 4321
I, [2026-12-21] INFO -- : Started GET \"/\"
E, [2026-12-21] ERROR -- : SQLite3::FullException: database or disk is full
I, [2026-12-21] INFO -- : Completed 200 OK
[datum desktop] stopping the server (pid 5) with SIGTERM: an error of the app's own
";
        assert_eq!(
            exit_reason(log).as_deref(),
            Some("E, [2026-12-21] ERROR -- : SQLite3::FullException: database or disk is full")
        );

        // kill -9 leaves nothing behind it: no reason, and none from before the start.
        let quiet = "\
NoMethodError from an earlier run
[datum desktop] the local server is ready on port 4321
I, [2026-12-21] INFO -- : Completed 200 OK
";
        assert_eq!(exit_reason(quiet), None);
        assert_eq!(exit_reason(""), None);

        let long = format!(
            "[datum desktop] the local server is ready on port 1\nFATAL {}\n",
            "x".repeat(500)
        );
        let reason = exit_reason(&long).unwrap();
        assert_eq!(reason.chars().count(), 301);
        assert!(reason.starts_with("FATAL x") && reason.ends_with('…'));
    }

    #[test]
    fn the_tail_of_a_log_is_its_last_bytes() {
        let dir = temp_dir("tail");
        let path = dir.join("desktop.log");
        assert_eq!(read_tail(&path, 10), "");
        fs::write(&path, "first line\nsecond line\n").unwrap();
        assert_eq!(read_tail(&path, 12), "second line\n");
        assert_eq!(read_tail(&path, 1000), "first line\nsecond line\n");
        fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn a_watched_child_reports_its_exit_the_moment_it_happens() {
        let (tx, rx) = std::sync::mpsc::channel();
        let child = Command::new("sleep").arg("30").spawn().unwrap();
        let pid = child.id();
        let server = ServerProcess::watch(child, None, true, move |pid, watch, exited| {
            tx.send((pid, watch, exited)).unwrap();
        });
        assert_eq!(server.exited(), None);
        assert!(signal(&pid.to_string(), "KILL"));
        let (seen, watch, exited) = rx.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(seen, pid);
        assert!(server.is(&watch));
        assert!(!exited.success);
        assert!(exited.status.contains("9"), "{}", exited.status);
        assert_eq!(server.exited(), Some(exited));

        let other = ServerProcess::new(Command::new("true").spawn().unwrap(), None, false);
        assert!(!other.is(&watch));
        assert!(other.exit.wait(Duration::from_secs(5)).unwrap().success);
    }

    #[cfg(unix)]
    #[test]
    fn after_the_server_dies_what_it_left_running_is_stopped() {
        let dir = temp_dir("cleanup");
        fs::create_dir_all(dir.join("logs")).unwrap();
        let lifecycle = std::sync::Arc::new(Lifecycle::new(&dir));
        fs::write(&lifecycle.record_path, "{}").unwrap();
        // A leader and a member of its own group, as Puma and Solid Queue are.
        let mut cmd = Command::new("sh");
        cmd.args(["-c", "sleep 30 & echo started; wait"])
            .stdout(Stdio::piped());
        {
            use std::os::unix::process::CommandExt as _;
            cmd.process_group(0);
        }
        let mut leader = cmd.spawn().unwrap();
        let group = format!("-{}", leader.id());
        let mut started = [0u8; 8];
        leader
            .stdout
            .take()
            .unwrap()
            .read_exact(&mut started)
            .unwrap(); // the member has been started
        assert!(signal(&leader.id().to_string(), "KILL"));
        leader.wait().unwrap();
        assert!(signal(&group, "0"), "the member outlives its leader");

        lifecycle.clean_up_after(leader.id());
        assert!(lifecycle
            .stops
            .wait_idle(STOP_TIMEOUT + Duration::from_secs(2)));
        assert!(!signal(&group, "0"), "the member was stopped");
        assert!(!lifecycle.record_path.exists());
        let log = fs::read_to_string(&lifecycle.log_path).unwrap();
        assert!(
            log.contains("stopping what the server left running"),
            "{log}"
        );
        fs::remove_dir_all(dir).unwrap();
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

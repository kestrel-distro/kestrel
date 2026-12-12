//! kestrel-broker (Rust)
//!
//! Userspace half of the Kestrel kernel bridge: watch Hyprland's event
//! socket, classify the focused window, and move its process tree into the
//! matching cgroup v2 class under kestrel.slice for scx_kestrel. All
//! operations are delegated and unprivileged (cgroup writes, memory.reclaim);
//! never needs sudo or CAP_BPF. Behavior and KESTREL_BROKER_* env knobs match
//! the original bash broker.

use std::collections::{HashMap, HashSet};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

fn env(name: &str, def: &str) -> String { std::env::var(name).unwrap_or_else(|_| def.to_string()) }
fn log(msg: &str) { eprintln!("kestrel-broker: {msg}"); }

struct Cfg {
    class_root: PathBuf,
    reclaim_psi: f64,
    reclaim_bytes: String,
    reclaim_every: u64,
    bg_memory_high: String,
    poll: Duration,
    dry_run: bool,
}

fn default_class_root() -> PathBuf {
    let uid = libc_getuid();
    let base = PathBuf::from(format!("/sys/fs/cgroup/user.slice/user-{uid}.slice"));
    if let Ok(rd) = std::fs::read_dir(&base) {
        for e in rd.flatten() {
            let p = e.path();
            if p.is_dir() && p.file_name().map(|n| n.to_string_lossy().starts_with("user@")).unwrap_or(false) {
                return p.join("kestrel.slice");
            }
        }
    }
    base.join("kestrel.slice")
}

// libc-free uid: parse from /proc/self/status.
fn libc_getuid() -> u32 {
    if let Ok(s) = std::fs::read_to_string("/proc/self/status") {
        for l in s.lines() {
            if let Some(rest) = l.strip_prefix("Uid:") {
                if let Some(first) = rest.split_whitespace().next() {
                    if let Ok(u) = first.parse() { return u; }
                }
            }
        }
    }
    1000
}

impl Cfg {
    fn from_env() -> Self {
        Cfg {
            class_root: PathBuf::from(env("KESTREL_BROKER_CLASS_ROOT", &default_class_root().to_string_lossy())),
            reclaim_psi: env("KESTREL_BROKER_RECLAIM_PSI", "10.00").parse().unwrap_or(10.0),
            reclaim_bytes: env("KESTREL_BROKER_RECLAIM_BYTES", "256M"),
            reclaim_every: env("KESTREL_BROKER_RECLAIM_EVERY", "5").parse().unwrap_or(5),
            bg_memory_high: env("KESTREL_BROKER_BG_MEMORY_HIGH", "768M"),
            poll: Duration::from_secs_f64(env("KESTREL_BROKER_POLL", "0.25").parse().unwrap_or(0.25)),
            dry_run: env("KESTREL_BROKER_DRY_RUN", "0") == "1",
        }
    }
    fn class_dir(&self, c: &str) -> PathBuf { self.class_root.join(format!("kestrel-{c}.slice")) }
}

/// Map a Hyprland window class to a Kestrel class. Unknown = unplaced.
fn classify(class: &str) -> Option<&'static str> {
    let c = class.to_lowercase();
    if c.contains("foot") { Some("term") }
    else if c.contains("zen") || c.contains("firefox") { Some("browser") }
    else if ["pipewire", "wireplumber", "pw-", "jack", "easyeffects"].iter().any(|p| c.contains(p)) { Some("audio") }
    else if ["gamescope", "steam", "proton", "wine", "lutris", "heroic"].iter().any(|p| c.contains(p)) { Some("game") }
    else { None }
}

fn write_file(path: &Path, data: &str) {
    if let Some(parent) = path.parent() { let _ = std::fs::create_dir_all(parent); }
    let _ = std::fs::write(path, data);
}

/// Pids whose /proc/<pid>/comm matches exactly (pgrep -x replacement).
fn pgrep_exact(comm: &str) -> Vec<u32> {
    let mut out = Vec::new();
    if let Ok(rd) = std::fs::read_dir("/proc") {
        for e in rd.flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            if let Ok(pid) = name.parse::<u32>() {
                if let Ok(c) = std::fs::read_to_string(format!("/proc/{pid}/comm")) {
                    if c.trim() == comm { out.push(pid); }
                }
            }
        }
    }
    out
}

/// Every live process in a tree, parents before children.
fn tree_pids(root: u32) -> Vec<u32> {
    let mut out = Vec::new();
    let mut seen: HashSet<u32> = HashSet::new();
    let mut stack = vec![root];
    while let Some(pid) = stack.pop() {
        if !seen.insert(pid) { continue }
        out.push(pid);
        if let Ok(rd) = std::fs::read_dir(format!("/proc/{pid}/task")) {
            for t in rd.flatten() {
                if let Ok(kids) = std::fs::read_to_string(t.path().join("children")) {
                    for k in kids.split_whitespace() {
                        if let Ok(p) = k.parse::<u32>() { stack.push(p); }
                    }
                }
            }
        }
    }
    out
}

fn json_int(s: &str, key: &str) -> Option<i64> {
    let pat = format!("\"{key}\"");
    let i = s.find(&pat)?;
    let rest = s[i + pat.len()..].trim_start().strip_prefix(':')?.trim_start();
    rest.chars().take_while(|c| c.is_ascii_digit() || *c == '-').collect::<String>().parse().ok()
}

fn json_str(s: &str, key: &str) -> Option<String> {
    let pat = format!("\"{key}\"");
    let i = s.find(&pat)?;
    let rest = s[i + pat.len()..].trim_start().strip_prefix(':')?.trim_start().strip_prefix('"')?;
    let mut out = String::new();
    let mut chars = rest.chars();
    while let Some(c) = chars.next() {
        match c {
            '"' => return Some(out),
            '\\' => { out.push(chars.next()?); }
            _ => out.push(c),
        }
    }
    None
}

/// Parse PSI `avg60=` from a `some` line. Returns None if absent.
fn psi_avg60(text: &str) -> Option<f64> {
    for line in text.lines() {
        if line.starts_with("some") {
            for tok in line.split_whitespace() {
                if let Some(v) = tok.strip_prefix("avg60=") { return v.parse().ok(); }
            }
        }
    }
    None
}

struct Broker {
    cfg: Cfg,
    hypr_dir: Option<PathBuf>,
    placed_pid: u32,
    placed_class: &'static str,
    last_reclaim: Instant,
}

impl Broker {
    fn move_pid(&self, pid: u32, dir: &Path) {
        if pid == 0 || !Path::new(&format!("/proc/{pid}")).exists() { return; }
        if self.cfg.dry_run { log(&format!("move {pid} -> {}", dir.display())); return; }
        let _ = std::fs::create_dir_all(dir);
        write_file(&dir.join("cgroup.procs"), &format!("{pid}\n"));
    }

    fn move_tree(&self, pid: u32, dir: &Path) {
        if pid == 0 { return; }
        for p in tree_pids(pid) { self.move_pid(p, dir); }
    }

    fn focused(&self) -> (u32, String) {
        let Some(dir) = &self.hypr_dir else { return (0, String::new()) };
        let Some(resp) = socket1_query(dir, "j/activewindow") else { return (0, String::new()) };
        (json_int(&resp, "pid").unwrap_or(0) as u32, json_str(&resp, "class").unwrap_or_default())
    }

    fn place(&mut self) {
        let (pid, class) = self.focused();
        let kclass = classify(&class).unwrap_or("");
        if self.placed_pid != 0 && self.placed_pid != pid && self.placed_class == "browser" {
            let bg = self.cfg.class_dir("browser").join("background");
            self.move_tree(self.placed_pid, &bg);
            write_file(&bg.join("memory.reclaim"), &env("KESTREL_BROKER_RECLAIM_ON_BACKGROUND", "256M"));
        }
        if !kclass.is_empty() && pid != 0 {
            match kclass {
                "browser" => self.move_tree(pid, &self.cfg.class_dir("browser").join("active")),
                "term" => self.move_tree(pid, &self.cfg.class_dir("term")),
                "game" => self.move_tree(pid, &self.cfg.class_dir("game")),
                other => self.move_pid(pid, &self.cfg.class_dir(other)),
            }
        }
        let audio = self.cfg.class_dir("audio");
        for name in ["pipewire", "wireplumber", "pipewire-pulse"] {
            for p in pgrep_exact(name) { self.move_pid(p, &audio); }
        }
        let term = self.cfg.class_dir("term");
        for name in ["foot", "footclient"] {
            for p in pgrep_exact(name) { self.move_pid(p, &term); }
        }
        let desktop = self.cfg.class_dir("desktop");
        for name in ["quickshell", "kestrel-shell"] {
            for p in pgrep_exact(name) { self.move_pid(p, &desktop); }
        }
        self.placed_pid = pid;
        self.placed_class = match kclass { "browser" => "browser", "term" => "term", "game" => "game", "audio" => "audio", _ => "" };
    }

    fn maybe_reclaim(&mut self) {
        if self.last_reclaim.elapsed() < Duration::from_secs(self.cfg.reclaim_every) { return; }
        self.last_reclaim = Instant::now();
        let bg = self.cfg.class_dir("browser").join("background");
        if !bg.join("cgroup.procs").exists() { return; }
        if std::fs::read_to_string(bg.join("cgroup.procs")).map(|s| s.trim().is_empty()).unwrap_or(true) { return; }
        let psi_file = if bg.join("memory.pressure").exists() { bg.join("memory.pressure") } else { PathBuf::from("/proc/pressure/memory") };
        let Ok(text) = std::fs::read_to_string(&psi_file) else { return };
        let Some(avg) = psi_avg60(&text) else { return };
        if avg > self.cfg.reclaim_psi {
            write_file(&bg.join("memory.reclaim"), &self.cfg.reclaim_bytes);
        }
    }

    fn setup(&self) {
        for c in ["desktop", "audio", "term", "browser", "game", "background"] {
            let _ = std::fs::create_dir_all(self.cfg.class_dir(c));
        }
        let browser = self.cfg.class_dir("browser");
        write_file(&browser.join("cgroup.subtree_control"), "+cpu +memory");
        let _ = std::fs::create_dir_all(browser.join("active"));
        let _ = std::fs::create_dir_all(browser.join("background"));
        write_file(&browser.join("active/cpu.weight"), "1000");
        write_file(&browser.join("background/cpu.weight"), "100");
        write_file(&browser.join("background/memory.high"), &self.cfg.bg_memory_high);
        self.set_uclamp(&self.cfg.class_dir("desktop"), "50.00", "100.00");
        self.set_uclamp(&self.cfg.class_dir("audio"), "60.00", "100.00");
        self.set_uclamp(&self.cfg.class_dir("term"), "30.00", "100.00");
        self.set_uclamp(&browser.join("active"), "20.00", "100.00");
        self.set_uclamp(&browser.join("background"), "0.00", "50.00");
        self.set_uclamp(&self.cfg.class_dir("game"), "60.00", "100.00");
    }

    fn set_uclamp(&self, dir: &Path, min: &str, max: &str) {
        if dir.join("cpu.uclamp.min").exists() && dir.join("cpu.uclamp.max").exists() {
            write_file(&dir.join("cpu.uclamp.min"), min);
            write_file(&dir.join("cpu.uclamp.max"), max);
        }
    }
}

fn hypr_dir() -> Option<PathBuf> {
    if let Ok(d) = std::env::var("KESTREL_HYPR_DIR") { return Some(PathBuf::from(d)); }
    let root = PathBuf::from(std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into()));
    if let Ok(sig) = std::env::var("HYPRLAND_INSTANCE_SIGNATURE") {
        return Some(root.join("hypr").join(sig));
    }
    let mut ents: Vec<_> = std::fs::read_dir(root.join("hypr")).ok()?.flatten().collect();
    ents.sort_by_key(|e| e.path());
    ents.into_iter().map(|e| e.path()).find(|p| p.is_dir())
}

fn socket1_query(dir: &Path, req: &str) -> Option<String> {
    let mut s = UnixStream::connect(dir.join(".socket.sock")).ok()?;
    s.set_read_timeout(Some(Duration::from_secs(5))).ok()?;
    s.write_all(req.as_bytes()).ok()?;
    let mut buf = String::new();
    let mut chunk = [0u8; 8192];
    loop {
        match s.read(&mut chunk) {
            Ok(0) => break,
            Ok(n) => buf.push_str(&String::from_utf8_lossy(&chunk[..n])),
            Err(_) => break,
        }
    }
    if buf.is_empty() { None } else { Some(buf) }
}

static STOP: AtomicBool = AtomicBool::new(false);

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let once = args.iter().any(|a| a == "--once");
    let mut broker = Broker {
        cfg: Cfg::from_env(),
        hypr_dir: hypr_dir(),
        placed_pid: 0,
        placed_class: "",
        last_reclaim: Instant::now() - Duration::from_secs(3600),
    };
    broker.setup();
    broker.place();
    if once { return; }

    // Event loop: one socket2 stream, no socat, no poll. Reconnect on EOF.
    loop {
        if STOP.load(Ordering::Relaxed) { return; }
        let Some(dir) = broker.hypr_dir.clone() else { break };
        let sock = dir.join(".socket2.sock");
        if !sock.exists() {
            log(&format!("polling every {}s (no event socket)", broker.cfg.poll.as_secs_f64()));
            loop {
                broker.place();
                broker.maybe_reclaim();
                std::thread::sleep(broker.cfg.poll);
            }
        }
        let Ok(stream) = UnixStream::connect(&sock) else {
            std::thread::sleep(Duration::from_millis(500));
            continue;
        };
        log("watching the compositor event socket");
        broker.place();
        let reader = BufReader::new(stream);
        for line in reader.lines() {
            let Ok(line) = line else { break };
            match line.split(">>").next().unwrap_or("") {
                "activewindow" | "openwindow" | "closewindow" => { broker.place(); broker.maybe_reclaim(); }
                "movewindow" | "fullscreen" | "workspace" => broker.maybe_reclaim(),
                _ => {}
            }
        }
        std::thread::sleep(Duration::from_millis(250));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classifies_like_bash() {
        assert_eq!(classify("foot"), Some("term"));
        assert_eq!(classify("FootClient"), Some("term"));
        assert_eq!(classify("zen"), Some("browser"));
        assert_eq!(classify("firefox"), Some("browser"));
        assert_eq!(classify("WirePlumber"), Some("audio"));
        assert_eq!(classify("steam_app_1"), Some("game"));
        assert_eq!(classify("unknownapp"), None);
    }

    #[test]
    fn parses_psi_avg60() {
        let t = "some avg10=1.23 avg60=10.50 avg300=4.00 total=123\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n";
        assert_eq!(psi_avg60(t), Some(10.5));
        assert_eq!(psi_avg60("full avg60=9.99\n"), None);
    }

    #[test]
    fn tree_includes_self() {
        let me = std::process::id();
        assert!(tree_pids(me).contains(&me));
    }

    #[test]
    fn parses_activewindow_json() {
        let s = r#"{"address":"0x1","class":"foot","pid":4242,"workspace":{"id":1}}"#;
        assert_eq!(json_int(s, "pid"), Some(4242));
        assert_eq!(json_str(s, "class").as_deref(), Some("foot"));
    }
}

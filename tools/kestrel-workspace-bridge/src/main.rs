//! kestrel-workspace-bridge
//!
//! One persistent subscription to Hyprland's event socket (.socket2.sock),
//! republished as newline-JSON state lines on a local unix socket so the
//! shell never forks `hyprctl` to poll workspace state.
//!
//! Protocol (server -> client, one JSON object per line, sent on connect
//! and on every change):
//!   {"focused":3,"occupied":[1,2,5]}
//! Protocol (client -> server):
//!   {"focus":4}        -> dispatch workspace 4 via the command socket
//!
//! Env:
//!   KESTREL_HYPR_DIR    override Hyprland instance dir (tests)
//!   KESTREL_BRIDGE_SOCK override listen socket path (tests)

use std::collections::{BTreeSet, HashMap};
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Default, Clone)]
struct State {
    focused: i64,
    occupied: BTreeSet<i64>,
    /// addr -> workspace, and per-workspace live window count (seeded by sync).
    addr_ws: HashMap<String, i64>,
    counts: HashMap<i64, i64>,
}

impl State {
    fn state_json(&self) -> String {
        let occ: Vec<String> = self.occupied.iter().map(|n| n.to_string()).collect();
        format!("{{\"focused\":{},\"occupied\":[{}]}}", self.focused, occ.join(","))
    }

    fn recompute_occupied(&mut self) {
        self.occupied = self.counts.iter().filter(|(_, &c)| c > 0).map(|(&ws, _)| ws).collect();
    }

    fn sync(&mut self, focused: i64, workspaces: &[(i64, i64)]) {
        self.focused = focused;
        self.counts = workspaces.iter().copied().collect();
        self.recompute_occupied();
    }

    /// Apply one socket2 event line (`event>>args`). Returns true if state changed.
    fn apply_event(&mut self, line: &str) -> bool {
        let Some((ev, args)) = line.trim().split_once(">>") else { return false };
        match ev {
            "workspace" => {
                let Ok(n) = args.trim().parse::<i64>() else { return false };
                if self.focused == n { return false }
                self.focused = n;
                true
            }
            "focusedmon" => {
                // focusedmon>>MON,WORKSPACE
                let Some((_, ws)) = args.rsplit_once(',') else { return false };
                let Ok(n) = ws.trim().parse::<i64>() else { return false };
                if self.focused == n { return false }
                self.focused = n;
                true
            }
            "createwindow" => {
                // createwindow>>ADDR,WORKSPACE,CLASS,TITLE (title may contain commas)
                let mut it = args.splitn(4, ',');
                let (Some(addr), Some(ws)) = (it.next(), it.next()) else { return false };
                let Ok(ws) = ws.trim().parse::<i64>() else { return false };
                self.addr_ws.insert(addr.trim().to_string(), ws);
                *self.counts.entry(ws).or_insert(0) += 1;
                self.recompute_occupied();
                true
            }
            "closewindow" | "destroywindow" => {
                let addr = args.trim();
                if let Some(ws) = self.addr_ws.remove(addr) {
                    if let Some(c) = self.counts.get_mut(&ws) { *c = (*c - 1).max(0); }
                    self.recompute_occupied();
                    return true;
                }
                // Unknown addr (predates the map): caller should resync.
                self.counts.clear();
                self.recompute_occupied();
                true
            }
            _ => false,
        }
    }
}

/// Extract `"key":<int>` for the first occurrence (flat objects only are
/// needed for `activeworkspace -j`).
fn json_int(s: &str, key: &str) -> Option<i64> {
    let pat = format!("\"{key}\"");
    let i = s.find(&pat)?;
    let rest = s[i + pat.len()..].trim_start().strip_prefix(':')?.trim_start();
    let num: String = rest.chars().take_while(|c| c.is_ascii_digit() || *c == '-').collect();
    num.parse().ok()
}

/// Parse `workspaces -j`: array of flat objects -> (id, windows) pairs.
fn parse_workspaces(s: &str) -> Vec<(i64, i64)> {
    let mut out = Vec::new();
    let mut depth = 0i32;
    let mut start = 0usize;
    for (i, c) in s.char_indices() {
        match c {
            '{' => { if depth == 0 { start = i } depth += 1; }
            '}' => {
                depth -= 1;
                if depth == 0 {
                    let obj = &s[start..=i];
                    if let (Some(id), Some(w)) = (json_int(obj, "id"), json_int(obj, "windows")) {
                        out.push((id, w));
                    }
                }
            }
            _ => {}
        }
    }
    out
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

fn bridge_sock() -> PathBuf {
    if let Ok(p) = std::env::var("KESTREL_BRIDGE_SOCK") { return PathBuf::from(p); }
    let root = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(root).join("kestrel-workspace.sock")
}

fn socket1_query(dir: &std::path::Path, req: &str) -> Option<String> {
    // Mirrors hyprctl: one request, then read until the server closes.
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

fn sync_state(dir: &std::path::Path) -> Option<State> {
    let ws = socket1_query(dir, "j/workspaces")?;
    let active = socket1_query(dir, "j/activeworkspace")?;
    let mut st = State::default();
    st.sync(json_int(&active, "id")?, &parse_workspaces(&ws));
    Some(st)
}

type Clients = Arc<Mutex<Vec<UnixStream>>>;

fn broadcast(clients: &Clients, line: &str) {
    let mut v = clients.lock().unwrap();
    v.retain_mut(|c| writeln!(c, "{line}").is_ok());
}

fn main() {
    let dir = match hypr_dir() {
        Some(d) if d.join(".socket2.sock").exists() => d,
        _ => { eprintln!("kestrel-workspace-bridge: no Hyprland instance socket found"); std::process::exit(1); }
    };
    let sock_path = bridge_sock();
    if let Some(parent) = sock_path.parent() { let _ = std::fs::create_dir_all(parent); }
    let _ = std::fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path).expect("bind bridge socket");
    let state = Arc::new(Mutex::new(sync_state(&dir).unwrap_or_default()));
    let clients: Clients = Arc::new(Mutex::new(Vec::new()));

    // Client server: send current state, then forward focus commands.
    {
        let state = Arc::clone(&state);
        let clients = Arc::clone(&clients);
        let dir = dir.clone();
        std::thread::spawn(move || {
            for conn in listener.incoming() {
                let Ok(mut conn) = conn else { continue };
                let cur = state.lock().unwrap().state_json();
                if writeln!(conn, "{cur}").is_err() { continue }
                let mut w = conn.try_clone().unwrap();
                clients.lock().unwrap().push(w.try_clone().unwrap());
                let dir = dir.clone();
                std::thread::spawn(move || {
                    let mut r = BufReader::new(conn);
                    let mut line = String::new();
                    loop {
                        line.clear();
                        match r.read_line(&mut line) {
                            Ok(0) | Err(_) => break,
                            Ok(_) => {
                                if let Some(n) = json_int(&line, "focus") {
                                    let _ = socket1_query(&dir, &format!("dispatch hl.dsp.focus({{ workspace = \"{n}\" }})"));
                                }
                            }
                        }
                    }
                    let _ = w.shutdown(std::net::Shutdown::Both);
                });
            }
        });
    }

    // Event feed: (re)connect to socket2, resync, republish on change.
    let mut last_sent = String::new();
    loop {
        let Ok(stream) = UnixStream::connect(dir.join(".socket2.sock")) else {
            std::thread::sleep(Duration::from_millis(500));
            continue;
        };
        if let Some(fresh) = sync_state(&dir) {
            let mut st = state.lock().unwrap();
            *st = fresh;
            let line = st.state_json();
            drop(st);
            if line != last_sent { last_sent = line.clone(); broadcast(&clients, &line); }
        }
        let reader = BufReader::new(stream);
        for line in reader.lines() {
            let Ok(line) = line else { break };
            let mut st = state.lock().unwrap();
            let resync = (line.starts_with("closewindow>>") || line.starts_with("destroywindow>>"))
                && !st.addr_ws.contains_key(line.split(">>").nth(1).unwrap_or("").trim());
            let changed = st.apply_event(&line);
            if resync {
                drop(st);
                if let Some(fresh) = sync_state(&dir) {
                    let mut st = state.lock().unwrap();
                    // Keep the addr map; only counts/focus are refreshed.
                    let addrs = std::mem::take(&mut st.addr_ws);
                    *st = fresh;
                    st.addr_ws = addrs;
                    let l = st.state_json();
                    drop(st);
                    if l != last_sent { last_sent = l.clone(); broadcast(&clients, &l); }
                }
                continue;
            }
            if changed {
                let l = st.state_json();
                drop(st);
                if l != last_sent { last_sent = l.clone(); broadcast(&clients, &l); }
            }
        }
        std::thread::sleep(Duration::from_millis(250));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_workspaces_json() {
        let s = r#"[{"id":1,"windows":2},{"id":-99,"windows":0},{"id":3,"windows":1,"lastwindow":"0x1"}]"#;
        assert_eq!(parse_workspaces(s), vec![(1, 2), (-99, 0), (3, 1)]);
        assert_eq!(json_int(r#"{"id":4,"name":"4"}"#, "id"), Some(4));
    }

    #[test]
    fn applies_events() {
        let mut st = State::default();
        st.sync(1, &[(1, 1), (2, 0)]);
        assert_eq!(st.state_json(), "{\"focused\":1,\"occupied\":[1]}");
        assert!(st.apply_event("workspace>>2"));
        assert!(st.apply_event("createwindow>>0xabc,2,foot,Terminal"));
        assert_eq!(st.state_json(), "{\"focused\":2,\"occupied\":[1,2]}");
        assert!(st.apply_event("closewindow>>0xabc"));
        assert_eq!(st.state_json(), "{\"focused\":2,\"occupied\":[1]}");
        assert!(!st.apply_event("activewindow>>foot,Terminal"));
    }
}

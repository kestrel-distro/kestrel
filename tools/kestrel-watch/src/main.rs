//! kestrel-watch
//!
//! One inotify fd for the whole session: watches the given directories
//! recursively and republishes events as newline-JSON on a unix socket
//! so shell services stop growing their own watcher subprocesses
//! (inotifywait) or FileView pollers per directory.
//!
//! Usage: kestrel-watch DIR [DIR...]
//! Env: KESTREL_WATCH_SOCK (default $XDG_RUNTIME_DIR/kestrel-watch.sock)
//! Line: {"dir":"/watched/dir","name":"file","event":"close_write"}

use std::collections::HashMap;
use std::ffi::CString;
use std::io::Write;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

const MASK: u32 = libc::IN_CLOSE_WRITE | libc::IN_MODIFY | libc::IN_CREATE
    | libc::IN_DELETE | libc::IN_MOVED_FROM | libc::IN_MOVED_TO
    | libc::IN_DELETE_SELF | libc::IN_MOVE_SELF | libc::IN_ATTRIB;

fn mask_names(mask: u32) -> Vec<&'static str> {
    let mut v = Vec::new();
    if mask & libc::IN_CLOSE_WRITE != 0 { v.push("close_write"); }
    if mask & libc::IN_MODIFY != 0 { v.push("modify"); }
    if mask & libc::IN_CREATE != 0 { v.push("create"); }
    if mask & libc::IN_DELETE != 0 { v.push("delete"); }
    if mask & libc::IN_MOVED_FROM != 0 { v.push("moved_from"); }
    if mask & libc::IN_MOVED_TO != 0 { v.push("moved_to"); }
    if mask & libc::IN_DELETE_SELF != 0 { v.push("delete_self"); }
    if mask & libc::IN_MOVE_SELF != 0 { v.push("move_self"); }
    if mask & libc::IN_ATTRIB != 0 { v.push("attrib"); }
    if mask & libc::IN_IGNORED != 0 { v.push("ignored"); }
    v
}

fn json_escape(s: &str) -> String {
    let mut o = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            '\n' => o.push_str("\\n"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            _ => o.push(c),
        }
    }
    o
}

fn add_watch_recursive(fd: i32, root: &Path, map: &mut HashMap<i32, PathBuf>) {
    let mut stack = vec![root.to_path_buf()];
    while let Some(p) = stack.pop() {
        let Ok(c) = CString::new(p.to_string_lossy().as_ref()) else { continue };
        let wd = unsafe { libc::inotify_add_watch(fd, c.as_ptr(), MASK) };
        if wd >= 0 { map.insert(wd, p.clone()); }
        if let Ok(rd) = std::fs::read_dir(&p) {
            for e in rd.flatten() {
                let path = e.path();
                if path.is_dir() { stack.push(path); }
            }
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() {
        eprintln!("usage: kestrel-watch DIR [DIR...]");
        std::process::exit(2);
    }
    let sock_path = std::env::var("KESTREL_WATCH_SOCK").map(PathBuf::from).unwrap_or_else(|_| {
        let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
        PathBuf::from(rt).join("kestrel-watch.sock")
    });
    if let Some(parent) = sock_path.parent() { let _ = std::fs::create_dir_all(parent); }
    let _ = std::fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path).expect("bind watch socket");
    let clients: Arc<Mutex<Vec<UnixStream>>> = Arc::new(Mutex::new(Vec::new()));
    {
        let clients = Arc::clone(&clients);
        std::thread::spawn(move || {
            for c in listener.incoming() {
                if let Ok(c) = c { clients.lock().unwrap().push(c); }
            }
        });
    }

    let fd = unsafe { libc::inotify_init1(libc::IN_CLOEXEC) };
    if fd < 0 { eprintln!("kestrel-watch: inotify_init1: {}", std::io::Error::last_os_error()); std::process::exit(1); }
    let mut wd_map: HashMap<i32, PathBuf> = HashMap::new();
    for a in &args { add_watch_recursive(fd, Path::new(a), &mut wd_map); }
    eprintln!("kestrel-watch: watching {} dirs ({} watches)", args.len(), wd_map.len());

    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let n = unsafe { libc::read(fd, buf.as_mut_ptr() as *mut libc::c_void, buf.len()) };
        if n <= 0 { continue; }
        let mut off = 0usize;
        while off + 16 <= n as usize {
            let ev = unsafe { &*(buf[off..].as_ptr() as *const libc::inotify_event) };
            let name_len = ev.len as usize;
            let name = if name_len > 0 {
                let bytes = &buf[off + 16..off + 16 + name_len];
                let end = bytes.iter().position(|&b| b == 0).unwrap_or(bytes.len());
                String::from_utf8_lossy(&bytes[..end]).into_owned()
            } else { String::new() };
            let dir = wd_map.get(&ev.wd).map(|p| p.to_string_lossy().into_owned())
                .unwrap_or_default();
            for m in mask_names(ev.mask as u32) {
                let line = format!("{{\"dir\":\"{}\",\"name\":\"{}\",\"event\":\"{}\"}}",
                    json_escape(&dir), json_escape(&name), m);
                clients.lock().unwrap().retain_mut(|c| writeln!(c, "{line}").is_ok());
            }
            if ev.mask as u32 & libc::IN_ISDIR != 0 && ev.mask as u32 & libc::IN_CREATE != 0 {
                if let Some(base) = wd_map.get(&ev.wd).cloned() {
                    add_watch_recursive(fd, &base.join(&name), &mut wd_map);
                }
            }
            if ev.mask as u32 & libc::IN_IGNORED != 0 { wd_map.remove(&ev.wd); }
            off += 16 + name_len;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mask_names_basic() {
        assert!(mask_names(libc::IN_CLOSE_WRITE).contains(&"close_write"));
        assert!(mask_names(libc::IN_CREATE | libc::IN_ISDIR).contains(&"create"));
        assert!(mask_names(libc::IN_ATTRIB).contains(&"attrib"));
        assert!(mask_names(0).is_empty());
    }

    #[test]
    fn escapes_json() {
        assert_eq!(json_escape("a\"b\\c\nd"), "a\\\"b\\\\c\\nd");
    }
}

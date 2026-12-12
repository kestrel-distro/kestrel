use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::mpsc;
use std::time::Duration;

struct FakeHypr { dir: PathBuf, child: Child }

fn fake_socket1(dir: &std::path::Path, focus_rx: mpsc::Sender<String>) {
    let l = UnixListener::bind(dir.join(".socket.sock")).unwrap();
    std::thread::spawn(move || {
        for c in l.incoming() {
            let Ok(mut c) = c else { continue };
            let mut req = String::new();
            let mut buf = [0u8; 4096];
            let _ = c.set_read_timeout(Some(Duration::from_millis(300)));
            if let Ok(n) = c.read(&mut buf) { req = String::from_utf8_lossy(&buf[..n]).into_owned(); }
            let resp = if req.starts_with("j/workspaces") {
                r#"[{"id":1,"windows":1},{"id":2,"windows":0}]"#
            } else if req.starts_with("j/activeworkspace") {
                r#"{"id":1}"#
            } else {
                let _ = focus_rx.send(req.trim().to_string());
                "ok"
            };
            let _ = c.write_all(resp.as_bytes());
        }
    });
}

fn fake_socket2(dir: &std::path::Path) -> mpsc::Sender<String> {
    let l = UnixListener::bind(dir.join(".socket2.sock")).unwrap();
    let (tx, rx) = mpsc::channel::<String>();
    std::thread::spawn(move || {
        if let Ok((mut c, _)) = l.accept() {
            for ev in rx {
                let _ = writeln!(c, "{ev}");
                let _ = c.flush();
                std::thread::sleep(Duration::from_millis(20));
            }
        }
    });
    tx
}

#[test]
fn bridge_publishes_state_and_focuses() {
    let base = std::env::temp_dir().join(format!("kwb-test-{}", std::process::id()));
    let hypr = base.join("hypr");
    std::fs::create_dir_all(&hypr).unwrap();
    let sock = base.join("bridge.sock");
    let (focus_tx, focus_rx) = mpsc::channel();
    fake_socket1(&hypr, focus_tx);
    let ev_tx = fake_socket2(&hypr);

    let child = Command::new(env!("CARGO_BIN_EXE_kestrel-workspace-bridge"))
        .env("KESTREL_HYPR_DIR", &hypr)
        .env("KESTREL_BRIDGE_SOCK", &sock)
        .stdout(Stdio::null()).stderr(Stdio::null())
        .spawn().unwrap();
    let mut fake = FakeHypr { dir: hypr, child };

    // Wait for bridge socket, connect, expect initial state.
    let mut client = None;
    for _ in 0..50 {
        if let Ok(c) = UnixStream::connect(&sock) { client = Some(c); break }
        std::thread::sleep(Duration::from_millis(100));
    }
    let mut client = client.expect("bridge socket never appeared");
    client.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let mut r = BufReader::new(client.try_clone().unwrap());
    let mut line = String::new();
    r.read_line(&mut line).unwrap();
    assert_eq!(line.trim(), r#"{"focused":1,"occupied":[1]}"#, "initial state");

    // Event: switch workspace + open a window there.
    ev_tx.send("workspace>>2".into()).unwrap();
    ev_tx.send("createwindow>>0x1a,2,foot,Term".into()).unwrap();
    line.clear();
    r.read_line(&mut line).unwrap();
    assert_eq!(line.trim(), r#"{"focused":2,"occupied":[1]}"#, "workspace event");
    line.clear();
    r.read_line(&mut line).unwrap();
    assert_eq!(line.trim(), r#"{"focused":2,"occupied":[1,2]}"#, "createwindow event");

    // Focus command round-trips to socket1.
    writeln!(client, r#"{{"focus":5}}"#).unwrap();
    let got = focus_rx.recv_timeout(Duration::from_secs(5)).expect("no focus dispatch");
    assert_eq!(got, r#"dispatch hl.dsp.focus({ workspace = "5" })"#);

    fake.child.kill().unwrap();
    let _ = fake.child.wait();
    let _ = std::fs::remove_dir_all(&fake.dir);
}

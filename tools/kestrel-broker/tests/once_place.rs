use std::io::{Read, Write};
use std::os::unix::net::UnixListener;
use std::process::Command;

#[test]
fn once_places_focused_window_in_dry_run() {
    let base = std::env::temp_dir().join(format!("kbroker-test-{}", std::process::id()));
    let hypr = base.join("hypr");
    let root = base.join("classes");
    std::fs::create_dir_all(&hypr).unwrap();

    let pid = std::process::id();
    let l = UnixListener::bind(hypr.join(".socket.sock")).unwrap();
    std::thread::spawn(move || {
        if let Ok((mut c, _)) = l.accept() {
            let mut buf = [0u8; 4096];
            let _ = c.set_read_timeout(Some(std::time::Duration::from_millis(300)));
            let _ = c.read(&mut buf);
            let resp = format!(r#"{{"class":"foot","pid":{pid}}}"#);
            let _ = c.write_all(resp.as_bytes());
        }
    });

    let out = Command::new(env!("CARGO_BIN_EXE_kestrel-broker"))
        .arg("--once")
        .env("KESTREL_HYPR_DIR", &hypr)
        .env("KESTREL_BROKER_CLASS_ROOT", &root)
        .env("KESTREL_BROKER_DRY_RUN", "1")
        .output().unwrap();
    let stderr = String::from_utf8_lossy(&out.stderr).into_owned();
    assert!(out.status.success(), "broker --once failed: {stderr}");
    assert!(stderr.contains(&format!("move {pid} ->")), "expected dry-run move in: {stderr}");
    assert!(stderr.contains("kestrel-term.slice"), "expected term class in: {stderr}");
    // setup() created the class tree with the documented weights.
    let w = std::fs::read_to_string(root.join("kestrel-browser.slice/active/cpu.weight")).unwrap();
    assert_eq!(w, "1000");
    let _ = std::fs::remove_dir_all(&base);
}

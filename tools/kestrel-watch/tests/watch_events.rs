use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::process::{Command, Stdio};
use std::time::Duration;

#[test]
fn publishes_close_write_events() {
    let base = std::env::temp_dir().join(format!("kwatch-test-{}", std::process::id()));
    let watched = base.join("watched/sub");
    std::fs::create_dir_all(&watched).unwrap();
    let sock = base.join("watch.sock");

    let mut child = Command::new(env!("CARGO_BIN_EXE_kestrel-watch"))
        .arg(&base.join("watched"))
        .env("KESTREL_WATCH_SOCK", &sock)
        .stdout(Stdio::null()).stderr(Stdio::null())
        .spawn().unwrap();

    let mut client = None;
    for _ in 0..50 {
        if let Ok(c) = UnixStream::connect(&sock) { client = Some(c); break }
        std::thread::sleep(Duration::from_millis(100));
    }
    let mut c = client.expect("watch socket never appeared");
    c.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let mut r = BufReader::new(c);

    // Write into a subdirectory: recursive watch must catch it.
    let target = watched.join("hello.txt");
    std::fs::write(&target, "one").unwrap();
    std::fs::write(&target, "two").unwrap();

    let mut found = String::new();
    for _ in 0..20 {
        let mut line = String::new();
        if r.read_line(&mut line).unwrap() == 0 { break }
        if line.contains("hello.txt") { found = line; break }
    }
    assert!(found.contains("hello.txt"), "no event for hello.txt, got: {found}");
    assert!(found.contains("\"event\":\""), "event field missing: {found}");

    child.kill().unwrap();
    let _ = child.wait();
    let _ = std::fs::remove_dir_all(&base);
}

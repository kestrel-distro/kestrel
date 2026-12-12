//! kestrel-sysstat
//!
//! One sampler for everything the shell polls out of procfs/sysfs:
//! /proc/stat (CPU %), /proc/meminfo, /proc/pressure/* (PSI avg60),
//! /sys/class/thermal/*, /sys/class/power_supply/* (first battery).
//! Replaces per-widget `cat` forks and FileView timers with one process
//! publishing newline-JSON on a unix socket, once per tick.
//!
//! Env:
//!   KESTREL_SYSSTAT_SOCK   listen socket (default $XDG_RUNTIME_DIR/kestrel-sysstat.sock)
//!   KESTREL_SYSSTAT_ROOT   prefix for /proc and /sys (tests; default "")
//!   KESTREL_SYSSTAT_INTERVAL_MS  tick interval (default 1000)

use std::io::Write;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Default, Clone, Debug, PartialEq)]
struct Sample {
    cpu_pct: f64,
    mem_total_kb: u64,
    mem_avail_kb: u64,
    swap_used_kb: u64,
    temp_max_mc: Option<i64>,
    battery_capacity: Option<i64>,
    battery_status: Option<String>,
    psi_cpu60: Option<f64>,
    psi_io60: Option<f64>,
    psi_mem60: Option<f64>,
}

impl Sample {
    fn json(&self) -> String {
        let t = |v: &Option<i64>| v.map(|x| x.to_string()).unwrap_or_else(|| "null".into());
        let f = |v: &Option<f64>| v.map(|x| format!("{x:.2}")).unwrap_or_else(|| "null".into());
        let bat = match (self.battery_capacity, &self.battery_status) {
            (Some(c), Some(s)) => format!("{{\"capacity\":{c},\"status\":{s:?}}}"),
            _ => "null".to_string(),
        };
        format!(
            "{{\"cpu\":{:.1},\"mem_total_kb\":{},\"mem_avail_kb\":{},\"swap_used_kb\":{},\"temp_max_mc\":{},\"battery\":{},\"psi_cpu60\":{},\"psi_io60\":{},\"psi_mem60\":{}}}",
            self.cpu_pct, self.mem_total_kb, self.mem_avail_kb, self.swap_used_kb,
            t(&self.temp_max_mc), bat, f(&self.psi_cpu60), f(&self.psi_io60), f(&self.psi_mem60)
        )
    }
}

/// Parse the aggregate `cpu ` line of /proc/stat -> (total, idle+iowait) jiffies.
fn parse_cpu_line(text: &str) -> Option<(u64, u64)> {
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix("cpu ") {
            let v: Vec<u64> = rest.split_whitespace().filter_map(|s| s.parse().ok()).collect();
            if v.len() >= 5 {
                return Some((v.iter().sum(), v[3] + v[4]));
            }
        }
    }
    None
}

fn meminfo_kb(text: &str, key: &str) -> u64 {
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix(key) {
            return rest.split_whitespace().next().and_then(|s| s.parse().ok()).unwrap_or(0);
        }
    }
    0
}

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

struct Sampler {
    root: PathBuf,
    prev_cpu: Option<(u64, u64)>,
}

impl Sampler {
    fn read(&self, rel: &str) -> Option<String> {
        std::fs::read_to_string(self.root.join(rel)).ok()
    }

    fn sample(&mut self) -> Sample {
        let mut s = Sample::default();
        if let Some(stat) = self.read("proc/stat") {
            if let Some((total, idle)) = parse_cpu_line(&stat) {
                if let Some((pt, pi)) = self.prev_cpu {
                    let dt = total.saturating_sub(pt) as f64;
                    let di = idle.saturating_sub(pi) as f64;
                    if dt > 0.0 { s.cpu_pct = (100.0 * (1.0 - di / dt)).clamp(0.0, 100.0); }
                }
                self.prev_cpu = Some((total, idle));
            }
        }
        if let Some(mi) = self.read("proc/meminfo") {
            s.mem_total_kb = meminfo_kb(&mi, "MemTotal:");
            s.mem_avail_kb = meminfo_kb(&mi, "MemAvailable:");
            s.swap_used_kb = meminfo_kb(&mi, "SwapTotal:").saturating_sub(meminfo_kb(&mi, "SwapFree:"));
        }
        s.psi_cpu60 = self.read("proc/pressure/cpu").and_then(|t| psi_avg60(&t));
        s.psi_io60 = self.read("proc/pressure/io").and_then(|t| psi_avg60(&t));
        s.psi_mem60 = self.read("proc/pressure/memory").and_then(|t| psi_avg60(&t));
        // Hottest thermal zone.
        if let Ok(rd) = std::fs::read_dir(self.root.join("sys/class/thermal")) {
            for e in rd.flatten() {
                if let Ok(t) = std::fs::read_to_string(e.path().join("temp")) {
                    if let Ok(v) = t.trim().parse::<i64>() {
                        s.temp_max_mc = Some(s.temp_max_mc.map_or(v, |m: i64| m.max(v)));
                    }
                }
            }
        }
        // First battery-like supply.
        if let Ok(rd) = std::fs::read_dir(self.root.join("sys/class/power_supply")) {
            let mut names: Vec<_> = rd.flatten().map(|e| e.path()).collect();
            names.sort();
            for p in names {
                let cap = std::fs::read_to_string(p.join("capacity")).ok()
                    .and_then(|v| v.trim().parse::<i64>().ok());
                if let Some(cap) = cap {
                    s.battery_capacity = Some(cap);
                    s.battery_status = std::fs::read_to_string(p.join("status")).ok()
                        .map(|v| v.trim().to_string());
                    break;
                }
            }
        }
        s
    }
}

fn main() {
    let root = PathBuf::from(std::env::var("KESTREL_SYSSTAT_ROOT").unwrap_or_else(|_| "/".into()));
    let interval_ms: u64 = std::env::var("KESTREL_SYSSTAT_INTERVAL_MS").ok()
        .and_then(|v| v.parse().ok()).unwrap_or(1000);
    let sock_path = std::env::var("KESTREL_SYSSTAT_SOCK").map(PathBuf::from).unwrap_or_else(|_| {
        let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
        PathBuf::from(rt).join("kestrel-sysstat.sock")
    });
    if let Some(parent) = sock_path.parent() { let _ = std::fs::create_dir_all(parent); }
    let _ = std::fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path).expect("bind sysstat socket");
    let clients: Arc<Mutex<Vec<UnixStream>>> = Arc::new(Mutex::new(Vec::new()));
    let latest: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));

    {
        let clients = Arc::clone(&clients);
        let latest = Arc::clone(&latest);
        std::thread::spawn(move || {
            for conn in listener.incoming() {
                let Ok(mut conn) = conn else { continue };
                if let Some(cur) = latest.lock().unwrap().clone() {
                    if writeln!(conn, "{cur}").is_err() { continue }
                }
                clients.lock().unwrap().push(conn);
            }
        });
    }

    let mut sampler = Sampler { root, prev_cpu: None };
    sampler.sample(); // prime CPU counters
    loop {
        let s = sampler.sample();
        let line = s.json();
        *latest.lock().unwrap() = Some(line.clone());
        clients.lock().unwrap().retain_mut(|c| writeln!(c, "{line}").is_ok());
        std::thread::sleep(Duration::from_millis(interval_ms.max(50)));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_cpu_and_meminfo() {
        let stat = "cpu  100 0 100 800 100 0 0 0 0 0\ncpu0 1 0 1 1 0 0 0 0 0 0\n";
        assert_eq!(parse_cpu_line(stat), Some((1100, 900)));
        let mi = "MemTotal:       16000000 kB\nMemAvailable:    8000000 kB\nSwapTotal:       2000000 kB\nSwapFree:         500000 kB\n";
        assert_eq!(meminfo_kb(mi, "MemTotal:"), 16000000);
        assert_eq!(meminfo_kb(mi, "SwapFree:"), 500000);
    }

    #[test]
    fn cpu_pct_from_deltas() {
        let dir = std::env::temp_dir().join(format!("ksys-test-{}", std::process::id()));
        std::fs::create_dir_all(dir.join("proc/pressure")).unwrap();
        std::fs::create_dir_all(dir.join("sys/class/thermal/zone0")).unwrap();
        std::fs::write(dir.join("sys/class/thermal/zone0/temp"), "55000\n").unwrap();
        std::fs::write(dir.join("proc/pressure/cpu"), "some avg60=1.50 avg300=1.00 total=5\n").unwrap();
        let mut sm = Sampler { root: dir.clone(), prev_cpu: None };
        std::fs::write(dir.join("proc/stat"), "cpu  100 0 100 800 100 0 0 0 0 0\n").unwrap();
        std::fs::write(dir.join("proc/meminfo"), "MemTotal: 1000 kB\nMemAvailable: 500 kB\nSwapTotal: 200 kB\nSwapFree: 200 kB\n").unwrap();
        let _ = sm.sample();
        std::fs::write(dir.join("proc/stat"), "cpu  200 0 200 1700 200 0 0 0 0 0\n").unwrap();
        let s = sm.sample();
        assert!((s.cpu_pct - 16.7).abs() < 0.2, "cpu_pct={}", s.cpu_pct);
        assert_eq!(s.temp_max_mc, Some(55000));
        assert_eq!(s.psi_cpu60, Some(1.5));
        assert!(s.json().contains("\"cpu\":16.7"));
        let _ = std::fs::remove_dir_all(&dir);
    }
}

//! kestrel-reclaim (Rust)
//!
//! Watches the CPU time of target processes (default: Hyprland, quickshell);
//! once all targets have been idle for --idle seconds, calls
//! process_madvise(2) with MADV_PAGEOUT over their private anonymous
//! mappings (bounded by --budget, cooled off by --cooloff). Pages go to
//! zram; first touch faults back. No feature is disabled.
//!
//! Range selection parses /proc/<pid>/smaps (the only place that separates
//! private-anonymous from file-backed), then drops ranges with no present
//! pages via /proc/<pid>/pagemap present bits. CLI and defaults match the
//! C original in install/helpers/libkestrel-hint/kestrel-reclaim.c.

use std::io::{Read, Seek, SeekFrom, Write};
use std::os::unix::io::AsRawFd;
use std::time::{Duration, Instant};

const SYS_PIDFD_OPEN: i64 = 434;
const SYS_PROCESS_MADVISE: i64 = 440;
const MADV_PAGEOUT: i32 = 21;
const MAX_IOV: usize = 1024;
const MAX_TARGETS: usize = 8;

#[repr(C)]
struct Iovec { base: *mut u8, len: usize }

extern "C" {
    fn syscall(num: i64, ...) -> i64;
}

fn pidfd_open(pid: u32) -> Option<i32> {
    let fd = unsafe { syscall(SYS_PIDFD_OPEN, pid as i64, 0u32) };
    if fd < 0 { None } else { Some(fd as i32) }
}

fn process_madvise(fd: i32, iov: &[Iovec], advice: i32) -> i64 {
    unsafe {
        syscall(SYS_PROCESS_MADVISE, fd as i64,
                iov.as_ptr() as *const u8, iov.len() as i64, advice as i64, 0u32)
    }
}

fn cpu_ticks_of(pid: u32) -> u64 {
    let Ok(text) = std::fs::read_to_string(format!("/proc/{pid}/stat")) else { return 0 };
    parse_cpu_ticks(&text)
}

/// utime+stime (fields 14+15) from /proc/<pid>/stat text; comm may contain
/// spaces/parens, so fields are counted from the last ')'.
fn parse_cpu_ticks(text: &str) -> u64 {
    let Some(rp) = text.rfind(')') else { return 0 };
    let fields: Vec<&str> = text[rp + 1..].split_whitespace().collect();
    // fields[0] is field 3 (state); utime is field 14 -> index 11, stime 12.
    let g = |i: usize| fields.get(i).and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
    g(11) + g(12)
}

fn pid_of(name: &str) -> u32 {
    let mut best = 0u32;
    if let Ok(rd) = std::fs::read_dir("/proc") {
        for e in rd.flatten() {
            let Ok(pid) = e.file_name().to_string_lossy().parse::<u32>() else { continue };
            if let Ok(c) = std::fs::read_to_string(format!("/proc/{pid}/comm")) {
                if c.trim() == name && pid > best { best = pid; }
            }
        }
    }
    best
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct Range { start: u64, end: u64 }

/// Collect reclaimable ranges from smaps text: private+readable, Anonymous>0,
/// skipping kernel-owned ranges, within byte budget / max count.
fn collect_ranges_from_smaps(text: &str, max: usize, budget: u64) -> Vec<Range> {
    let mut out = Vec::new();
    let mut bytes: u64 = 0;
    let (mut ps, mut pe, mut anon_kb, mut priv_read, mut skip, mut have) =
        (0u64, 0u64, 0u64, false, false, false);
    let flush = |out: &mut Vec<Range>, bytes: &mut u64, ps: u64, pe: u64, anon: u64, pr: bool, sk: bool, have: bool| {
        if have && pr && anon > 0 && !sk && out.len() < max && *bytes < budget {
            *bytes += pe - ps;
            out.push(Range { start: ps, end: pe });
        }
    };
    for line in text.lines() {
        let mut it = line.splitn(2, ' ');
        if let Some(head) = it.next() {
            if head.contains('-') && !head.contains(':') {
                if let Some((s, e)) = head.split_once('-') {
                    if let (Ok(s), Ok(e)) = (u64::from_str_radix(s, 16), u64::from_str_radix(e, 16)) {
                        flush(&mut out, &mut bytes, ps, pe, anon_kb, priv_read, skip, have);
                        let rest = it.next().unwrap_or("");
                        let perms = rest.split_whitespace().next().unwrap_or("");
                        priv_read = perms.as_bytes().get(3) == Some(&b'p') && perms.as_bytes().first() == Some(&b'r');
                        skip = rest.contains("[vvar") || rest.contains("[vdso")
                            || rest.contains("[stack]") || rest.contains("[vsyscall");
                        ps = s; pe = e; anon_kb = 0; have = true;
                        continue;
                    }
                }
            }
        }
        if let Some(rest) = line.strip_prefix("Anonymous:") {
            anon_kb = rest.split_whitespace().next().and_then(|s| s.parse().ok()).unwrap_or(0);
        }
    }
    flush(&mut out, &mut bytes, ps, pe, anon_kb, priv_read, skip, have);
    out
}

/// Keep only ranges with at least one present page (pagemap bit 63).
/// If pagemap is unreadable, keep everything (kernel treats it as a no-op).
fn filter_present(pid: u32, ranges: Vec<Range>) -> Vec<Range> {
    let Ok(mut f) = std::fs::File::open(format!("/proc/{pid}/pagemap")) else { return ranges };
    let page = 4096u64;
    ranges.into_iter().filter(|r| {
        let npages = (r.end - r.start) / page;
        if npages == 0 { return false; }
        if f.seek(SeekFrom::Start(r.start / page * 8)).is_err() { return true; }
        let mut buf = vec![0u8; (npages as usize * 8).min(8192)];
        match f.read(&mut buf) {
            Ok(_) => buf.chunks_exact(8).any(|c| c[7] & 0x80 != 0),
            Err(_) => true,
        }
    }).collect()
}

#[derive(Clone)]
struct Target { name: String, pid: u32, cpu_ticks: u64 }

struct Opts {
    idle_secs: u64,
    interval_secs: u64,
    cooloff_secs: u64,
    budget_mb: u64,
    once: bool,
    dry_run: bool,
    targets: Vec<String>,
}

fn parse_args(args: &[String]) -> Result<Opts, String> {
    let mut o = Opts { idle_secs: 60, interval_secs: 10, cooloff_secs: 300,
                       budget_mb: 512, once: false, dry_run: false, targets: Vec::new() };
    let mut i = 1;
    while i < args.len() {
        let a = &args[i];
        let (key, inline_val) = match a.split_once('=') {
            Some((k, v)) if k.starts_with("--") => (k.to_string(), Some(v.to_string())),
            _ => (a.clone(), None),
        };
        let mut take_val = |i: &mut usize| -> Result<String, String> {
            if let Some(v) = &inline_val { return Ok(v.clone()); }
            *i += 1;
            args.get(*i).cloned().ok_or_else(|| format!("missing value for {key}"))
        };
        match key.as_str() {
            "--idle" | "-i" => o.idle_secs = take_val(&mut i)?.parse().map_err(|_| "bad --idle".to_string())?,
            "--interval" | "-n" => o.interval_secs = take_val(&mut i)?.parse().map_err(|_| "bad --interval".to_string())?,
            "--cooloff" | "-c" => o.cooloff_secs = take_val(&mut i)?.parse().map_err(|_| "bad --cooloff".to_string())?,
            "--budget" | "-b" => o.budget_mb = take_val(&mut i)?.parse().map_err(|_| "bad --budget".to_string())?,
            "--once" | "-o" => o.once = true,
            "--dry-run" | "-d" => o.dry_run = true,
            "--target" | "-t" => {
                let v = take_val(&mut i)?;
                if o.targets.len() < MAX_TARGETS { o.targets.push(v); }
            }
            "--help" | "-h" => return Err("usage: kestrel-reclaim [--idle=60] [--interval=10] [--cooloff=300]\n                      [--budget=512] [--once] [--dry-run] [--target=NAME]".into()),
            other => return Err(format!("unknown option: {other}")),
        }
        i += 1;
    }
    if o.targets.is_empty() { o.targets = vec!["Hyprland".into(), "quickshell".into()]; }
    Ok(o)
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let opts = match parse_args(&args) {
        Ok(o) => o,
        Err(e) => { eprintln!("{e}"); std::process::exit(if e.starts_with("usage") { 0 } else { 2 }); }
    };
    let mut targets: Vec<Target> = opts.targets.iter().map(|n| Target { name: n.clone(), pid: 0, cpu_ticks: 0 }).collect();
    let mut idle_since: Option<Instant> = None;
    let mut last_pass: Option<Instant> = None;

    loop {
        let mut active = false;
        for t in &mut targets {
            let pid = pid_of(&t.name);
            if pid == 0 { t.pid = 0; t.cpu_ticks = 0; continue; }
            if pid != t.pid { t.pid = pid; t.cpu_ticks = cpu_ticks_of(pid); continue; }
            let ticks = cpu_ticks_of(pid);
            if ticks != t.cpu_ticks { active = true; t.cpu_ticks = ticks; }
        }
        let now = Instant::now();
        if active { idle_since = None; }
        else if idle_since.is_none() { idle_since = Some(now); }
        let idle = idle_since.map(|s| now.duration_since(s) >= Duration::from_secs(opts.idle_secs)).unwrap_or(false);
        let cool = last_pass.map(|l| now.duration_since(l) >= Duration::from_secs(opts.cooloff_secs)).unwrap_or(true);

        if (opts.once || (idle && cool)) && !opts.dry_run {
            let budget = opts.budget_mb * 1024 * 1024;
            let mut remaining = budget;
            for t in &targets {
                if t.pid == 0 || remaining == 0 { continue; }
                let Ok(text) = std::fs::read_to_string(format!("/proc/{}/smaps", t.pid)) else { continue };
                let ranges = filter_present(t.pid, collect_ranges_from_smaps(&text, MAX_IOV, remaining));
                if ranges.is_empty() { continue; }
                let mut iov: Vec<Iovec> = ranges.iter().map(|r| {
                    remaining = remaining.saturating_sub(r.end - r.start);
                    Iovec { base: r.start as *mut u8, len: (r.end - r.start) as usize }
                }).collect();
                let Some(fd) = pidfd_open(t.pid) else { continue };
                let n = process_madvise(fd, &iov, MADV_PAGEOUT);
                if n < 0 {
                    let e = std::io::Error::last_os_error();
                    if e.raw_os_error() != Some(11) && e.raw_os_error() != Some(22) {
                        eprintln!("kestrel-reclaim: {}: {e}", t.name);
                    }
                }
                let _ = iov.len();
                unsafe extern "C" { fn close(fd: i32) -> i32; }
                unsafe { close(fd) };
                let _ = fd.as_raw_fd();
            }
            last_pass = Some(now);
            idle_since = None;
            if opts.once { break; }
        }
        if opts.once { break; }
        std::thread::sleep(Duration::from_secs(opts.interval_secs.max(1)));
        let _ = std::io::stdout().flush();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_cpu_ticks_past_comm() {
        // comm with spaces/parens; fields after: state ppid ... utime(field14)=300 stime=50
        let s = "1234 (my shell (x)) S 1 2 3 4 5 6 7 8 9 10 300 50 0 0";
        assert_eq!(parse_cpu_ticks(s), 350);
    }

    #[test]
    fn collects_only_private_anon() {
        let smaps = "\
00400000-0040c000 r-xp 00000000 08:01 1\nSize: 48 kB\nAnonymous: 0 kB\n\
00c00000-00d70000 rw-p 00000000 00:00 0\nSize: 1224 kB\nAnonymous: 1224 kB\n\
00d70000-00d80000 rw-s 00000000 00:00 0\nSize: 64 kB\nAnonymous: 64 kB\n\
7f000000-7f001000 rw-p 00000000 00:00 0\nSize: 4 kB\nAnonymous: 0 kB\n\
7ffd0000-7ffd2000 rw-p 00000000 00:00 0 [stack]\nSize: 8 kB\nAnonymous: 8 kB\n";
        let r = collect_ranges_from_smaps(smaps, 1024, u64::MAX);
        assert_eq!(r, vec![Range { start: 0xc00000, end: 0xd70000 }]);
    }

    #[test]
    fn parses_args_like_c() {
        let a: Vec<String> = ["kestrel-reclaim", "--idle=5", "--once", "--target=foot", "--target", "Hyprland"].iter().map(|s| s.to_string()).collect();
        let o = parse_args(&a).unwrap();
        assert_eq!(o.idle_secs, 5);
        assert!(o.once);
        assert_eq!(o.targets, vec!["foot", "Hyprland"]);
        let d = parse_args(&["kestrel-reclaim".into()]).unwrap();
        assert_eq!(d.targets, vec!["Hyprland", "quickshell"]);
    }
}

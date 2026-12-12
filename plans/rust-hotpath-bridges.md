# Rust hot-path bridges: QS fork + Kestrel shell → kernel

Status: plan + implementation in progress (goal: each bridge measured before/after).

## Measured hot paths (2026-12-11/12, host + VM)

Idle QS CPU is ~0 (0.04 CPU-s/15s, ~20 ctxt-sw/s). Costs are forks, polls, wakeups, RSS:

1. `RailWorkspaces.qml:81,90` forks `hyprctl activeworkspace -j` + `hyprctl workspaces -j`
   every second (2 forks/s ≈ 7,200/hr) + `focusProc` per click + `hyprctl devices -j`
   (`RailKeyboard.qml:38`). Comment admits the QS workspace bridge needs a socket-fed
   daemon that does not exist in-session.
2. `kestrel-broker` (268-line bash): `hyprctl activewindow` 4×/s fallback poll, or
   `socat` socket2 stream; `journalctl -f` + `dbus-monitor` children in-session.
3. Fork-per-sample procfs: `RailCpu.qml:44` = `["cat","/proc/stat"]` per sample;
   FileView timers on `/proc/stat` + `/proc/meminfo` (`ResourceUsage.qml:355`, qsbar Theme).
4. Service `Process{}` sprawl: 18+ services each own a helper (measured respawning
   `voxtype`, 2× `wl-paste --watch`, recursive `inotifywait -r`).
5. `KestrelMemory::adviseSelfAnon` text-parses `/proc/self/smaps` (~1,615 VMAs)
   with sscanf on every idle reclaim cycle.
6. Timer zoo in widget/singleton layer (200 ms wellbeing/web, 33 ms WeatherFX) —
   keeps singletons resident; ties to the 334 MB all-surfaces-off PSS floor.

Not hot: idle rendering (basic loop), fonts (~6 MB), JIT (0), QML disk cache (negative).

## Bridges, ranked

### 1. Workspace bridge daemon (Rust, std-only) — DONE (`tools/kestrel-workspace-bridge`, VM: 0 forks/10s, focus 7ms, PSS 628 kB; QS integration 0 hyprctl forks/10s)
- Subscribes Hyprland `.socket2.sock` once; maintains {focused workspace, occupied set,
  addr→workspace map} from `workspace>>`, `createwindow>>`, `closewindow>>`,
  `destroywindow>>`, `focusedmon>>`; initial sync via `.socket.sock`
  (`workspaces -j`, `activeworkspace -j`).
- Serves `$XDG_RUNTIME_DIR/kestrel/workspace.sock`: newline JSON state lines on change;
  accepts `{"focus":N}` → socket1 `dispatch workspace N`.
- QML: `RailWorkspaces` uses QS `Socket` to the bridge; hyprctl poll only as fallback
  when the bridge socket is absent.
- Kernel/compositor interfaces: AF_UNIX stream sockets (socket1/socket2), epoll via std threads.
- Acceptance: 0 forks/s steady-state in VM measurement; state updates <50 ms after
  `hyprctl dispatch workspace` in guest; unit + fake-socket integration tests pass.

### 2. Broker daemon (Rust) — DONE (`tools/kestrel-broker`, VM-verified: correct dry-run moves, PSS 427 kB, no fork/exec in steady state; packaging/kestrel-broker now builds the Rust binary)
- Replaces bash broker: socket2 events (no socat, no poll), cgroup v2 writes
  (`memory.high`, `memory.reclaim`, `cpu.weight`, `cgroup.procs`), `pidfd_open` exit
  tracking, `sched_setattr` hints. Acceptance: 0 forks/s steady-state; class placement
  latency ≤ bash version; `kestrel-broker --once` parity.

### 3. Procfs/PSI/sysfs sampler (Rust) — DONE (`tools/kestrel-sysstat`, VM: real samples, 0 forks/10s, PSS 431 kB; RailCpu wired with cat fallback)
- One sampler: `/proc/stat`, `/proc/meminfo`, `/sys/class/thermal/*`,
  `/sys/class/power_supply/*`; PSI via poll on `/proc/pressure/{cpu,io,memory}`.
  Replaces `cat` forks, FileView timers, UPower polls where sysfs is authoritative.
- Acceptance: replaces ≥3 pollers; wakeups only on PSI threshold or 1 Hz tick.

### 4. Watcher consolidation (Rust, inotify) — DEFERRED: in-guest Kestrel session has no inotifywait (that was host Omarchy shell); QS FileView is already inotify-backed in-process, so a daemon would duplicate it. Revisit if a second consumer appears.
- One inotify fd for config/theme/icon dirs replacing `inotifywait -r` + per-service
  FileView polling.

### 5. Reclaim bridge (Rust) — DONE as daemon port (`tools/kestrel-reclaim`); VM: bug-compatible EPERM with C original under scope1/runuser (dumpable), deployment needs CAP_SYS_NICE ambient or in-process QS reclaim (already shipped in Memory.hpp)
- Replace smaps text-parse with `/proc/self/maps` + `/proc/self/pagemap` binary reads
  (pread; io_uring optional) to select anon ranges for `MADV_PAGEOUT`; keep jemalloc purge.
- Acceptance: reclaim cycle CPU measured lower in VM; same bytes paged out.

### Explicitly not in scope
Qt scene graph / Wayland surface management (upstream C++), Hyprland itself,
QML service logic/models. Rust layer = thin event bridges feeding QML, same shape
as the existing `qs:` interceptor and `src/kestrel/*.hpp` hint headers.

## Measurement protocol (per bridge, before/after)

- Forks/s: sample `/proc/<pid>/task/*/children` distinct pids over 10 s.
- Idle ctxt-switches/s: `/proc/<pid>/status` deltas over 20 s.
- PSS: settled 45 s `smaps_rollup` in the ramtest VM harness.
- Event latency (bridges 1–2): timestamped dispatch→state-line in guest.

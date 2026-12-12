# Service-deferral refactor: where the shell's PSS actually is

Goal: idle RSS toward empty-shell floor (VM minimal control 81.6 MB PSS;
imports-only 120.2 MB). All numbers: VM, 45 s settled, launcher env + Mesa
pin, `smaps_rollup` Pss. Single-run deltas <±10 MB are noise (baseline
repeats: 402.9–411.7 MB).

## Bisect (guest shell.qml surgery, restored after)

| Variant | PSS |
|---|---|
| Baseline | 411.7 MB |
| Root blocks off individually (voids / Perf FileView+Connections / root Component.onCompleted / Notifs+StageIsland Bindings) | −10 / −2 / −2 / 0 MB |
| All root blocks off | 399.0 MB |
| All Scope LazyLoaders off (22 loaders) | 400.8 MB |
| Machinery (toggleSurface/IpcHandlers/CustomShortcuts, lines 631–1226) off | 407.5 MB |
| Frame off | 361.5 MB |
| Wallpaper hidden | 399.1 MB |
| Desktop `active:false` | 397.0 MB |
| All surfaces off (Frame+Wall+Desktop toggles) | 334.3 MB |
| Per-screen Variants Scope off (210–596) | 182.1 MB |
| Scope empty (no Wall/Desk/Frame/loaders, Scope present) | 190.2 MB |
| Only Wallpaper | 237.0 MB |
| Only Frame | 277.2 MB |
| Wall+Desktop only | 350.8 MB |
| No Variants + no machinery + no stage | 132.5 MB |
| Imports only (`ShellRoot{Item{}}`) | 120.2 MB |
| Minimal control | 81.6 MB |

## Attribution (approx., interactions ±30 MB)

- Root head + machinery + imports: ~132 MB floor with Scope absent.
- Wallpaper surface/component: ~+47 MB (237−190).
- Desktop: ~+114 MB (351−237) — **not** its widget loaders (per-widget
  gated); it is the always-instantiated stage chrome in the 2303-line
  Desktop.qml (selection/drag/framing/inspector machinery, plugin
  Repeaters' hosts).
- Frame bar: ~+87 MB (277−190) — bar widgets binding Media/Audio/Network/
  Bluetooth/Battery/Clipboard services at idle. Inherent to an always-on
  status bar; only exotics (visualizer, radio, screencast) are deferrable.
- Loaders/OSD/notifs/capture fleets: ~11 MB total. Properly gated already.
- Root eager blocks (voids, Perf, Devices.restore, Bindings): ~12 MB
  combined, and removing the `void` instantiations measured **0** in
  alternating pairs (407 vs 412 MB) — bindings force the same singletons
  at load anyway. Do not re-attempt.

## Remaining targets, ranked

1. **Desktop stage chrome (~114 MB)**: wrap editing machinery in a Loader
   gated on edit mode; the static object graph is built at load today.
   Needs interactive/visual verification (guest is headless; use the
   screencopy path or hardware).
2. **Frame exotic widgets (~20–40 MB est.)**: visualizer/Cava, radio,
   screencast/Recorder-adjacent widgets instantiate services at bar load.
3. **Wallpaper (~47 MB)**: still-image decode is ~4 MB at 1280×800; the
   rest is surface/FBO + Session forcing. Check video machinery gating.

## Verdict on 170 MB combined idle

170 MB hardware = empty Quickshell (69 MB) + Hyprland (101 MB). Even the
imports-only shell is ~94 MB hardware-equivalent (~195 MB combined), and
that shell has no services at all. 170 MB requires QS at empty-shell size;
not reachable while Frame/Desktop/Wallpaper instantiate. Realistic
deferral outcome: ~250–300 MB combined hardware with surfaces alive.

## Desktop internals bisect (iso36–38, same harness, baseline ~411 MB)

| Desktop variant | PSS | Delta |
|---|---|---|
| widgetsEnabled:false | 404.4 | −4 MB |
| − stage-head (viz grips/outlines, glass Image, StageSelection, MouseAreas, guides) | 411.7 | 0 |
| − plugin/viz Repeaters (1395–1769) | 388.9 | −22 MB |
| − tail misc (shortcut drop, FadeLoader, DeckFrost, photo Item, StageDepthPick) | 411.6 | 0 |
| − WallpaperMod.Backdrop (766) | 397.3 | −14 MB |
| − StageBackdrop (807) | 411.4 | 0 |
| − all wallpaper render (766+788+807) | 386.7 | −25 MB |

Verdict: Desktop's ~114 MB is mostly *visible content* — enabled
widgets/repeaters (−26 MB combined when removed) and its own wallpaper
rendering (−25 MB, duplicating the Wallpaper surface's decode) — plus
~60 MB unaccounted PanelWindow/root-binding surface cost. There is no
large block of idle-only edit chrome to gate: the stage-head and tail
machinery measure 0. The one real structural win available is removing
Desktop's duplicate wallpaper render and letting it composite over the
Wallpaper surface — needs visual verification before landing.

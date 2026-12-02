# omarchy-taskbar

A fast, slim Windows 10-inspired unified taskbar, live GPU window previewer, and `Super + Tab` Task View for [Omarchy](https://omarchy.org/), **Hyprland**, **Niri**, **Sway/i3**, and generic **Wayland** compositors — powered by [Quickshell](https://quickshell.outfoxxed.me/).

[![CI](https://github.com/gabenavarro/omarchy-taskbar/actions/workflows/ci.yml/badge.svg)](https://github.com/gabenavarro/omarchy-taskbar/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Compositors](https://img.shields.io/badge/Wayland-Hyprland%20%7C%20Niri%20%7C%20Sway%20%7C%20wlroots-informational)](#compositor-support-matrix)
[![Quickshell](https://img.shields.io/badge/Quickshell-%3E%3D%200.2-purple)](https://quickshell.outfoxxed.me/)

![Unified 30px omarchy-taskbar showing workspaces, Task View toggle, centered apps with wallpaper-matched accent, and right-aligned status tray](docs/assets/hero-taskbar.webp)

*Unified 30px top taskbar in Omarchy: workspace switcher and Task View launcher on the left, wallpaper-accented pinned and active apps in the center, and system tray/clock on the right.*

---

## Why `omarchy-taskbar`?

Most Wayland setups force a compromise: either a minimalist status bar that drops task-switching ergonomics, or a separate bottom floating dock + heavy Electron/C++ compositor plugin that eats vertical screen real estate and breaks on every compositor ABI bump.

`omarchy-taskbar` solves all three without compromising tiling workflows:

- **One slim bar, zero wasted pixels**: Embeds pinned launchers, per-workspace running/minimized windows, live hover thumbnails, and a Task View toggle directly into a configurable top/bottom/side bar.
- **Native Wayland & QML/JS — no C++ ABI fragility**: Built on Quickshell layer surfaces, direct compositor sockets, and Wayland protocols (`wlr-screencopy` / `ext-image-copy-capture` + `wlr-foreign-toplevel`), keeping upgrades safe across Hyprland, Niri, Sway, and wlroots compositors.
- **Efficiency-first GPU & RAM budget**: Enforces a hard **1-live-DMA-BUF stream cap**, uses a tiny `$XDG_RUNTIME_DIR` tmpfs snapshot cache for off-workspace/minimized previews, and communicates over direct Unix sockets instead of forking subprocesses in hot paths.

---

## Visual Showcase

### Live GPU Hover Previews & Aero Peek

![Multi-window GPU hover preview dropdown with inline close controls, wallpaper-extracted accent highlight, and click-through Aero Peek spotlight](docs/assets/hover-preview-peek.webp)

*Clicking or hovering grouped app slots reveals zero-copy DMA-BUF thumbnails with inline close buttons, while hovering a thumbnail activates Aero Peek to dim obstructing windows and spotlight the target.*

### Task View & Dynamic Masonry Window Grid

![Fullscreen Super+Tab Task View overlay rendered below the taskbar strip, showing the + New workspace bar with miniature workspace previews and the dynamic aspect-ratio masonry window grid](docs/assets/task-view.webp)

*Pressed via the bar button or `Super + Tab`, Task View slides open directly beneath the bar with a miniature desktop workspace strip (`+ New`, drag reordering, inline `F2` rename) and an aspect-ratio-justified masonry window grid.*

---

## 30-Second Quick Start

### Omarchy Plugin

```bash
omarchy plugin add https://github.com/gabenavarro/omarchy-taskbar.git --enable
```

Optional slim top-bar setup (matching the hero layout above):

1. Disable the separate floating dock:
   ```bash
   omarchy plugin disable omarchy.dock
   ```
2. In `~/.config/omarchy/shell.json`, place `{ "id": "gabenavarro.taskbar", "role": "taskview" }` in `bar.layout.left` beside `omarchy.workspaces`, `{ "id": "gabenavarro.taskbar", "role": "apps" }` in `bar.layout.center`, and `omarchy.clock` at the end of `bar.layout.right`.
3. Create `~/.config/omarchy/themed/shell.toml.tpl` with `size-horizontal = 30` under `[bar]` and re-apply your current theme:
   ```bash
   omarchy theme set "$(omarchy theme current)"
   ```
4. Bind `Super + Tab` in `~/.config/hypr/bindings.lua` and disable layer fade/slide animation in `~/.config/hypr/hyprland.lua` for instant overlay response:
   ```lua
   -- ~/.config/hypr/bindings.lua
   o.rebind("SUPER + TAB", "Task View", { panel = "gabenavarro.taskbar" })

   -- ~/.config/hypr/hyprland.lua
   hl.layer_rule({ match = { namespace = "^omarchy-taskbar-taskview$" }, no_anim = true, animation = "none" })
   ```

### Standalone Wayland (Niri, Sway, Hyprland, wlroots)

Requires **Quickshell** (`>= 0.2`) and `omarchy-taskbar` installed (see [Installation & Packaging](#installation--packaging)):

```bash
omarchy-taskbar doctor          # verify detected compositor backend & Quickshell
omarchy-taskbar run             # start standalone 30px taskbar + Task View
omarchy-taskbar toggle          # toggle Task View overlay via IPC
```

Keybind snippets:

```kdl
// ~/.config/niri/config.kdl
spawn-at-startup "omarchy-taskbar" "run"
binds {
    Mod+Tab { spawn "omarchy-taskbar" "toggle"; }
}
```

```swayconfig
# ~/.config/sway/config
exec omarchy-taskbar run
bindsym $mod+Tab exec omarchy-taskbar toggle
```

---

## Features & Keyboard Shortcuts

- **Virtual Desktop Isolation**: Displays pinned launchers alongside windows belonging only to the active workspace (including `special:minimized` tagged slots on Hyprland), with a toggle to show all workspaces when desired.
- **Windows 10 Click & Drag Semantics**:
  - **Left-click** idle pinned icon: launches a new instance on the current workspace.
  - **Left-click** single unfocused/minimized window: raises and focuses it (unminimizing if hidden).
  - **Left-click** focused single window: minimizes on floating/scratchpad workspaces while keeping tiled layouts intact.
  - **Left-click** multi-window group: toggles the live thumbnail dropdown so you pick the exact window.
  - **Middle-click**: launches a new instance; **Right-click**: context menu (*New window*, *Pin/Unpin*, *Move pin left/right*, *Minimize/Restore*, *Move to workspace*, *Other workspaces*, *Preview accent* mode, *Close / Close all*).
  - **Drag-and-drop** window cards inside Task View onto any workspace card or **`+ New`** to move windows cleanly across virtual desktops.
- **Wallpaper-Matched Accent & Aero Peek**: Dynamically extracts vibrant accent colors from your active wallpaper (`accentMode: "wallpaper"`, default), alongside `theme`, `neutral`, and `custom` modes. Hovering preview cards raises/spotlights hidden windows with a click-through border while dimming distractions.

### Task View Keyboard Navigation

| Shortcut | Action |
|---|---|
| `Arrows` / `h` `j` `k` `l` | Move window selection across masonry rows |
| `Tab` / `Shift + Tab` | Cycle workspace cards in the top strip |
| `Ctrl + Shift + Left / Right` | Atomically reorder the selected workspace left or right |
| `F2` | Rename the selected workspace inline (`workspaceNames`) |
| `1`–`9` / `0` | Inspect or jump to workspace slot 1–10 |
| `N` / `+` | Jump to next free workspace (`+ New`) |
| `Enter` | Focus selected window (or switch to empty workspace) |
| `Delete` / `Backspace` | Close selected window |
| `Esc` / `Super + Tab` | Close Task View |

---

## Architecture & Engineering Highlights

```text
+-----------------------------------------------------------------------------+
| QML Presentation Layer                                                      |
|   Omarchy Shell: src/ui/{BarWidget,HoverPreview,PeekOverlay,                |
|                          ContextMenu,WallpaperAccent,TaskViewOverlay}.qml   |
|   Standalone   : src/StandaloneShell.qml  <-- bin/omarchy-taskbar CLI       |
+--------------------------------------+--------------------------------------+
                                       | binds models & dispatches intents
+--------------------------------------v--------------------------------------+
| Pure JS Models & Unit-Testable State Logic (src/models/)                    |
|   TaskbarModel.js      -- window grouping, pin/accent/name config, sanitize |
|   TaskViewModel.js     -- masonry layout math, workspace slots, drag targets|
|   CompositorAdapter.js -- capability routing & normalized window/ws schemas |
+--------------------------------------+--------------------------------------+
                                       | single active adapter via QML Loader
+--------------------------------------v--------------------------------------+
| Pluggable Compositor Backends (src/backends/)                               |
|   CompositorBackend.qml  +  AppResolver.qml                                 |
|   +-- HyprlandBackend.qml  (Qt/Hyprland IPC + scripts/reorder-workspaces.sh)|
|   +-- NiriBackend.qml      (niri msg --json event stream & workspace actions|
|   +-- SwayBackend.qml      (swaymsg / i3 IPC socket + scratchpad isolation) |
|   +-- WaylandBackend.qml   (wlr-foreign-toplevel / ext-toplevel fallback)   |
+-----------------------------------------------------------------------------+
```

### Key Engineering Achievements

1. **Zero-copy Linux kernel DMA-BUF previews**: Thumbnail cards bind Wayland screencopy buffers directly on the GPU via `ScreencopyView`, eliminating continuous CPU pixel readback when hovering or browsing windows.
2. **Strict 1-live-DMA-BUF stream cap**: While Task View or hover popups are open, at most **one** window streams continuously (`live` mode for the focused/hovered card); sibling cards use one-shot captures (`0` continuous streams when closed), preventing GPU encoder/compositor thrashing even with many open windows.
3. **Featherweight tmpfs snapshot cache**: One-shot `.jpg` captures of mapped windows are cached under `$XDG_RUNTIME_DIR/omarchy-taskbar-cache` with automatic stale-address eviction so minimized (`special:minimized`) and off-workspace windows still display crisp previews without keeping GPU streams alive.
4. **Atomic workspace reordering**: Dragging workspace cards or pressing `Ctrl + Shift + Left/Right` invokes a batch atomic reorder (`scripts/reorder-workspaces.sh` with temp `change_id` offset on Hyprland, `move-workspace-to-index` on Niri) and remaps custom `workspaceNames` atomically so floating/tiled rules and names stay synchronized.
5. **Single-`Loader` compositor abstraction**: `CompositorBackend.qml` instantiates only the selected compositor adapter (`hyprland`, `niri`, `sway`, or `wayland`) at startup, introducing zero idle timers or polling overhead from unused backends.

### Compositor Support Matrix

| Feature | Hyprland (Omarchy) | Niri | Sway / i3 | Generic Wayland |
|---|---|---|---|---|
| Window list + focus + close + live GPU previews | Yes | Yes | Yes | Yes (`wlr-foreign-toplevel`) |
| Workspace strip + focus + move window | Yes (10-slot blocks) | Yes (`niri msg` stream) | Yes (`i3` IPC tree) | Single-workspace fallback |
| Minimize / Restore | Yes (`special:minimized`) | Disabled | Yes (Scratchpad) | Yes (`toplevel.minimized`) |
| Workspace reordering | Yes (Atomic `change_id`) | Yes (`move-workspace-to-index`) | Disabled | Disabled |
| Inline workspace renaming (`workspaceNames`) | Yes | Yes | Yes | Disabled |
| Aero Peek spotlight (`enableAeroPeek`) | Yes | Disabled | Disabled | Disabled |

---

## Benchmarks

All figures below were measured directly on a live desktop session with [`scripts/benchmark.sh`](scripts/benchmark.sh) (`./scripts/benchmark.sh --iterations 5`). No numbers are estimated or extrapolated.

### Test Environment

| Component | Observed Value |
|---|---|
| Kernel | `7.2.15-4-omarchy` |
| CPU | `Intel(R) Core(TM) i3-9100F CPU @ 3.60GHz (4 threads)` |
| Memory | `15 GiB` RAM |
| Display | `DP-1 5120x1440@119.98Hz (scale 1)` |
| Compositor | `Hyprland 0.56.2` |
| Shell Runtime | `Quickshell 0.3.2` (`omarchy-shell`) |

### Measured Results (`--iterations 5`)

| Metric | Measured Result | Notes |
|---|---|---|
| Task View first open latency | **`33.6 ms`** | `omarchy-shell shell toggle` IPC → `omarchy-taskbar-taskview` layer mapped |
| Task View warm open latency | **`49.3 ms` median** | `45.0 ms` min · `60.3 ms` p95 across warm toggle iterations |
| Task View close latency | **`80.8 ms` median** | `omarchy-shell shell toggle` IPC → layer unmapped |
| `omarchy-shell` idle footprint (3s) | **`0.33%` CPU · `576.0 MiB` avg RSS** | Full Omarchy Quickshell runtime (bar, theme/wallpaper services, plugins) |
| `omarchy-shell` active Task View (2s) | **`39.94%` CPU · `670.3 MiB` avg RSS** | **`+94.3 MiB` RSS delta** (`696.1 MiB` peak) across 5120x1440 blurred overlay + captures |
| Live DMA-BUF streams | **`1` active / `0` idle** | Audited across `10` mapped windows (`3` on active workspace) |
| Direct Hyprland socket IPC (25 rounds) | **`0.066 ms` median** (`0.11 ms` mean) | Unix stream query vs **`10.16 ms` median** (`10.88 ms` mean) `hyprctl` fork — **`153.7x` faster** |
| Tmpfs snapshot cache | **`299.9 KiB`** across **`12` files** | Stored in `$XDG_RUNTIME_DIR/omarchy-taskbar-cache` (~`25.0 KiB`/snapshot) |

*Note: `omarchy-shell` RSS reflects the shared Quickshell host process (not an isolated widget binary); toggling Task View allocates transient `5120x1440` layer textures and one-shot captures that settle cleanly on close.*

### Reproduce on Your Machine

```bash
./scripts/benchmark.sh                     # human-readable report (default 5 iterations)
./scripts/benchmark.sh --iterations 10 --json
```

---

## Installation & Packaging

### Arch Linux / AUR (`packaging/aur/PKGBUILD`)

```bash
cd packaging/aur
makepkg -si
```

### NixOS & Home Manager (`flake.nix`)

```nix
# Run directly without installing:
#   nix run github:gabenavarro/omarchy-taskbar

# Or configure via the Home Manager module:
{
  imports = [ inputs.omarchy-taskbar.homeManagerModules.default ];
  programs.omarchy-taskbar = {
    enable = true;
    installOmarchyPlugin = true; # copies plugin without symlinks for Omarchy
    backend = "auto";
  };
}
```

### Fedora / Copr RPM (`packaging/rpm/omarchy-taskbar.spec`)

```bash
rpmbuild -bb packaging/rpm/omarchy-taskbar.spec
```

### Manual `make install`

```bash
sudo make PREFIX=/usr install
# Optionally stage into ~/.config/omarchy/plugins/gabenavarro.taskbar without symlinks:
make install-user-plugin
```

`docs/assets/` showcase media is intentionally excluded from runtime `make install` and plugin staging targets so installed packages stay minimal.

---

## Configuration

Pinned apps, accent overrides, and custom workspace names are persisted in `~/.config/omarchy/taskbar.json` (or `~/.config/omarchy-taskbar/config.json` in standalone mode) and hot-reloaded on save:

```json
{
  "pinned": [
    "org.gnome.Nautilus",
    "firefox",
    "chromium",
    "com.mitchellh.ghostty",
    "omacalc",
    "omawrite",
    "YouTube"
  ],
  "accentMode": "wallpaper",
  "workspaceNames": {
    "1": "Code",
    "2": "Browser"
  }
}
```

Per-widget options in `~/.config/omarchy/shell.json` (or `manifest.json` defaults):

| Key | Default | Description |
|---|---|---|
| `role` | `"apps"` | Widget display mode: `"apps"` (taskbar strip) or `"taskview"` (Task View launcher button) |
| `backend` | `"auto"` | Compositor adapter: `"auto"`, `"hyprland"`, `"niri"`, `"sway"`, or `"wayland"` |
| `iconSize` | `19` | Icon size in logical pixels (`14–28`, auto-clamped to bar thickness) |
| `hoverDelayMs` | `240` | Hover delay in ms (`80–800`) before live thumbnail preview opens |
| `showHoverPreviews` | `true` | Enable/disable live GPU hover preview popups |
| `isolateWorkspaces` | `true` | Show only active-workspace windows alongside pinned apps |
| `accentMode` | `"wallpaper"` | Accent source: `"wallpaper"`, `"theme"`, `"neutral"`, or `"custom"` |
| `customAccentColor` | `""` | `#RRGGBB` hex color used when `accentMode` is `"custom"` |
| `enableAeroPeek` | `true` | Highlight hovered preview window in workspace while dimming others |

---

## Testing

The repository includes separated white-box (internal logic, edge cases, malformed inputs, QML/JS static validation) and black-box (plugin contract, CLI contract, packaging parity, live runtime smoke) test suites, plus GitHub Actions CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)):

```bash
make test            # run all white-box (50) + black-box (9) tests
make test-whitebox   # unit + regression + static QML/JS syntax tests (tests/whitebox/)
make test-blackbox   # manifest, install DESTDIR, CLI, packaging & runtime smoke (tests/blackbox/)
make validate        # run Omarchy's official zero-symlink plugin validator (`omarchy plugin validate .`)
```

---

## Troubleshooting

- **`omarchy plugin validate .` fails with symlink error**: Omarchy rejects plugins containing symlinks anywhere in the tree. Always install via `make install-user-plugin`, `omarchy plugin add ...`, or plain copies (`cp -rL`).
- **Task View stutters slightly on open in Hyprland**: Add the `no_anim` layer rule shown in [30-Second Quick Start](#omarchy-plugin) so Hyprland doesn't animate the fullscreen overlay opacity/slide on top of QML's reveal.
- **Wallpaper accent shows theme fallback**: Ensure `imagemagick` (`magick`) is installed (`optdepends`), or switch `accentMode` to `"theme"`, `"neutral"`, or `"custom"`.
- **Wrong compositor auto-detected**: Force a backend explicitly via `OMARCHY_TASKBAR_BACKEND=niri omarchy-taskbar run` (or `hyprland`, `sway`, `wayland`) or set `"backend"` in `shell.json` / `taskbar.json`.
- **Checking runtime health**: Run `omarchy-taskbar doctor` and inspect shell logs with `journalctl --user -n 50 --no-pager | grep gabenavarro.taskbar`.

---

## Contributing & License

Pull requests and issue reports are welcome! Directory overview:

- [`src/ui/`](src/ui/) — QML widgets and overlay views (`BarWidget.qml`, `TaskViewOverlay.qml`, etc.)
- [`src/models/`](src/models/) — Pure, side-effect-free JavaScript layout, grouping, and adapter logic
- [`src/backends/`](src/backends/) — Isolated per-compositor QML adapters and `AppResolver.qml`
- [`bin/omarchy-taskbar`](bin/omarchy-taskbar) & [`src/StandaloneShell.qml`](src/StandaloneShell.qml) — Standalone shell CLI and Quickshell entrypoint
- [`scripts/`](scripts/) — Atomic workspace reorder script & reproducible benchmark runner
- [`tests/`](tests/) — White-box and black-box test suites
- [`packaging/`](packaging/) — AUR `PKGBUILD`, Nix `flake.nix`, and Fedora RPM spec

Before submitting a PR, ensure `make validate && make test` passes cleanly with zero symlinks.

Licensed under the [MIT License](LICENSE).

# omarchy-taskbar

A Windows 10-inspired unified slim taskbar and Task View for [Omarchy](https://omarchy.org/), **Hyprland**, **Niri**, **Sway/i3**, and generic **Wayland** compositors, built on [Quickshell](https://quickshell.outfoxxed.me/).

## Features

### Unified Slim Taskbar (Milestone 1)

- **Unified Slim Taskbar (`gabenavarro.taskbar`, `role: "apps"`)**: Replaces separate floating docks inside a slim top/bottom/side bar across tiled, scrolling, and floating workspaces.
- **Virtual Desktop Isolation**: Shows pinned apps and running/minimized windows belonging to the active workspace (or all workspaces when isolated workspaces aren't supported).
- **Windows 10 Click Semantics**:
  - **Left-click** an idle pinned app: launches a new instance on the current workspace.
  - **Left-click** a single unfocused or minimized app: focuses and raises it.
  - **Left-click** a single focused window: minimizes on floating workspaces (or Sway scratchpad); preserves layout on tiled workspaces.
  - **Left-click** an app with multiple windows on the current workspace: toggles the live preview dropdown so you can inspect and pick the exact window.
  - **Middle-click**: launches a new instance on the current workspace.
  - **Right-click**: opens a themed context menu (*New window*, *Pin/Unpin*, *Move pin left/right*, *Minimize/Restore*, *Move to workspace*, *Other workspaces*, *Preview accent* mode, *Close / Close all*).
- **Wallpaper-Matched Accent & Aero Peek**:
  - Dynamically extracts the dominant vibrant accent color from your active wallpaper (`accentMode: "wallpaper"`, default), with `theme`, `neutral`, and `custom` (`customAccentColor`) options.
  - Hovering any window card in the preview dropdown activates **Aero Peek** on Hyprland: dims other windows on the workspace, raises hidden floating windows to the top, and draws a click-through accent spotlight frame around the hovered window.
- **Zero-Copy Live GPU Hover Previews**: Uses Wayland DMA-BUF (`ScreencopyView`) to display live window thumbnails on hover with inline close buttons.

### Task View Overlay & Workspace Management (Milestones 2 & 3)

- **Task View Bar Button & `Super + Tab`**: Toggle the per-monitor Task View overlay directly below the taskbar (`role: "taskview"` in Omarchy, or the standalone bar button / IPC outside Omarchy) while keeping the taskbar visible and interactive.
- **Top Workspace Strip**: Displays occupied and active workspaces alongside **`+ New`**, each rendering a lightweight miniature desktop preview (scaled wallpaper + positioned one-shot DMA-BUF window captures with zero idle cost).
- **Atomic Workspace Reordering**: Drag any workspace card in the top strip (or press `Ctrl + Shift + Left/Right`) to reorder workspaces cleanly on Hyprland (`change_id`) and Niri (`move-workspace-to-index`).
- **Inline Workspace Renaming**: Double-click a workspace header, press `F2`, or right-click a workspace card to edit its custom label inline (persisted across restarts in `~/.config/omarchy/taskbar.json` under `"workspaceNames"`).
- **Dynamic Aspect-Ratio Masonry Grid & Snapshot Cache**: Justified multi-row window cards match each window's real aspect ratio to maximize screen fill across any monitor, keeping at most one continuous live DMA-BUF stream (hovered/selected card), one-shot captures for other cards, and a featherweight tmpfs snapshot cache (`$XDG_RUNTIME_DIR/omarchy-taskbar-cache`) for minimized and off-workspace previews.
- **Drag-and-Drop Window Moving**: Drag any window card onto a workspace card or **`+ New`** in the top strip to move it cleanly.
- **Full Keyboard Navigation**:
  - `Arrows` / `hjkl`: Move window selection across masonry rows
  - `Tab` / `Shift+Tab`: Cycle workspaces
  - `Ctrl+Shift+Left/Right`: Reorder selected workspace left/right (when supported)
  - `F2`: Rename selected workspace inline
  - `1`–`9` / `0`: Inspect or jump to workspace slot 1–10
  - `N` / `+`: Open the next free workspace (`+ New`)
  - `Enter`: Focus the selected window (or switch to empty workspace)
  - `Delete` / `Backspace`: Close the selected window
  - `Esc` / `Super+Tab`: Exit Task View

### Cross-Compositor Adapters (Milestone 4)

A single `CompositorBackend` facade selects only the active backend via QML `Loader` using `backend` / `OMARCHY_TASKBAR_BACKEND` (`auto`, `hyprland`, `niri`, `sway`, `wayland`):

| Feature | Hyprland (Omarchy) | Niri | Sway / i3 | Generic Wayland |
|---|---|---|---|---|
| Window list + focus + close + live GPU previews | Yes | Yes | Yes | Yes (`wlr-foreign-toplevel`) |
| Workspaces strip + focus + move window | Yes (10-slot blocks) | Yes (`niri msg` event stream) | Yes (`I3` + `get_tree`) | Single workspace fallback |
| Minimize / Restore | Yes (`special:minimized`) | Disabled | Yes (Scratchpad) | Yes (`toplevel.minimized`) |
| Workspace reordering | Yes (Atomic `change_id`) | Yes (`move-workspace-to-index`) | Disabled | Disabled |
| Aero Peek spotlight | Yes | Disabled | Disabled | Disabled |

## Installation & Packaging

### 1. Omarchy Plugin

```bash
omarchy plugin add https://github.com/gabenavarro/omarchy-taskbar.git --enable
```

Optional recommended setup for a Windows 10-inspired top bar with Task View, centered apps, and right-aligned clock:

1. Disable the separate floating dock:
   ```bash
   omarchy plugin disable omarchy.dock
   ```
2. In `~/.config/omarchy/shell.json`, place `{ "id": "gabenavarro.taskbar", "role": "taskview" }` in `bar.layout.left` (beside `omarchy.workspaces`), `{ "id": "gabenavarro.taskbar", "role": "apps" }` in `bar.layout.center`, and `omarchy.clock` at the end of `bar.layout.right`.
3. Optionally create `~/.config/omarchy/themed/shell.toml.tpl` with `size-horizontal = 30` (under `[bar]`) and re-apply your theme (`omarchy theme set "$(omarchy theme current)"`) for a 30px bar.
4. Bind `Super + Tab` to toggle Task View in `~/.config/hypr/bindings.lua` and disable compositor layer animation in `~/.config/hypr/hyprland.lua`:
   ```lua
   -- ~/.config/hypr/bindings.lua
   o.rebind("SUPER + TAB", "Task View", { panel = "gabenavarro.taskbar" })

   -- ~/.config/hypr/hyprland.lua
   hl.layer_rule({ match = { namespace = "^omarchy-taskbar-taskview$" }, no_anim = true, animation = "none" })
   ```

### 2. Standalone Wayland (Niri, Sway, Hyprland, wlroots)

Requires **Quickshell** (`>= 0.2`). Run directly with the `omarchy-taskbar` CLI:

```bash
omarchy-taskbar doctor          # verify detected backend & Quickshell
omarchy-taskbar run             # start standalone 30px taskbar + Task View
omarchy-taskbar toggle          # toggle Task View overlay via IPC
```

Keybinding examples:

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

### 3. Arch Linux / AUR (`packaging/aur/PKGBUILD`)

```bash
cd packaging/aur
makepkg -si
```

### 4. NixOS & Home Manager (`flake.nix`)

```nix
# Run directly:
#   nix run github:gabenavarro/omarchy-taskbar
# Or enable the Home Manager module:
{
  imports = [ inputs.omarchy-taskbar.homeManagerModules.default ];
  programs.omarchy-taskbar = {
    enable = true;
    installOmarchyPlugin = true; # copies plugin without symlinks for Omarchy
    backend = "auto";
  };
}
```

### 5. Fedora / Copr RPM (`packaging/rpm/omarchy-taskbar.spec`)

```bash
rpmbuild -bb packaging/rpm/omarchy-taskbar.spec
```

### 6. Manual `make install`

```bash
sudo make PREFIX=/usr install
# Optionally install as an Omarchy user plugin without symlinks:
make install-user-plugin
```

## Configuration

Pinned apps and workspace names are stored in `~/.config/omarchy/taskbar.json` (or `~/.config/omarchy-taskbar/config.json` in standalone mode) and hot-reloaded on save:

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
  ]
}
```

Per-widget options in `~/.config/omarchy/shell.json`:

| Key | Default | Description |
|---|---|---|
| `role` | `"apps"` | Widget display mode: `"apps"` (taskbar strip) or `"taskview"` (Task View launcher button) |
| `backend` | `"auto"` | Compositor adapter: `"auto"`, `"hyprland"`, `"niri"`, `"sway"`, or `"wayland"` |
| `iconSize` | `19` | Icon size in logical pixels (`14–28`, auto-clamped to bar thickness) |
| `hoverDelayMs` | `240` | Hover delay in ms before live thumbnail preview opens |
| `showHoverPreviews` | `true` | Enable/disable live GPU hover preview popups |
| `isolateWorkspaces` | `true` | Show only active-workspace windows alongside pinned apps |
| `accentMode` | `"wallpaper"` | Accent source: `"wallpaper"`, `"theme"`, `"neutral"`, or `"custom"` |
| `customAccentColor` | `""` | `#RRGGBB` hex color used when `accentMode` is `"custom"` |
| `enableAeroPeek` | `true` | Highlight hovered preview window in workspace while dimming others |

## Development & Tests

Validate the Omarchy plugin manifest and run all unit & packaging tests:

```bash
omarchy plugin validate .
node --test tests/*.test.mjs
```

## Roadmap

- [x] **Milestone 1**: Unified slim taskbar bar widget (`gabenavarro.taskbar`) with live GPU hover previews
- [x] **Milestone 2**: Task View button + fullscreen blurred `Super + Tab` overlay with workspace strip & drag-and-drop
- [x] **Milestone 3**: Atomic Hyprland workspace reordering (`change_id`), double-click workspace rename, and off-workspace snapshot cache
- [x] **Milestone 4**: Cross-compositor adapters (Hyprland, Niri, Sway, generic Wayland), standalone shell CLI, and public packaging (AUR, Nix flake, Fedora Copr RPM)

## License

MIT

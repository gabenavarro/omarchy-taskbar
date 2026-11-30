# omarchy-taskbar

A Windows 10-inspired unified slim taskbar and Task View for [Omarchy](https://omarchy.org/) and Wayland compositors, built on [Quickshell](https://quickshell.outfoxxed.me/).

## Features

### Unified Slim Taskbar (Milestone 1)

- **Unified Slim Taskbar (`gabenavarro.taskbar`, `role: "apps"`)**: Replaces Omarchy's separate floating dock inside the slim top/bottom/side bar across tiled, scrolling, and floating workspaces.
- **Virtual Desktop Isolation**: Shows pinned apps and running/minimized windows belonging to the active workspace.
- **Windows 10 Click Semantics**:
  - **Left-click** an idle pinned app: launches a new instance on the current workspace.
  - **Left-click** a single unfocused or minimized app: focuses and raises it (restoring cleanly from `special:minimized`).
  - **Left-click** a single focused window: minimizes on floating workspaces; preserves layout on tiled workspaces.
  - **Left-click** an app with multiple windows on the current workspace: toggles the live preview dropdown so you can inspect and pick the exact window.
  - **Middle-click**: launches a new instance on the current workspace.
  - **Right-click**: opens a themed context menu (*New window*, *Pin/Unpin*, *Move pin left/right*, *Minimize/Restore*, *Move to workspace*, *Other workspaces*, *Preview accent* mode, *Close / Close all*).
- **Wallpaper-Matched Accent & Aero Peek**:
  - Dynamically extracts the dominant vibrant accent color from your active wallpaper (`accentMode: "wallpaper"`, default), with `theme`, `neutral`, and `custom` (`customAccentColor`) options.
  - Hovering any window card in the preview dropdown activates **Aero Peek**: dims other windows on the workspace, raises hidden floating windows to the top, and draws a click-through accent spotlight frame around the hovered window.
- **Zero-Copy Live GPU Hover Previews**: Uses Wayland DMA-BUF (`ScreencopyView`) to display live window thumbnails on hover with inline close buttons.

### Task View Overlay & Workspace Management (Milestones 2 & 3)

- **Task View Bar Button & `Super + Tab`**: Toggle the per-monitor Task View overlay directly below the taskbar (`role: "taskview"`) or via keyboard shortcut while keeping the taskbar visible and interactive.
- **Top Workspace Strip**: Displays occupied and active workspaces in each monitor's 10-slot block in a dedicated band immediately below the taskbar alongside a **`+ New`** card, each rendering a lightweight miniature desktop preview (scaled wallpaper + positioned one-shot DMA-BUF window captures with zero idle cost). Hover or click a card header to inspect its windows without leaving Task View, or click the preview area to jump directly.
- **Atomic Workspace Reordering**: Drag any workspace card in the top strip (or press `Ctrl + Shift + Left/Right`) to reorder workspaces atomically via Hyprland two-phase `change_id`, syncing Omarchy per-workspace layout modes, minimized tags, and custom names.
- **Inline Workspace Renaming**: Double-click a workspace header, press `F2`, or right-click a workspace card to edit its custom label inline (persisted across restarts in `~/.config/omarchy/taskbar.json` under `"workspaceNames"`).
- **Dynamic Aspect-Ratio Masonry Grid & Snapshot Cache**: Justified multi-row window cards match each window's real aspect ratio to maximize screen fill across any monitor, keeping at most one continuous live DMA-BUF stream (hovered/selected card), one-shot captures for other cards, and a featherweight tmpfs snapshot cache (`$XDG_RUNTIME_DIR/omarchy-taskbar-cache`) for minimized and off-workspace previews. Hover **`×`** or middle-click closes windows in place, and left-clicking focuses.
- **Drag-and-Drop Window Moving**: Drag any window card onto a workspace card or **`+ New`** in the top strip to move it silently (`movetoworkspacesilent`).
- **Full Keyboard Navigation**:
  - `Arrows` / `hjkl`: Move window selection across masonry rows
  - `Tab` / `Shift+Tab`: Cycle workspaces
  - `Ctrl+Shift+Left/Right`: Reorder selected workspace left/right
  - `F2`: Rename selected workspace inline
  - `1`–`9` / `0`: Inspect or jump to workspace slot 1–10
  - `N` / `+`: Open the next free workspace (`+ New`)
  - `Enter`: Focus the selected window (or switch to empty workspace)
  - `Delete` / `Backspace`: Close the selected window
  - `Esc` / `Super+Tab`: Exit Task View

## Installation (Omarchy)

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

## Configuration

Pinned apps are stored in `~/.config/omarchy/taskbar.json` and hot-reloaded on save:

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
| `iconSize` | `19` | Icon size in logical pixels (`14–28`, auto-clamped to bar thickness) |
| `hoverDelayMs` | `240` | Hover delay in ms before live thumbnail preview opens |
| `showHoverPreviews` | `true` | Enable/disable live GPU hover preview popups |
| `isolateWorkspaces` | `true` | Show only active-workspace windows alongside pinned apps |
| `accentMode` | `"wallpaper"` | Accent source: `"wallpaper"`, `"theme"`, `"neutral"`, or `"custom"` |
| `customAccentColor` | `""` | `#RRGGBB` hex color used when `accentMode` is `"custom"` |
| `enableAeroPeek` | `true` | Highlight hovered preview window in workspace while dimming others |

## Development & Tests

Validate the Omarchy plugin manifest and run unit tests:

```bash
omarchy plugin validate .
node --test tests/*.test.mjs
```

## Roadmap

- [x] **Milestone 1**: Unified slim taskbar bar widget (`gabenavarro.taskbar`) with live GPU hover previews
- [x] **Milestone 2**: Task View button + fullscreen blurred `Super + Tab` overlay with workspace strip & drag-and-drop
- [x] **Milestone 3**: Atomic Hyprland workspace reordering (`change_id`), double-click workspace rename, and off-workspace snapshot cache
- [ ] **Milestone 4**: Cross-compositor adapters (Niri, Sway, generic Wayland) for public Linux distribution

## License

MIT

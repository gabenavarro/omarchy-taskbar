# omarchy-taskbar

A Windows 10-inspired unified slim taskbar and Task View for [Omarchy](https://omarchy.org/) and Wayland compositors, built on [Quickshell](https://quickshell.outfoxxed.me/).

## Features (Milestone 1)

- **Unified Slim Taskbar (`gabenavarro.taskbar`)**: Replaces Omarchy's separate floating dock inside the slim top/bottom/side bar across tiled, scrolling, and floating workspaces.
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

## Installation (Omarchy)

```bash
omarchy plugin add https://github.com/gabenavarro/omarchy-taskbar.git --enable
```

Optional recommended setup for a Windows 10-inspired top bar with centered apps and right-aligned clock:

1. Disable the separate floating dock:
   ```bash
   omarchy plugin disable omarchy.dock
   ```
2. Place `gabenavarro.taskbar` in `bar.layout.center` and `omarchy.clock` in `bar.layout.right` in `~/.config/omarchy/shell.json`.
3. Optionally create `~/.config/omarchy/themed/shell.toml.tpl` with `size-horizontal = 30` (under `[bar]`) and re-apply your theme (`omarchy theme set "$(omarchy theme current)"`) for a 30px bar.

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
node --test tests/taskbar-model.test.mjs
```

## Roadmap

- [x] **Milestone 1**: Unified slim taskbar bar widget (`gabenavarro.taskbar`) with live GPU hover previews
- [ ] **Milestone 2**: Task View button + fullscreen blurred `Super + Tab` overlay with workspace strip & drag-and-drop
- [ ] **Milestone 3**: Atomic Hyprland workspace reordering (`change_id`), double-click workspace rename, and off-workspace snapshot cache
- [ ] **Milestone 4**: Cross-compositor adapters (Niri, Sway, generic Wayland) for public Linux distribution

## License

MIT

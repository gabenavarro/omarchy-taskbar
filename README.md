# omarchy-taskbar

A Windows 10-inspired unified slim taskbar and Task View for [Omarchy](https://omarchy.org/) and Wayland compositors, built on [Quickshell](https://quickshell.outfoxxed.me/).

## Features

- **Unified Slim Taskbar** (`gabenavarro.taskbar`): Combines pinned apps and active-workspace running apps directly inside Omarchy's slim bar across tiled, scrolling, and floating workspaces.
- **Virtual Desktop Isolation**: Shows pinned apps and windows belonging to the active workspace (including windows minimized from that workspace).
- **Zero-Copy Live GPU Hover Previews**: Uses Wayland DMA-BUF (`ScreencopyView`) to render live window thumbnails on hover with inline close buttons.
- **Context Menu & Pin Management**: Right-click any icon to launch a new window, pin/unpin, reorder pins left/right, minimize/restore, move to another workspace, jump to windows on other workspaces, or close.

## Installation (Omarchy)

```bash
omarchy plugin add https://github.com/gabenavarro/omarchy-taskbar.git --enable
```

## Roadmap

- [x] **Milestone 1**: Unified slim taskbar bar widget (`gabenavarro.taskbar`) with live GPU hover previews
- [ ] **Milestone 2**: Task View button + fullscreen blurred `Super + Tab` overlay with workspace strip & drag-and-drop
- [ ] **Milestone 3**: Atomic Hyprland workspace reordering (`change_id`), double-click workspace rename, and off-workspace snapshot cache
- [ ] **Milestone 4**: Cross-compositor adapters (Niri, Sway, generic Wayland) for public Linux distribution

## License

MIT

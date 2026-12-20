# Hypr Desktop for Dux Shell (DMS)

![Hypr Desktop](assets/screenshot.png)

A single composite DMS plugin (`daemon` + `dankbar-widget` + `ipc`) combining a floating-window desktop workflow and a **Show Desktop** bar button for **Hyprland (Lua >= 0.56)**.

## Features

| Feature | Works with DMS plugin only | Full experience (`setup.sh` backend) |
| --- | :---: | :---: |
| **Show Desktop** bar button (left-click toggle, configurable right-click) | Yes (pure Lua fallback) | Yes (`Masaustu.masaustu()`) |
| **Snap halves & quarters** (`Super+Arrows`, `Super+Numpad 1-9`) | — | Yes |
| **Drag-to-edge snap preview** (with DMS spring animation) | — | Yes (`masaustu` C++ plugin) |
| **Linked resize** between snapped windows & locked outer screen edges | — | Yes |
| **Independent maximize** + restore last floating size | — | Yes (`masaustu` C++ plugin) |
| **Persistent per-app window size** across restarts | — | Yes (`masaustu` C++ plugin) |
| **Live Alt+Tab MRU switcher** & **Window Overview** (`Ctrl+F8/F9/F10`, `Super+W`) | — | Yes |
| **Titlebar right-click & `Alt+F3` window menu** (move workspace, pin, minimize, maximize, close) | — | Yes |
| **Hyprbars titlebars** synced with DMS colors (`masaustu-cubuk` fork) | — | Yes |

## Requirements

- **Hyprland** >= 0.56 (Lua config)
- **Dux Shell (DMS)** >= 2.2.0
- `hyprpm` (requires `make`, a C++ compiler, and `pkg-config` with Hyprland / xcb development headers to build `masaustu` and `masaustu-cubuk`)
- `jq`, `python3`, and `git`

## Installation

### 1. Install the DMS plugin

Install **Hypr Desktop** from the DMS Plugin Registry (or clone this repo and symlink `plugin/` to `~/.config/dms/plugins/hyprDesktop`).

### 2. Install the Hyprland backend

Click **Install / Update Backend** in **DMS Settings → Plugins → Hypr Desktop**, or run the bundled script directly from the installed plugin or repository directory:

```bash
bash plugin/setup.sh --install
```

This script:
1. Links `~/.config/hypr/masaustu.lua` to the installed plugin checkout and appends `pcall(require, "masaustu")` to `~/.config/hypr/hyprland.lua`
2. Builds and enables the `masaustu` and `masaustu-cubuk` `hyprpm` plugins directly from the local installed checkout (no remote clone or auto-pull)
3. Installs and enables `hypr-desktop-renk.path` and `hypr-desktop-renk.service` systemd user units, which watch `~/.cache/dms/dms-colors.json` and reload Hyprland when the DMS theme changes (falling back to dark defaults if missing)

> **Note on Lua bridge behavior:** When loaded, `masaustu.lua` sets floating-by-default window rules for every window class, pins 3 persistent workspaces, and binds Super-tap (spotlight) and `Alt+Tab` directly in Lua.

### 3. Apply recommended keybindings (optional)

Click **Apply Keybinds** in the plugin settings, or run:

```bash
bash plugin/setup.sh --keybinds
```

> **Note:** Applying keybinds overwrites `SUPER+D`, `SUPER+M`, `SUPER+T`, `SUPER+W`, `SUPER+TAB`, `CTRL+F1–F3`, `CTRL+F8–F10`, `ALT+F3`, `SUPER+Arrows`, `SUPER+Numpad 1–9`, `SUPER+Page_Up`, and `SUPER+Page_Down` in DMS keybinds, and removes `SUPER+CTRL+up` and `SUPER+CTRL+down`.

## Keybindings

| Shortcut | Action |
| --- | --- |
| `Super + Arrows` | Snap left / right / top / bottom half |
| `Super + Numpad 1-9` | Snap quarters/halves (`5` maximizes/restores) |
| `Super + M` / `Super + Page_Up` | Maximize / restore last floating size |
| `Super + Page_Down` | Minimize window |
| `Super + D` | Show / restore desktop on active workspace |
| `Super + T` | Toggle tiling / floating |
| `Alt + Tab` | Live MRU window switcher |
| `Alt + F3` | Titlebar window menu |
| `Ctrl + F8` / `Super + Tab` | Workspaces overview |
| `Ctrl + F9` / `Super + W` | Current workspace windows overview |
| `Ctrl + F10` | All windows overview |
| `Super + Wheel` | Window opacity |
| `Super + Alt + Wheel` | Screen zoom |

## Uninstall

Click **Uninstall** in plugin settings, or run:

```bash
bash plugin/setup.sh --uninstall
```

Uninstall removes the `hyprpm` plugins, removes/restores keybinds modified by `Apply Keybinds`, disables and deletes the `hypr-desktop-renk` systemd user units, deletes the `masaustu.lua` symlink and `masaustu-renkler.lua`, and removes `pcall(require, "masaustu")` from `~/.config/hypr/hyprland.lua`. Then remove/disable **Hypr Desktop** in DMS Settings.

## License

MIT (see [LICENSE](LICENSE)). `hyprbars/` retains its original license (`hyprbars/LICENSE`).

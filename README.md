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
| **Mac-like minimize animation to dock** | — | Yes (`masaustu` + optional DMS `windowActionProvider`) |

## Requirements

- **Hyprland** >= 0.56 (Lua config)
- **Dux Shell (DMS)** >= 2.2.0
- `hyprpm` (for building the optional/recommended C++ plugins `masaustu` and `masaustu-cubuk`)
- `jq` and `python3`

## Installation

### 1. Install the DMS plugin

Install **Hypr Desktop** from the DMS Plugin Registry (or clone this repo and symlink `plugin/` to `~/.config/dms/plugins/hyprDesktop`).

### 2. Install the Hyprland backend

Click **Install / Update Backend** in **DMS Settings → Plugins → Hypr Desktop**, or run:

```bash
curl -fsSL https://raw.githubusercontent.com/KadirJeager/dms-hypr-desktop/main/setup.sh | bash -s -- --install
```

This command:
1. Clones this repository to `~/.local/share/dms-hypr-desktop`
2. Links `~/.config/hypr/masaustu.lua` and ensures `require("masaustu")` is in `~/.config/hypr/hyprland.lua`
3. Builds and enables the `masaustu` and `masaustu-cubuk` `hyprpm` plugins
4. Installs `hypr-desktop-renk.path` / `.service` to keep Hyprbars titlebar colors synced with DMS themes

### 3. Apply recommended keybindings (optional)

Click **Apply Keybinds** in the plugin settings, or run:

```bash
bash ~/.local/share/dms-hypr-desktop/setup.sh --keybinds
```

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
bash ~/.local/share/dms-hypr-desktop/setup.sh --uninstall
```

Then remove/disable **Hypr Desktop** in DMS Settings.

## License

MIT (see [LICENSE](LICENSE)). `hyprbars/` retains its original license (`hyprbars/LICENSE`).

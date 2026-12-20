#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

REPO_URL="https://github.com/KadirJeager/dms-hypr-desktop.git"
DEFAULT_REPO_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dms-hypr-desktop"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_DIR="$CONFIG_HOME/hypr"
SYSTEMD_DIR="$CONFIG_HOME/systemd/user"
SCRIPT_DIR=""

if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/hyprpm.toml" ]; then
  REPO_DIR="$SCRIPT_DIR"
elif [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/../hyprpm.toml" ]; then
  REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
else
  REPO_DIR="$DEFAULT_REPO_DIR"
fi

ACTION="${1:---install}"

ensure_repo() {
  if [ -d "$REPO_DIR/.git" ] && [ -f "$REPO_DIR/hyprpm.toml" ]; then
    if [ "$REPO_DIR" = "$DEFAULT_REPO_DIR" ]; then
      git -C "$REPO_DIR" pull --ff-only >/dev/null 2>&1 || true
    fi
    return 0
  fi
  if [ -f "$REPO_DIR/hyprpm.toml" ]; then
    return 0
  fi
  mkdir -p "$(dirname "$DEFAULT_REPO_DIR")"
  git clone --depth 1 "$REPO_URL" "$DEFAULT_REPO_DIR"
  REPO_DIR="$DEFAULT_REPO_DIR"
}

check_status() {
  python3 - "$REPO_DIR" "$HYPR_DIR" <<'PY'
import json, re, subprocess, sys
from pathlib import Path

repo_dir = Path(sys.argv[1])
hypr_dir = Path(sys.argv[2])

lua_link = hypr_dir / "masaustu.lua"
lua_installed = lua_link.is_file() or lua_link.is_symlink()

hyprland_lua = hypr_dir / "hyprland.lua"
hyprland_required = False
if hyprland_lua.is_file():
    text = hyprland_lua.read_text(errors="ignore")
    hyprland_required = bool(
        re.search(r'''^\s*(?:pcall\(\s*require\s*,\s*|require\(\s*)["']masaustu["']\s*\)''', text, re.M)
    )

masaustu_loaded = False
cubuk_loaded = False
try:
    out = subprocess.run(["hyprctl", "-j", "plugin", "list"], capture_output=True, text=True, timeout=5)
    if out.returncode == 0:
        plugins = json.loads(out.stdout or "[]")
        names = {p.get("name") for p in plugins}
        masaustu_loaded = "masaustu" in names
        cubuk_loaded = "masaustu-cubuk" in names
except Exception:
    pass

binds_file = hypr_dir / "dms/binds-user.lua"
keybinds_applied = False
if binds_file.is_file():
    btext = binds_file.read_text(errors="ignore")
    keybinds_applied = ("hyprDesktop pencereMenusu" in btext or "masaustu pencereMenusu" in btext) and ("Masaustu.yasla" in btext)

print(json.dumps({
    "luaInstalled": lua_installed,
    "hyprlandRequired": hyprland_required,
    "masaustuLoaded": masaustu_loaded,
    "cubukLoaded": cubuk_loaded,
    "keybindsApplied": keybinds_applied,
    "repoDir": str(repo_dir),
}))
PY
}

install_backend() {
  ensure_repo
  mkdir -p "$HYPR_DIR" "$SYSTEMD_DIR"

  ln -sfn "$REPO_DIR/hypr/masaustu.lua" "$HYPR_DIR/masaustu.lua"
  echo "Linked $HYPR_DIR/masaustu.lua -> $REPO_DIR/hypr/masaustu.lua"

  if [ -f "$HYPR_DIR/hyprland.lua" ]; then
    if ! grep -qE '^\s*(pcall\(\s*require\s*,\s*|require\(\s*)["'\'']masaustu["'\'']\s*\)' "$HYPR_DIR/hyprland.lua"; then
      printf '\npcall(require, "masaustu")\n' >> "$HYPR_DIR/hyprland.lua"
      echo "Added pcall(require, \"masaustu\") to $HYPR_DIR/hyprland.lua"
    fi
  fi

  if command -v hyprpm >/dev/null 2>&1; then
    if hyprpm list 2>/dev/null | grep -q 'Repository hypr-masaustu'; then
      echo "Note: legacy local hyprpm repository 'hypr-masaustu' is already installed."
      echo "Pass --replace-local to swap it with dms-hypr-desktop."
      if [ "${2:-}" = "--replace-local" ]; then
        hyprpm remove hypr-masaustu -n || true
      fi
    fi

    if ! hyprpm list 2>/dev/null | grep -q 'Repository dms-hypr-desktop'; then
      hyprpm update -n
      hyprpm add -f "$REPO_URL"
    else
      hyprpm update -n
    fi
    hyprpm enable masaustu || true
    hyprpm enable masaustu-cubuk || true
    hyprpm reload -n || true
  else
    echo "Warning: hyprpm not found; skipping C++ plugin build."
  fi

  cat > "$SYSTEMD_DIR/hypr-desktop-renk.path" <<'EOF'
[Unit]
Description=Watch DMS theme colors for Hypr Desktop titlebars

[Path]
PathChanged=%h/.cache/DankMaterialShell/dms-colors.json

[Install]
WantedBy=default.target
EOF

  cat > "$SYSTEMD_DIR/hypr-desktop-renk.service" <<EOF
[Unit]
Description=Sync Hypr Desktop titlebar colors with DMS theme

[Service]
Type=oneshot
ExecStart=/usr/bin/python3 $REPO_DIR/tools/renkleri-esitle.py
EOF

  systemctl --user daemon-reload || true
  systemctl --user enable --now hypr-desktop-renk.path || true
  python3 "$REPO_DIR/tools/renkleri-esitle.py" || true

  if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl reload || true
  fi
  echo "Hypr Desktop backend installed."
}

apply_keybinds() {
  ensure_repo
  python3 "$REPO_DIR/tools/kisayollari-esitle.py"
}

uninstall_backend() {
  if command -v hyprpm >/dev/null 2>&1; then
    hyprpm remove "$REPO_URL" -n 2>/dev/null || true
  fi
  systemctl --user disable --now hypr-desktop-renk.path 2>/dev/null || true
  rm -f "$SYSTEMD_DIR/hypr-desktop-renk.path" "$SYSTEMD_DIR/hypr-desktop-renk.service"
  systemctl --user daemon-reload || true
  if [ -L "$HYPR_DIR/masaustu.lua" ]; then
    rm -f "$HYPR_DIR/masaustu.lua"
  fi
  if [ -f "$HYPR_DIR/hyprland.lua" ]; then
    python3 - "$HYPR_DIR/hyprland.lua" <<'PY'
import os, re, sys, tempfile
from pathlib import Path

cfg = Path(sys.argv[1])
orig = cfg.read_text(encoding="utf-8", errors="ignore")
pattern = re.compile(r'''^\s*(?:pcall\(\s*require\s*,\s*|require\(\s*)["']masaustu["']\s*\)\s*(?:--.*)?$''')
lines = [ln for ln in orig.splitlines(keepends=True) if not pattern.match(ln.rstrip("\r\n"))]
updated = "".join(lines)
if updated != orig:
    st = cfg.stat()
    fd, tmp_path = tempfile.mkstemp(prefix=".hyprland.lua.", dir=str(cfg.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(updated)
        os.chmod(tmp_path, st.st_mode & 0o777)
        os.replace(tmp_path, cfg)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise
    print(f"Removed require/pcall for masaustu from {cfg}")
PY
  fi
  if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    hyprctl reload || true
  fi
  echo "Hypr Desktop backend uninstalled."
}

case "$ACTION" in
  --install)
    install_backend "$@"
    ;;
  --replace-local)
    install_backend --install --replace-local
    ;;
  --keybinds)
    apply_keybinds
    ;;
  --status)
    check_status
    ;;
  --uninstall)
    uninstall_backend
    ;;
  *)
    echo "Usage: $0 [--install|--replace-local|--keybinds|--status|--uninstall]" >&2
    exit 1
    ;;
esac

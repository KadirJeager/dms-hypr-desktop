#!/usr/bin/env python3
"""Apply or undo Hypr Desktop keybindings via DMS's persistent keybind API."""
import json
import os
import subprocess
import sys
from pathlib import Path

STATE_HOME = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state")))
YEDEK = STATE_HOME / "dms-hypr-desktop/eski-kisayollar.json"

ESLEMELER = [
    *[(f"CTRL+F{i}", f"workspace {i}", f"Workspace {i}") for i in range(1, 4)],
    ("CTRL+F8", "exec dms ipc call hyprDesktop genelGorunum alanlar", "Workspaces overview"),
    ("CTRL+F9", "exec dms ipc call hyprDesktop genelGorunum alan", "Current workspace windows"),
    ("SUPER+W", "exec dms ipc call hyprDesktop genelGorunum alan", "Current workspace windows"),
    ("CTRL+F10", "exec dms ipc call hyprDesktop genelGorunum tumu", "All windows"),
    ("SUPER+TAB", "exec dms ipc call hyprDesktop genelGorunum alanlar", "Workspaces overview"),
    ("ALT+F3", "exec dms ipc call hyprDesktop pencereMenusu", "Window menu"),
    ("SUPER+D", "exec dms ipc call hyprDesktop showDesktop", "Show desktop"),
    *[(f"SUPER+code:{kod}", f"exec hyprctl eval 'Masaustu.yasla(\"{yer}\")'", aciklama) for kod, yer, aciklama in [
        (79, "sol_ust", "Top-left quarter (numpad 7)"),
        (80, "ust", "Top half (numpad 8)"),
        (81, "sag_ust", "Top-right quarter (numpad 9)"),
        (83, "sol", "Left half (numpad 4)"),
        (85, "sag", "Right half (numpad 6)"),
        (87, "sol_alt", "Bottom-left quarter (numpad 1)"),
        (88, "alt", "Bottom half (numpad 2)"),
        (89, "sag_alt", "Bottom-right quarter (numpad 3)"),
    ]],
    ("SUPER+code:84", "exec hyprctl eval 'Masaustu.buyut()'", "Maximize / restore (numpad 5)"),
    ("SUPER+left", "exec hyprctl eval 'Masaustu.yasla(\"sol\")'", "Snap left"),
    ("SUPER+right", "exec hyprctl eval 'Masaustu.yasla(\"sag\")'", "Snap right"),
    ("SUPER+up", "exec hyprctl eval 'Masaustu.yasla(\"ust\")'", "Snap top"),
    ("SUPER+down", "exec hyprctl eval 'Masaustu.yasla(\"alt\")'", "Snap bottom"),
    ("SUPER+M", "exec hyprctl eval 'Masaustu.buyut()'", "Maximize / restore"),
    ("SUPER+Page_Up", "exec hyprctl eval 'Masaustu.buyut()'", "Maximize / restore"),
    ("SUPER+Page_Down", "exec hyprctl eval 'Masaustu.kucult()'", "Minimize window"),
    ("SUPER+T", "exec hyprctl eval 'Masaustu.doseme()'", "Toggle tiling / floating"),
]
KALDIR = ["SUPER+CTRL+up", "SUPER+CTRL+down"]


def mevcut_baglar() -> list[dict]:
    sonuc = json.loads(
        subprocess.run(
            ["dms", "keybinds", "show", "hyprland"],
            check=True,
            capture_output=True,
            text=True,
        ).stdout
    )
    return [b for bs in sonuc.get("binds", {}).values() for b in bs]


def bizim_eylem_mi(eylem: str) -> bool:
    return "Masaustu." in eylem or "hyprDesktop" in eylem


def yedekle(baglar: list[dict]) -> None:
    if YEDEK.exists():
        return
    hedef_tuslar = {tus for tus, _, _ in ESLEMELER} | set(KALDIR)
    kayitlar = []
    for b in baglar:
        tus = b.get("key", "")
        eylem = b.get("action", "")
        if tus in hedef_tuslar and eylem and not bizim_eylem_mi(eylem):
            kayitlar.append({
                "key": tus,
                "action": eylem,
                "desc": b.get("desc", ""),
            })
    YEDEK.parent.mkdir(parents=True, exist_ok=True)
    YEDEK.write_text(json.dumps(kayitlar, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def uygula() -> None:
    yedekle(mevcut_baglar())
    for tus, eylem, aciklama in ESLEMELER:
        subprocess.run(
            ["dms", "keybinds", "set", "hyprland", tus, eylem, "--desc", aciklama, "--json"],
            check=True,
        )
    for tus in KALDIR:
        subprocess.run(["dms", "keybinds", "remove", "hyprland", tus, "--json"], check=True)
    binds = mevcut_baglar()
    for tus, eylem, _ in ESLEMELER:
        assert any(b["key"] == tus and b["action"] == eylem for b in binds), (tus, eylem)
    for tus in KALDIR:
        assert not any(b["key"] == tus for b in binds), tus
    print("Hypr Desktop keybindings applied via DMS.")


def geri_al() -> None:
    try:
        baglar = mevcut_baglar()
    except (FileNotFoundError, subprocess.SubprocessError, json.JSONDecodeError) as hata:
        print(f"Warning: could not read DMS keybinds during undo: {hata}", file=sys.stderr)
        return
    for b in baglar:
        tus = b.get("key", "")
        eylem = b.get("action", "")
        if tus and bizim_eylem_mi(eylem):
            subprocess.run(["dms", "keybinds", "remove", "hyprland", tus, "--json"], check=False)
    if YEDEK.is_file():
        kayitlar = json.loads(YEDEK.read_text(encoding="utf-8"))
        for k in kayitlar:
            cmd = ["dms", "keybinds", "set", "hyprland", k["key"], k["action"]]
            if k.get("desc"):
                cmd.extend(["--desc", k["desc"]])
            cmd.append("--json")
            subprocess.run(cmd, check=False)
        YEDEK.unlink(missing_ok=True)
    print("Hypr Desktop keybindings removed/restored.")


def main() -> None:
    if len(sys.argv) > 1 and sys.argv[1] == "--undo":
        geri_al()
    else:
        uygula()


if __name__ == "__main__":
    main()

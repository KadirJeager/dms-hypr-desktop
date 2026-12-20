import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Common
import qs.Services

// Hypr Desktop daemon:
//  - Renders drag-snap preview, live Alt+Tab switcher, window overview and titlebar context menu.
//  - Provides IPC commands ("hyprDesktop") including Show Desktop with pure-Lua fallback.
//  - Reports setup status and drives bundled setup.sh for the optional/recommended hyprpm C++ + Lua backend.
Item {
    id: root

    property string pluginId: ""
    property var pluginService: null

    readonly property string pluginDir: {
        const raw = String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "");
        return raw;
    }
    readonly property string localSetupScript: pluginDir + "/setup.sh"

    property var statusObj: ({
            "luaInstalled": false,
            "hyprlandRequired": false,
            "masaustuLoaded": false,
            "cubukLoaded": false,
            "keybindsApplied": false,
            "repoDir": ""
        })
    property bool busy: false
    property string lastLog: ""
    property var fallbackHiddenByWs: ({})

    readonly property bool backendReady: statusObj.luaInstalled === true && statusObj.masaustuLoaded === true

    SurukleOnizleme {
        id: onizleme
        etkin: CompositorService.isHyprland
    }

    PencereGecisi {
        id: gecis
        etkin: CompositorService.isHyprland
    }

    GenelGorunum {
        id: genel
        etkin: CompositorService.isHyprland
    }

    PencereMenusu {
        id: menu
        etkin: CompositorService.isHyprland
    }

    function showDesktop() {
        if (!CompositorService.isHyprland)
            return;
        if (root.statusObj.luaInstalled) {
            Quickshell.execDetached(["hyprctl", "eval", "Masaustu.masaustu()"]);
            return;
        }
        fallbackShowDesktop();
    }

    function fallbackShowDesktop() {
        fallbackProc.running = false;
        fallbackProc.running = true;
    }

    function openOverview(scope) {
        gecis.bitir();
        if (scope === "alanlar" || scope === "workspaces") {
            genel.kapat();
            Quickshell.execDetached(["dms", "ipc", "call", "hypr", "toggleOverview"]);
        } else if (scope === "alan" || scope === "tumu") {
            Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.genel_gorunum("' + scope + '")']);
        }
    }

    function openWindowMenu() {
        gecis.bitir();
        Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.pencere_menusu("", "klavye")']);
    }

    function refreshStatus() {
        if (statusProc.running)
            return;
        statusProc.buf = "";
        statusProc.running = true;
    }

    function runSetup(action) {
        if (root.busy)
            return;
        const flag = action === "keybinds" ? "--keybinds" : action === "uninstall" ? "--uninstall" : "--install";
        root.busy = true;
        root.lastLog = "";
        setupProc.flag = flag;
        setupProc.buf = "";
        setupProc.running = true;
    }

    Process {
        id: statusProc
        property string buf: ""
        command: ["bash", root.localSetupScript, "--status"]
        stdout: SplitParser {
            onRead: line => statusProc.buf += line + "\n"
        }
        onExited: code => {
            if (code === 0 && statusProc.buf.trim() !== "") {
                try {
                    root.statusObj = JSON.parse(statusProc.buf.trim());
                } catch (e) {
                    console.warn("hyprDesktop: status parse error:", e);
                }
            }
        }
    }

    Process {
        id: setupProc
        property string flag: "--install"
        property string buf: ""
        command: ["bash", root.localSetupScript, setupProc.flag]
        stdout: SplitParser {
            onRead: line => {
                setupProc.buf += line + "\n";
                root.lastLog = setupProc.buf.trim();
            }
        }
        stderr: SplitParser {
            onRead: line => {
                setupProc.buf += line + "\n";
                root.lastLog = setupProc.buf.trim();
            }
        }
        onExited: code => {
            root.busy = false;
            if (code !== 0 && root.lastLog === "")
                root.lastLog = "Exit code: " + code;
            root.refreshStatus();
        }
    }

    Process {
        id: fallbackProc
        command: ["bash", "-c", "set -euo pipefail; state=\"${XDG_RUNTIME_DIR:-/tmp}/hypr-desktop-show\"; exec 9>\"${state}.lock\"; flock -n 9 || exit 0; ws=$(hyprctl monitors -j | jq -r '.[] | select(.focused == true) | .activeWorkspace.name' | head -n1); [ -n \"$ws\" ] || exit 0; file=\"${state}-${ws}\"; move_win() { hyprctl dispatch \"hl.dsp.window.move({ workspace = \\\"$1\\\", window = \\\"address:$2\\\", silent = true })\" >/dev/null; }; if [ -f \"$file\" ]; then while IFS= read -r addr; do [ -n \"$addr\" ] && move_win \"$ws\" \"$addr\"; done < \"$file\"; rm -f \"$file\"; else addrs=$(hyprctl clients -j | jq -r --arg w \"$ws\" '.[] | select(.workspace.name == $w and (.pinned | not)) | .address'); [ -n \"$addrs\" ] || exit 0; printf '%s\\n' \"$addrs\" > \"$file\"; while IFS= read -r addr; do [ -n \"$addr\" ] && move_win \"special:hyprdesktop\" \"$addr\"; done <<< \"$addrs\"; fi"]
    }

    IpcHandler {
        target: "hyprDesktop"

        function pencereMenusu(): void {
            root.openWindowMenu();
        }

        function genelGorunum(kapsam: string): void {
            root.openOverview(kapsam);
        }

        function showDesktop(): void {
            root.showDesktop();
        }

        function snap(direction: string): void {
            const allowed = ["sol", "sag", "ust", "alt", "sol_ust", "sag_ust", "sol_alt", "sag_alt", "left", "right", "top", "bottom", "top_left", "top_right", "bottom_left", "bottom_right"];
            const map = {
                "left": "sol",
                "right": "sag",
                "top": "ust",
                "bottom": "alt",
                "top_left": "sol_ust",
                "top_right": "sag_ust",
                "bottom_left": "sol_alt",
                "bottom_right": "sag_alt"
            };
            if (!allowed.includes(direction))
                return;
            const target = map[direction] || direction;
            Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.yasla("' + target + '")']);
        }

        function maximize(): void {
            Quickshell.execDetached(["hyprctl", "eval", "Masaustu.buyut()"]);
        }

        function status(): string {
            return JSON.stringify(root.statusObj);
        }
    }

    Connections {
        target: CompositorService.isHyprland ? Hyprland : null

        function onRawEvent(olay) {
            if (olay.name === "masaustuonizleme")
                onizleme.olay(olay.data);
            else if (olay.name === "masaustugecis")
                gecis.olay(olay.data);
            else if (olay.name === "masaustumenu")
                menu.olay(olay.data);
            else if (olay.name === "masaustugenel") {
                const alanlar = olay.data.split(",");
                if (alanlar.length === 3)
                    genel.toggle(alanlar[0], alanlar[1], Number(alanlar[2]));
            }
        }
    }

    Component.onCompleted: {
        if (CompositorService.isHyprland)
            refreshStatus();
    }
}

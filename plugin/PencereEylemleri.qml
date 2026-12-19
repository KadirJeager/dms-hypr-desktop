import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Common
import qs.Services

Item {
    id: root
    property bool available: false
    readonly property var durumlar: {
        const sonuc = new Map();
        for (const w of Hyprland.toplevels.values) {
            if (!w.wayland) continue;
            const v = w.lastIpcObject;
            const etiketler = v?.tags ?? [];
            const kucuk = etiketler.includes("kucuk");
            const kaynak = etiketler.find(t => /^kucuk-alan-\d+$/.test(t));
            sonuc.set(w.wayland, {
                adres: String(w.address).replace(/^0x/, ""),
                kucuk: kucuk,
                alan: kucuk ? (kaynak ? Number(kaynak.slice(11)) : (w.monitor?.activeWorkspace?.id ?? Hyprland.focusedWorkspace?.id)) : w.workspace?.id,
                ozel: !kucuk && v?.workspace?.name?.startsWith("special:")
            });
        }
        return sonuc;
    }
    onDurumlarChanged: if (available) CompositorService.scheduleSort()

    function tazele() { Hyprland.refreshToplevels(); }
    function canMinimize(w) { return !!w && durumlar.has(w) && !durumlar.get(w).ozel; }
    function isMinimized(w) { return durumlar.get(w)?.kucuk === true; }
    function workspaceId(w) { return durumlar.get(w)?.alan ?? null; }
    function komut(w, ad, hedef) {
        const adres = durumlar.get(w)?.adres ?? "";
        if (!/^[0-9a-fA-F]+$/.test(adres)) return;
        let ek = "";
        if (hedef && [hedef.x, hedef.y, hedef.width, hedef.height].every(Number.isFinite)) {
            const ekran = String(hedef.screen).replace(/[^a-zA-Z0-9_.:-]/g, "");
            const ns = hedef.namespace === "dms:bar" ? "dms:bar" : "dms:dock";
            const edge = ["top", "bottom", "left", "right"].includes(hedef.edge) ? hedef.edge : "";
            ek = `, {edge="${edge}", screen="${ekran}", namespace="${ns}", x=${hedef.x}, y=${hedef.y}, width=${hedef.width}, height=${hedef.height}}`;
        }
        Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.' + ad + '("' + (ad === "kucult" ? "address:" : "") + '0x' + adres + '"' + ek + ')']);
    }
    function minimize(w, hedef) { komut(w, "kucult", hedef); }
    function restore(w, hedef) { komut(w, "gecis_sec", hedef); }
    function denetle() {
        if (!CompositorService.isHyprland || CompositorService.windowActionProvider === undefined) return;
        Proc.runCommand("masaustu-pencere-eylemleri", ["hyprctl", "eval", "assert(Masaustu and Masaustu.kucult and Masaustu.gecis_sec)"], (cikti, kod) => {
            available = kod === 0 && cikti.trim() === "ok";
            if (available) CompositorService.windowActionProvider = root;
            else if (CompositorService.windowActionProvider === root) CompositorService.windowActionProvider = null;
            CompositorService.scheduleSort();
        });
    }
    Component.onCompleted: denetle()
    Component.onDestruction: if (CompositorService.windowActionProvider === root) CompositorService.windowActionProvider = null
    readonly property bool hyprland: CompositorService.isHyprland
    onHyprlandChanged: denetle()
    Connections {
        target: root.hyprland ? Hyprland : null
        function onRawEvent(event) {
            if (event.name === "configreloaded") root.denetle();
            if (event.name === "masaustupenceredurum") Qt.callLater(root.tazele);
        }
    }
}

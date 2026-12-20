import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets

Scope {
    id: root
    property bool etkin: true
    property bool suruyor: false
    property bool acik: false
    property string ekranAdi: ""
    property string secili: ""
    property var adresler: []
    function temizAdres(a) { return String(a).replace(/^0x/, "").toLowerCase(); }
    readonly property var pencereler: {
        const mevcut = Hyprland.toplevels.values;
        return adresler.map(a => mevcut.find(w => temizAdres(w.address) === a)).filter(w => w !== undefined);
    }
    function bitir() {
        gecikme.stop();
        suruyor = false;
        acik = false;
        adresler = [];
    }
    function olay(veri) {
        const p = veri.split(",");
        if (!etkin || p[0] === "bitir") { bitir(); return; }
        if (p[0] !== "goster" || p.length < 4) return;
        if (!p.slice(2).every(a => /^(0x)?[0-9a-fA-F]+$/.test(a))) return;
        secili = temizAdres(p[2]);
        adresler = [...new Set(p.slice(3).map(temizAdres))];
        if (!suruyor) {
            // Compositor olayında odak değişiminin ekranı vardır; IPC modeli bir
            // sonraki turda yenilense de kartlar yanlış ekranda açılmaz.
            ekranAdi = p[1];
            suruyor = true;
            gecikme.start();
        }
    }
    function sec(adres) {
        const a = temizAdres(adres);
        if (!/^[0-9a-f]+$/.test(a)) return;
        Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.gecis_sec("0x' + a + '")']);
        bitir();
    }
    onEtkinChanged: if (!etkin) bitir()
    Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root.suruyor && !Quickshell.screens.some(s => s.name === root.ekranAdi))
                root.bitir();
        }
    }
    Timer { id: gecikme; interval: 120; onTriggered: root.acik = root.suruyor }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            visible: root.acik && root.etkin && root.pencereler.length > 0 && modelData.name === root.ekranAdi
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            mask: Region { item: liste }
            WlrLayershell.namespace: "dms:masaustu-gecis"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            // Çapasız yüzey ekranın ortasında; yalnız kart alanı fare girdisi alır.
            readonly property real bosluk: Theme.spacingM
            readonly property real kartGen: Math.min(Theme.fontSizeMedium * 18, screen.width * 0.7)
            readonly property real onizlemeYuk: Math.min(kartGen * 0.625, screen.height * 0.45)
            readonly property real kartYuk: onizlemeYuk + Theme.fontSizeMedium * 3 + bosluk
            readonly property int sira: root.pencereler.findIndex(w => root.temizAdres(w.address) === root.secili)
            implicitWidth: Math.min(screen.width - 2 * bosluk, root.pencereler.length * (kartGen + bosluk) + bosluk)
            implicitHeight: kartYuk + 2 * bosluk
            function secimiGoster() {
                if (sira < 0) return;
                const x = sira * (kartGen + bosluk);
                if (x < liste.contentX) liste.contentX = x;
                else if (x + kartGen > liste.contentX + liste.width) liste.contentX = x + kartGen - liste.width;
                vurgu.yerlestir(x, 0, kartGen, kartYuk, !visible);
            }
            onSiraChanged: Qt.callLater(secimiGoster)
            onVisibleChanged: Qt.callLater(secimiGoster)
            onImplicitWidthChanged: Qt.callLater(secimiGoster)
            Rectangle {
                anchors.fill: parent
                radius: Theme.cornerRadius
                color: Theme.surfaceContainer
                border.color: Theme.outlineVariant
                border.width: Theme.outlineWidth
            }
            DFlickable {
                id: liste
                anchors.fill: parent
                anchors.margins: panel.bosluk
                contentWidth: satir.width
                contentHeight: panel.kartYuk
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick
                SpringKutu {
                    id: vurgu
                    visible: panel.sira >= 0
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.cornerRadius
                        color: Theme.withAlpha(Theme.primary, 0.15)
                        border.color: Theme.primary
                        border.width: Theme.outlineWidthFocused
                    }
                }
                Row {
                    id: satir
                    spacing: panel.bosluk
                    Repeater {
                        model: root.pencereler
                        PencereKarti {
                            required property var modelData
                            width: panel.kartGen
                            height: panel.kartYuk
                            pencere: modelData
                            yakala: panel.visible
                            onSecildi: root.sec(modelData.address)
                        }
                    }
                }
            }
        }
    }
}

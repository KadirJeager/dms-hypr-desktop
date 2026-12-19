import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets

Scope {
    id: root
    property bool etkin: true
    property bool acik: false
    property string kapsam: "alan"
    property string ekranAdi: ""
    property int alanId: 0
    property string secili: ""
    readonly property var pencereler: Hyprland.toplevels.values.filter(w => {
        const v = w.lastIpcObject;
        return v?.mapped !== false && (kapsam === "tumu" || w.workspace?.id === alanId || v?.pinned);
    }).sort((a, b) => (a.lastIpcObject?.focusHistoryID ?? 0) - (b.lastIpcObject?.focusHistoryID ?? 0));
    function kapat() { acik = false; }
    function toggle(kip, ekran, alan) {
        if (!etkin || !["alan", "tumu"].includes(kip)) return;
        if (!Quickshell.screens.some(s => s.name === ekran) || !Number.isFinite(alan)) return;
        if (acik && kapsam === kip) { kapat(); return; }
        Quickshell.execDetached(["dms", "ipc", "call", "hypr", "closeOverview"]);
        kapsam = kip;
        ekranAdi = ekran;
        alanId = alan;
        secili = Hyprland.activeToplevel?.address ?? pencereler[0]?.address ?? "";
        acik = true;
    }
    function sec(adres) {
        const a = String(adres).replace(/^0x/, "");
        if (!/^[0-9a-fA-F]+$/.test(a)) return;
        kapat();
        Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.gecis_sec("0x' + a + '")']);
    }
    function ilerle(fark) {
        const n = pencereler.length;
        if (!n) return;
        const i = pencereler.findIndex(w => w.address === secili);
        secili = pencereler[(Math.max(0, i) + fark + n) % n].address;
    }
    onPencerelerChanged: if (!pencereler.some(w => w.address === secili)) secili = pencereler[0]?.address ?? ""
    onEtkinChanged: if (!etkin) kapat()
    Connections {
        target: Quickshell
        function onScreensChanged() { if (!Quickshell.screens.some(s => s.name === root.ekranAdi)) root.kapat(); }
    }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            readonly property bool aktif: root.acik && root.etkin && screen.name === root.ekranAdi
            visible: aktif || yay.running
            mask: Region { item: panel.aktif ? klavye : null }
            onAktifChanged: yay.retarget(aktif ? 1 : 0)
            SpringMotion {
                id: yay
                readonly property var ayar: Theme.springPreset("standardDefaultSpatial")
                stiffness: ayar.stiffness; damping: ayar.damping; mass: ayar.mass
                reducedMotion: Theme.reduceMotion
            }
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"
            WlrLayershell.namespace: "dms:masaustu-genel"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: aktif ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            // Gecikmeli çağrı gelene kadar panel (ekran çıkarılınca) yok edilmiş olabilir.
            onVisibleChanged: if (visible) Qt.callLater(() => klavye?.forceActiveFocus())
            Rectangle { anchors.fill: parent; color: Theme.withAlpha(Theme.surface, 0.94 * Math.max(0, Math.min(1, yay.value))) }
            MouseArea { anchors.fill: parent; onClicked: root.kapat() }
            Item {
                id: klavye
                opacity: Math.max(0, Math.min(1, yay.value))
                scale: Theme.reduceMotion ? 1 : 0.95 + 0.05 * yay.value
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) root.kapat();
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.sec(root.secili);
                    else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) root.ilerle(event.modifiers & Qt.ShiftModifier ? -1 : 1);
                    else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) root.ilerle(-1);
                    else if (event.key === Qt.Key_Down) root.ilerle(liste.sutun);
                    else if (event.key === Qt.Key_Up) root.ilerle(-liste.sutun);
                    else return;
                    event.accepted = true;
                }
                Text {
                    id: baslik
                    anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: Theme.spacingXL * 2 }
                    text: root.kapsam === "tumu" ? I18n.trFor("hyprDesktop", "All windows") : I18n.trFor("hyprDesktop", "Workspace %1").arg(Hyprland.workspaces.values.find(w => w.id === root.alanId)?.name ?? root.alanId)
                    color: Theme.surfaceText
                    font { family: Theme.fontFamily; pixelSize: Theme.fontSizeXLarge; weight: Font.Medium }
                }
                Text {
                    anchors.centerIn: parent
                    visible: root.pencereler.length === 0
                    text: I18n.trFor("hyprDesktop", "No open windows on this workspace")
                    color: Theme.surfaceVariantText
                    font { family: Theme.fontFamily; pixelSize: Theme.fontSizeLarge }
                }
                GridView {
                    id: liste
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: baslik.y + baslik.height + Theme.spacingXL + Math.max(0, (kullanilirYuk - height) / 2)
                    readonly property real kullanilirYuk: Math.max(0, ipucu.y - baslik.y - baslik.height - Theme.spacingXL * 2)
                    readonly property real kullanilirGen: Math.max(1, parent.width - Theme.spacingXL * 2)
                    width: Math.min(kullanilirGen, sutun * Theme.fontSizeMedium * 30)
                    height: Math.min(kullanilirYuk, Math.ceil(root.pencereler.length / sutun) * cellHeight)
                    clip: true
                    readonly property int sutun: Math.max(1, Math.min(root.pencereler.length, Math.floor(kullanilirGen / (Theme.fontSizeMedium * 22)), Math.ceil(Math.sqrt(root.pencereler.length * kullanilirGen / Math.max(1, kullanilirYuk) * 0.75))))
                    cellWidth: width / sutun
                    cellHeight: Math.min(cellWidth * 0.75, Math.max(Theme.fontSizeMedium * 10, kullanilirYuk))
                    model: root.pencereler
                    currentIndex: root.pencereler.findIndex(w => w.address === root.secili)
                    onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, GridView.Contain)
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: Item {
                        id: hucre
                        required property var modelData
                        width: liste.cellWidth; height: liste.cellHeight
                        Rectangle {
                            anchors { fill: parent; margins: Theme.spacingS }
                            radius: Theme.cornerRadius
                            color: Theme.surfaceContainer
                            border.color: hucre.modelData?.address === root.secili ? Theme.primary : Theme.outlineVariant
                            border.width: hucre.modelData?.address === root.secili ? 2 : 1
                            PencereKarti {
                                anchors.fill: parent
                                pencere: hucre.modelData
                                alanGoster: root.kapsam === "tumu"
                                yakala: panel.visible
                                onSecildi: root.sec(hucre.modelData?.address)
                            }
                        }
                    }
                }
                Text {
                    id: ipucu
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: Theme.spacingXL }
                    text: I18n.trFor("hyprDesktop", "← ↑ ↓ → Select    Enter Open    Esc Close")
                    color: Theme.surfaceVariantText
                    font { family: Theme.fontFamily; pixelSize: Theme.fontSizeSmall }
                }
            }
        }
    }
}

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import qs.Widgets

// Başlık çubuğuna sağ tıklanınca ya da Alt+F3 ile açılan pencere menüsü. Lua `Masaustu.pencere_menusu`
// "masaustumenu" olayını imleç konumu ve pencere durumuyla yayımlar; seçimler
// `Masaustu.pencere_eylemi` ile uygulanır. Dışarı tıklama, Escape ya da pencerenin
// kapanması menüyü kapatır.
Scope {
    id: root
    property bool etkin: true
    property bool acik: false
    property string adres: ""
    property string ekranAdi: ""
    property point konum: Qt.point(0, 0)
    property int alan: 0
    property int alanSayisi: 0
    property int tamEkran: 0
    property bool sabit: false
    property bool serbest: true
    property int secili: -1

    readonly property var pencere: Hyprland.toplevels.values.find(t => "0x" + t.address === adres) ?? null
    readonly property string appId: pencere?.lastIpcObject?.class ?? pencere?.wayland?.appId ?? ""
    readonly property var entry: appId ? DesktopEntries.heuristicLookup(Paths.moddedAppId(appId)) : null
    readonly property var eylemler: [
        { ad: "sabitle", simge: "push_pin", yazi: I18n.trFor("hyprDesktop", "Show on all workspaces"), isaret: sabit, yalnizSerbest: true },
        { ad: "kucult", simge: "minimize", yazi: I18n.trFor("hyprDesktop", "Minimize") },
        { ad: "buyut", simge: tamEkran === 1 ? "close_fullscreen" : "open_in_full", yazi: tamEkran === 1 ? I18n.trFor("hyprDesktop", "Restore size") : I18n.trFor("hyprDesktop", "Maximize") },
        { ad: "tam_ekran", simge: tamEkran === 2 ? "fullscreen_exit" : "fullscreen", yazi: tamEkran === 2 ? I18n.trFor("hyprDesktop", "Exit fullscreen") : I18n.trFor("hyprDesktop", "Fullscreen") },
        { ad: "kapat", simge: "close", yazi: I18n.trFor("hyprDesktop", "Close"), tehlike: true }
    ].filter(e => serbest || !e.yalnizSerbest)

    // olay: adres,ekran,x,y,alan,alanSayisi,tamEkran,sabit,serbest,klavye
    function olay(veri) {
        const p = String(veri).split(",");
        if (!etkin || p.length !== 10 || !/^0x[0-9a-fA-F]+$/.test(p[0])) return;
        const sayilar = p.slice(2).map(Number);
        if (!sayilar.every(Number.isFinite) || !Quickshell.screens.some(s => s.name === p[1])) return;
        // Alt+F3 açık menüde tekrar basılınca (Hyprland bağı odaktaki katmandan önce işler) kapatır.
        if (acik && sayilar[7] === 1 && p[0] === adres) {
            kapat();
            return;
        }
        adres = p[0];
        ekranAdi = p[1];
        konum = Qt.point(sayilar[0], sayilar[1]);
        alan = sayilar[2];
        alanSayisi = Math.max(0, Math.min(10, sayilar[3]));
        tamEkran = sayilar[4];
        sabit = sayilar[5] === 1;
        serbest = sayilar[6] === 1;
        // Klavyeden açılınca ilk eylem seçili gelir; Enter hemen uygular.
        secili = sayilar[7] === 1 ? 0 : -1;
        acik = true;
    }
    function kapat() { acik = false; }
    // Shift basılıyken Qt rakam yerine düzenin sembolünü bildirir (TR: Shift+2 = '); üst sıradaki
    // rakamlar fiziksel tuştan (xkb kodu = evdev + 8, KEY_1..KEY_9 = 2..10), tuş takımı Qt'den okunur.
    function rakam(event) {
        if (event.nativeScanCode >= 10 && event.nativeScanCode <= 18) return event.nativeScanCode - 9;
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) return event.key - Qt.Key_0;
        return 0;
    }
    function uygula(eylem, deger) {
        const a = adres;
        kapat();
        if (!/^0x[0-9a-fA-F]+$/.test(a) || !/^[a-z_]+$/.test(eylem)) return;
        const d = Number.isInteger(deger) ? String(deger) : "";
        Quickshell.execDetached(["hyprctl", "eval", 'Masaustu.pencere_eylemi("' + a + '", "' + eylem + '", "' + d + '")']);
    }

    onPencereChanged: if (acik && !pencere) kapat()
    onEtkinChanged: if (!etkin) kapat()
    Connections {
        target: Quickshell
        function onScreensChanged() { if (!Quickshell.screens.some(s => s.name === root.ekranAdi)) root.kapat(); }
    }
    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() { root.kapat(); }
    }

    component AlanSatiri: Column {
        id: satir
        property string baslik: ""
        property string eylem: ""
        width: parent.width
        spacing: Theme.spacingXS
        StyledText {
            x: Theme.spacingS
            text: satir.baslik
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }
        Row {
            x: Theme.spacingS
            spacing: Theme.spacingXS
            Repeater {
                model: root.alanSayisi
                Rectangle {
                    id: cip
                    required property int index
                    readonly property int no: index + 1
                    readonly property bool bulunulan: no === root.alan
                    width: Theme.spacingXL + Theme.spacingM
                    height: Theme.spacingXL + Theme.spacingXS
                    radius: Theme.cornerRadius
                    color: bulunulan ? Theme.primary : alanFare.containsMouse ? BlurService.hoverColor(Theme.widgetBaseHoverColor) : Theme.withAlpha(Theme.surfaceText, 0.06)
                    StyledText {
                        anchors.centerIn: parent
                        text: cip.no
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: cip.bulunulan ? Font.Bold : Font.Medium
                        color: cip.bulunulan ? Theme.primaryText : Theme.surfaceText
                    }
                    DRipple { id: alanDalga; rippleColor: Theme.surfaceText; cornerRadius: Theme.cornerRadius }
                    MouseArea {
                        id: alanFare
                        anchors.fill: parent
                        enabled: !cip.bulunulan
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: mouse => alanDalga.trigger(mouse.x, mouse.y)
                        onClicked: root.uygula(satir.eylem, cip.no)
                    }
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            readonly property bool aktif: root.acik && root.etkin && modelData.name === root.ekranAdi
            visible: aktif || kutu.opacity > 0
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"
            mask: Region { item: panel.aktif ? tam : null }
            WlrLayershell.namespace: "dms:masaustu-pencere-menusu"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: aktif ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            // Gecikmeli çağrı gelene kadar panel (ekran çıkarılınca) yok edilmiş olabilir.
            onAktifChanged: if (aktif) Qt.callLater(() => klavye?.forceActiveFocus())

            Item { id: tam; anchors.fill: parent }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.kapat()
            }

            WindowBlur {
                targetWindow: panel
                blurX: kutu.x
                blurY: kutu.y
                blurWidth: panel.aktif ? kutu.width : 0
                blurHeight: panel.aktif ? kutu.height : 0
                blurRadius: Theme.cornerRadius
            }

            Rectangle {
                id: kutu
                readonly property real bosluk: Theme.spacingS
                width: Math.min(panel.width - 2 * bosluk, Math.max(Theme.fontSizeMedium * 16, sutun.implicitWidth + Theme.spacingS * 2))
                height: sutun.implicitHeight + Theme.spacingS * 2
                // İmlecin sağ altında açılır; ekrana sığmazsa imlecin öbür yanına geçer.
                x: Math.max(bosluk, root.konum.x + width + bosluk <= panel.width ? root.konum.x : root.konum.x - width)
                y: Math.max(bosluk, root.konum.y + height + bosluk <= panel.height ? root.konum.y : root.konum.y - height)
                transformOrigin: Item.TopLeft
                color: Theme.withAlpha(Theme.surfaceContainer, Theme.popupTransparency)
                radius: Theme.cornerRadius
                border.color: BlurService.borderColor
                border.width: BlurService.borderWidth
                opacity: panel.aktif ? 1 : 0
                scale: panel.aktif || Theme.reduceMotion ? 1 : 0.96
                Behavior on opacity { NumberAnimation { duration: Theme.shortDuration; easing.type: Theme.emphasizedEasing } }
                Behavior on scale { NumberAnimation { duration: Theme.shortDuration; easing.type: Theme.emphasizedEasing } }

                ElevationShadow {
                    anchors.fill: parent
                    z: -1
                    level: Theme.elevationLevel2
                    targetRadius: parent.radius
                    targetColor: "transparent"
                    shadowEnabled: Theme.elevationEnabled
                }
                // Menü içi tıklamalar arkadaki kapatma alanına düşmesin.
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

                Item {
                    id: klavye
                    anchors.fill: parent
                    focus: true
                    Keys.onPressed: event => {
                        const n = root.eylemler.length;
                        if (event.key === Qt.Key_Escape) root.kapat();
                        else if (event.key === Qt.Key_Down) root.secili = (root.secili + 1) % n;
                        else if (event.key === Qt.Key_Up) root.secili = (root.secili - 1 + n) % n;
                        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.secili >= 0) root.uygula(root.eylemler[root.secili].ad);
                        else if (root.rakam(event) > 0) {
                            const no = root.rakam(event);
                            if (no <= root.alanSayisi && no !== root.alan)
                                root.uygula(event.modifiers & Qt.ShiftModifier ? "alana_gec" : "alana_tasi", no);
                        } else return;
                        event.accepted = true;
                    }
                }

                Column {
                    id: sutun
                    x: Theme.spacingS
                    y: Theme.spacingS
                    width: kutu.width - Theme.spacingS * 2
                    spacing: Theme.spacingXS

                    Row {
                        x: Theme.spacingS
                        width: parent.width - Theme.spacingS * 2
                        height: Theme.spacingXL + Theme.spacingS
                        spacing: Theme.spacingS
                        Image {
                            id: simge
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.iconSizeMedium
                            height: Theme.iconSizeMedium
                            sourceSize: Qt.size(Theme.iconSizeMedium * 2, Theme.iconSizeMedium * 2)
                            source: root.appId ? (Paths.getAppIcon(root.appId, root.entry) || "") : ""
                            visible: status === Image.Ready
                        }
                        DIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "window"
                            size: Theme.iconSizeMedium
                            color: Theme.surfaceText
                            visible: !simge.visible
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, Theme.fontSizeMedium * 22)
                            text: root.pencere?.title || root.entry?.name || root.appId || I18n.trFor("hyprDesktop", "Window")
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: Theme.outlineHeavy; visible: root.alanSayisi > 1 }
                    AlanSatiri { baslik: I18n.trFor("hyprDesktop", "Move to workspace"); eylem: "alana_tasi"; visible: root.alanSayisi > 1 }
                    AlanSatiri { baslik: I18n.trFor("hyprDesktop", "Move and switch"); eylem: "alana_gec"; visible: root.alanSayisi > 1 }
                    Rectangle { width: parent.width; height: 1; color: Theme.outlineHeavy }

                    Repeater {
                        model: root.eylemler
                        Rectangle {
                            id: satir
                            required property var modelData
                            required property int index
                            readonly property bool vurgu: fare.containsMouse || root.secili === index
                            width: sutun.width
                            implicitWidth: Theme.spacingS * 3 + Theme.iconSizeSmall + yazi.implicitWidth + Theme.spacingXL
                            height: Theme.iconSizeSmall + Theme.spacingM + Theme.spacingXXS
                            radius: Theme.cornerRadius
                            color: vurgu ? (modelData.tehlike ? Theme.errorPressed : BlurService.hoverColor(Theme.widgetBaseHoverColor)) : "transparent"
                            DIcon {
                                id: ikon
                                anchors { left: parent.left; leftMargin: Theme.spacingS; verticalCenter: parent.verticalCenter }
                                name: satir.modelData.simge
                                size: Theme.iconSizeSmall
                                color: satir.modelData.tehlike && satir.vurgu ? Theme.error : Theme.surfaceText
                                opacity: 0.8
                            }
                            StyledText {
                                id: yazi
                                anchors { left: ikon.right; leftMargin: Theme.spacingS; verticalCenter: parent.verticalCenter }
                                text: satir.modelData.yazi
                                font.pixelSize: Theme.fontSizeSmall
                                color: satir.modelData.tehlike && satir.vurgu ? Theme.error : Theme.surfaceText
                            }
                            DIcon {
                                anchors { right: parent.right; rightMargin: Theme.spacingS; verticalCenter: parent.verticalCenter }
                                name: "check"
                                size: Theme.iconSizeSmall
                                color: Theme.primary
                                visible: satir.modelData.isaret === true
                            }
                            DRipple { id: dalga; rippleColor: Theme.surfaceText; cornerRadius: Theme.cornerRadius }
                            MouseArea {
                                id: fare
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.secili = -1
                                onPressed: mouse => dalga.trigger(mouse.x, mouse.y)
                                onClicked: root.uygula(satir.modelData.ad)
                            }
                        }
                    }
                }
            }
        }
    }
}

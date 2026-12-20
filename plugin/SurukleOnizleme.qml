import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

Scope {
    id: root

    property bool etkin: true
    property string ekranAdi: ""
    property var hedef: null

    function olay(veri) {
        const p = veri.split(",");
        if (!etkin || p[0] === "gizle") {
            hedef = null;
            return ;
        }
        if (p[0] !== "goster" || p.length !== 8)
            return ;

        const n = p.slice(2).map(Number);
        if (!n.every(Number.isFinite) || n[2] <= 0 || n[3] <= 0)
            return ;

        ekranAdi = p[1];
        hedef = n;
    }

    onEtkinChanged: {
        if (!etkin)
            hedef = null;

    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: panel

            required property var modelData
            property bool acik: root.etkin && root.hedef !== null && modelData.name === root.ekranAdi

            function guncelle() {
                if (!acik)
                    return ;

                const n = root.hedef;
                if (kart.opacity === 0)
                    kutu.yerlestir(n[4] - screen.x, n[5] - screen.y, 0, 0, true);

                kutu.yerlestir(n[0] - screen.x, n[1] - screen.y, n[2], n[3], false);
            }

            screen: modelData
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "dms:masaustu-onizleme"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            visible: acik || kart.opacity > 0
            onAcikChanged: guncelle()

            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            Connections {
                function onHedefChanged() {
                    panel.guncelle();
                }

                target: root
            }

            SpringKutu {
                id: kutu

                Rectangle {
                    id: kart

                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Theme.cornerRadius
                    color: Theme.withAlpha(Theme.primary, 0.22)
                    border.color: Theme.primary
                    border.width: Theme.outlineWidthFocused
                    opacity: panel.acik ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }

                    }

                }

            }

            mask: Region {
            }

        }

    }

}

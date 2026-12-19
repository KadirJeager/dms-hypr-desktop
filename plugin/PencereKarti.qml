import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets

Item {
    id: root
    required property var pencere
    property bool yakala: true
    property bool alanGoster: false
    signal secildi()
    readonly property var veri: pencere?.lastIpcObject ?? null
    readonly property string appId: veri?.class ?? pencere?.wayland?.appId ?? ""
    readonly property var entry: DesktopEntries.heuristicLookup(Paths.moddedAppId(appId))
    readonly property real altYuk: Theme.fontSizeMedium * (alanGoster ? 4 : 3)
    ClippingRectangle {
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: Theme.spacingS }
        height: Math.max(0, root.height - root.altYuk - Theme.spacingS * 2)
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh
        ScreencopyView {
            id: yakalama
            anchors.centerIn: parent
            captureSource: root.yakala ? root.pencere?.wayland : null
            live: true
            constraintSize: Qt.size(parent.width, parent.height)
            width: implicitWidth
            height: implicitHeight
        }
        Image {
            anchors.centerIn: parent
            width: Theme.fontSizeMedium * 3
            height: width
            source: simge.source
            visible: !yakalama.hasContent && source.toString() !== ""
        }
        DIcon {
            anchors.centerIn: parent
            name: "window"
            size: Theme.fontSizeMedium * 3
            color: Theme.surfaceText
            visible: !yakalama.hasContent && (simge.source.toString() === "" || simge.status === Image.Error)
        }
    }
    Image {
        id: simge
        x: Theme.spacingM
        y: root.height - root.altYuk
        width: Theme.fontSizeMedium * 1.75
        height: width
        source: Paths.getAppIcon(root.appId, root.entry) || Quickshell.iconPath("application-x-executable", true)
    }
    DIcon {
        x: simge.x; y: simge.y
        name: "window"
        size: simge.width
        color: Theme.surfaceText
        visible: simge.source.toString() === "" || simge.status === Image.Error
    }
    Text {
        anchors { left: simge.right; right: parent.right; verticalCenter: simge.verticalCenter; margins: Theme.spacingS }
        text: root.pencere?.title ?? root.veri?.title ?? root.appId
        color: Theme.surfaceText
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeMedium
        elide: Text.ElideRight
    }
    Text {
        x: Theme.spacingM
        y: root.height - Theme.fontSizeMedium * 1.5
        width: parent.width - 2 * x
        visible: root.alanGoster
        text: root.pencere?.workspace?.name === "special:gizli" ? I18n.trFor("hyprDesktop", "Minimized") : I18n.trFor("hyprDesktop", "Workspace %1").arg(root.pencere?.workspace?.name ?? "")
        color: Theme.surfaceVariantText
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeSmall
        elide: Text.ElideRight
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.secildi()
    }
}

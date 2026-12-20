import QtQuick
import Quickshell
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    layerNamespacePlugin: "hypr-desktop"

    readonly property var service: pluginService?.pluginDaemonInstances[pluginId] ?? null
    readonly property string iconName: pluginData.iconName || "desktop_windows"
    readonly property bool useSecondaryColor: pluginData.useSecondaryColor ?? true
    readonly property string rightClickAction: pluginData.rightClickAction || "overview"
    readonly property color iconColor: useSecondaryColor ? Theme.secondary : Theme.widgetIconColor

    pillClickAction: () => root.triggerShowDesktop()
    pillRightClickAction: () => root.triggerRightClick()

    function triggerShowDesktop() {
        if (service && typeof service.showDesktop === "function") {
            service.showDesktop();
            return;
        }
        Quickshell.execDetached(["hyprctl", "eval", "Masaustu.masaustu()"]);
    }

    function triggerRightClick() {
        switch (rightClickAction) {
        case "none":
            return;
        case "workspaceWindows":
            if (service)
                service.openOverview("alan");
            else
                Quickshell.execDetached(["dms", "ipc", "call", "hyprDesktop", "genelGorunum", "alan"]);
            return;
        case "allWindows":
            if (service)
                service.openOverview("tumu");
            else
                Quickshell.execDetached(["dms", "ipc", "call", "hyprDesktop", "genelGorunum", "tumu"]);
            return;
        default:
            Quickshell.execDetached(["dms", "ipc", "call", "hypr", "toggleOverview"]);
        }
    }

    horizontalBarPill: Component {
        Item {
            implicitWidth: root.widgetThickness
            implicitHeight: root.widgetThickness

            DIcon {
                anchors.centerIn: parent
                name: root.iconName
                size: Math.max(Theme.iconSizeSmall, root.widgetThickness - Theme.spacingS)
                color: root.iconColor
            }
        }
    }

    verticalBarPill: Component {
        Item {
            implicitWidth: root.widgetThickness
            implicitHeight: root.widgetThickness

            DIcon {
                anchors.centerIn: parent
                name: root.iconName
                size: Math.max(Theme.iconSizeSmall, root.widgetThickness - Theme.spacingS)
                color: root.iconColor
            }
        }
    }
}

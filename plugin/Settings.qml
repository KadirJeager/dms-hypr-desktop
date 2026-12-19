pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import qs.Modules.Settings.Widgets

PluginSettings {
    id: root

    pluginId: "hyprDesktop"

    property int rev: 0
    readonly property var service: pluginService?.pluginDaemonInstances["hyprDesktop"] ?? null
    readonly property var statusObj: service?.statusObj ?? ({})
    readonly property bool busy: service?.busy ?? false
    readonly property string installCmd: service?.installCmd ?? "curl -fsSL https://raw.githubusercontent.com/KadirJeager/dms-hypr-desktop/main/setup.sh | bash -s -- --install"

    readonly property var rightClickOptions: [
        { "label": I18n.trFor("hyprDesktop", "Workspaces overview"), "value": "overview" },
        { "label": I18n.trFor("hyprDesktop", "Current workspace windows"), "value": "workspaceWindows" },
        { "label": I18n.trFor("hyprDesktop", "All windows"), "value": "allWindows" },
        { "label": I18n.trFor("hyprDesktop", "Do nothing"), "value": "none" }
    ]

    function value(key, fallback) {
        rev;
        return loadValue(key, fallback);
    }

    function save(key, v) {
        saveValue(key, v);
        rev++;
    }

    function optionLabel(list, v) {
        return (list.find(o => o.value === v) ?? list[0]).label;
    }

    function optionValue(list, lbl) {
        return (list.find(o => o.label === lbl) ?? list[0]).value;
    }

    Component.onCompleted: {
        if (service)
            service.refreshStatus();
    }

    Column {
        width: parent.width
        spacing: 0

        SettingsSectionLabel {
            text: I18n.trFor("hyprDesktop", "Hyprland Backend Setup")
        }

        SettingsGroup {
            SettingsRow {
                iconName: root.statusObj.luaInstalled ? "check_circle" : "warning"
                iconColor: root.statusObj.luaInstalled ? Theme.primary : Theme.warning
                title: I18n.trFor("hyprDesktop", "Lua bridge (masaustu.lua)")
                subtitle: root.statusObj.luaInstalled
                    ? (root.statusObj.hyprlandRequired
                        ? I18n.trFor("hyprDesktop", "Installed and loaded in hyprland.lua")
                        : I18n.trFor("hyprDesktop", "File linked, add require(\"masaustu\") to hyprland.lua"))
                    : I18n.trFor("hyprDesktop", "Required for snapping, linked resize, Alt+Tab, overview and window menu")
            }

            SettingsRow {
                iconName: (root.statusObj.masaustuLoaded && root.statusObj.cubukLoaded) ? "check_circle" : "info"
                iconColor: (root.statusObj.masaustuLoaded && root.statusObj.cubukLoaded) ? Theme.primary : Theme.surfaceVariantText
                title: I18n.trFor("hyprDesktop", "hyprpm C++ plugins (masaustu & masaustu-cubuk)")
                subtitle: {
                    const m = root.statusObj.masaustuLoaded ? I18n.trFor("hyprDesktop", "loaded") : I18n.trFor("hyprDesktop", "not loaded");
                    const c = root.statusObj.cubukLoaded ? I18n.trFor("hyprDesktop", "loaded") : I18n.trFor("hyprDesktop", "not loaded");
                    return "masaustu: " + m + "  •  masaustu-cubuk: " + c;
                }
            }

            SettingsRow {
                iconName: root.statusObj.keybindsApplied ? "check_circle" : "keyboard"
                iconColor: root.statusObj.keybindsApplied ? Theme.primary : Theme.surfaceVariantText
                title: I18n.trFor("hyprDesktop", "Keybindings")
                subtitle: root.statusObj.keybindsApplied
                    ? I18n.trFor("hyprDesktop", "Hypr Desktop shortcuts are configured in DMS")
                    : I18n.trFor("hyprDesktop", "Apply recommended snapping, Alt+Tab, overview and window menu shortcuts")
            }

            SettingsRow {
                iconName: "terminal"
                title: I18n.trFor("hyprDesktop", "Install / manage backend")
                subtitle: I18n.trFor("hyprDesktop", "Runs setup.sh (clones repo, builds hyprpm plugins, links masaustu.lua, syncs titlebar colors)")

                body: Column {
                    width: parent.width
                    spacing: Theme.spacingS

                    Flow {
                        width: parent.width
                        spacing: Theme.spacingS

                        DButton {
                            buttonHeight: Theme.buttonHeightXS
                            iconName: "download"
                            enabled: !root.busy && !!root.service
                            text: root.busy ? I18n.trFor("hyprDesktop", "Working...") : I18n.trFor("hyprDesktop", "Install / Update Backend")
                            onClicked: root.service.runSetup("install")
                        }

                        DButton {
                            buttonHeight: Theme.buttonHeightXS
                            iconName: "keyboard"
                            enabled: !root.busy && !!root.service
                            text: I18n.trFor("hyprDesktop", "Apply Keybinds")
                            backgroundColor: Theme.secondaryContainer
                            textColor: Theme.onSecondaryContainer
                            onClicked: root.service.runSetup("keybinds")
                        }

                        DButton {
                            buttonHeight: Theme.buttonHeightXS
                            iconName: "content_copy"
                            text: I18n.trFor("hyprDesktop", "Copy Install Command")
                            backgroundColor: Theme.secondaryContainer
                            textColor: Theme.onSecondaryContainer
                            onClicked: Quickshell.execDetached(["dms", "cl", "copy", root.installCmd])
                        }

                        DButton {
                            buttonHeight: Theme.buttonHeightXS
                            iconName: "refresh"
                            enabled: !!root.service
                            text: I18n.trFor("hyprDesktop", "Refresh")
                            backgroundColor: Theme.surfaceContainerHigh
                            textColor: Theme.surfaceText
                            onClicked: root.service.refreshStatus()
                        }

                        DButton {
                            buttonHeight: Theme.buttonHeightXS
                            iconName: "delete"
                            enabled: !root.busy && !!root.service
                            text: I18n.trFor("hyprDesktop", "Uninstall")
                            backgroundColor: Theme.errorContainer
                            textColor: Theme.onErrorContainer
                            onClicked: root.service.runSetup("uninstall")
                        }
                    }

                    StyledText {
                        width: parent.width
                        visible: (root.service?.lastLog ?? "") !== ""
                        text: root.service?.lastLog ?? ""
                        wrapMode: Text.WordWrap
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                    }
                }
            }
        }

        SettingsSectionLabel {
            text: I18n.trFor("hyprDesktop", "Show Desktop Button")
        }

        SettingsGroup {
            SettingsTextFieldRow {
                iconName: "widgets"
                text: I18n.trFor("hyprDesktop", "Icon name")
                value: root.value("iconName", "desktop_windows")
                onEditingFinished: value => root.save("iconName", value.trim() || "desktop_windows")
            }

            SettingsToggleRow {
                iconName: "palette"
                text: I18n.trFor("hyprDesktop", "Tint icon with secondary theme color")
                checked: root.value("useSecondaryColor", true)
                onToggled: checked => root.save("useSecondaryColor", checked)
            }

            SettingsDropdownRow {
                iconName: "mouse"
                text: I18n.trFor("hyprDesktop", "Right-click action")
                options: root.rightClickOptions.map(o => o.label)
                currentValue: root.optionLabel(root.rightClickOptions, root.value("rightClickAction", "overview"))
                onValueChanged: value => root.save("rightClickAction", root.optionValue(root.rightClickOptions, value))
            }
        }

        SettingsSectionLabel {
            text: I18n.trFor("hyprDesktop", "Keybindings Reference")
        }

        SettingsGroup {
            SettingsRow {
                iconName: "window"
                title: "Super + Arrows / Numpad (1-9)"
                subtitle: I18n.trFor("hyprDesktop", "Snap to halves and quarters (Numpad 5, Super+M or Super+PgUp maximizes/restores)")
            }

            SettingsRow {
                iconName: "desktop_windows"
                title: "Super + D"
                subtitle: I18n.trFor("hyprDesktop", "Show / restore desktop on current workspace")
            }

            SettingsRow {
                iconName: "swap_horiz"
                title: "Alt + Tab  •  Ctrl + F8 / F9 / F10  •  Super + W"
                subtitle: I18n.trFor("hyprDesktop", "Live MRU switcher and workspace/all-windows overview")
            }

            SettingsRow {
                iconName: "menu"
                title: "Alt + F3  •  Super + PgDn  •  Super + Wheel"
                subtitle: I18n.trFor("hyprDesktop", "Window menu, minimize window, opacity and zoom")
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root
    implicitWidth: gridLayout.implicitWidth
    implicitHeight: gridLayout.implicitHeight
    property bool vertical: false
    property bool invertSide: false
    property bool trayOverflowOpen: false
    property bool showOverflowMenu: true
    property var activeMenu: null

    property list<var> pinnedItems: TrayService.pinnedItems
    property list<var> unpinnedItems: TrayService.unpinnedItems
    onUnpinnedItemsChanged: {
        if (unpinnedItems.length == 0) root.closeOverflowMenu();
    }

    function grabFocus() {
        focusGrab.active = true;
    }

    function setExtraWindowAndGrabFocus(window) {
        if (root.activeMenu && root.activeMenu !== window) {
            if (typeof root.activeMenu.close === "function")
                root.activeMenu.close();
            root.activeMenu = null;
        }
        root.activeMenu = window;
        root.grabFocus();
    }

    function releaseFocus() {
        focusGrab.active = false;
    }

    function closeOverflowMenu() {
        focusGrab.active = false;
    }

    onTrayOverflowOpenChanged: {
        if (root.trayOverflowOpen) {
            root.grabFocus();
        }
    }

    HyprlandFocusGrab {
        id: focusGrab
        active: false
        windows: [trayOverflowLayout.QsWindow?.window, root.activeMenu]
        onCleared: {
            root.trayOverflowOpen = false;
            if (root.activeMenu) {
                root.activeMenu.close();
                root.activeMenu = null;
            }
        }
    }

    GridLayout {
        id: gridLayout
        columns: root.vertical ? 1 : -1
        anchors.fill: parent
        rowSpacing: 8
        columnSpacing: 8

        RippleButton {
            id: trayOverflowButton
            visible: root.showOverflowMenu && root.unpinnedItems.length > 0
            toggled: root.trayOverflowOpen
            property bool containsMouse: hovered

            downAction: () => root.trayOverflowOpen = !root.trayOverflowOpen

            Layout.fillHeight: !root.vertical
            Layout.fillWidth: root.vertical
            background.implicitWidth: 28
            background.implicitHeight: 28
            background.anchors.centerIn: this
            buttonRadius: Appearance.rounding.full
            rippleEnabled: false
            colBackground: "transparent"
            colBackgroundHover: "transparent"
            colBackgroundToggled: "transparent"
            colBackgroundToggledHover: "transparent"

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                iconSize: 20
                text: "expand_more"
                horizontalAlignment: Text.AlignHCenter
                color: root.trayOverflowOpen ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                rotation: (root.trayOverflowOpen ? 180 : 0) - (90 * root.vertical) + (180 * root.invertSide)
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            StyledPopup {
                id: overflowPopup
                hoverTarget: trayOverflowButton
                active: root.trayOverflowOpen && root.unpinnedItems.length > 0
                contentMargin: 8

                GridLayout {
                    id: trayOverflowLayout
                    anchors.centerIn: parent
                    columns: root.unpinnedItems.length <= 4 ? Math.max(1, root.unpinnedItems.length) : Math.ceil(Math.sqrt(root.unpinnedItems.length))
                    columnSpacing: 4
                    rowSpacing: 4

                    Repeater {
                        model: root.unpinnedItems

                        delegate: Rectangle {
                            id: overflowTile
                            required property SystemTrayItem modelData
                            implicitWidth: 34
                            implicitHeight: 34
                            radius: Appearance.rounding.small
                            color: tileItem.containsMouse ? Appearance.colors.colLayer3Hover : Appearance.m3colors.m3surfaceContainerHigh

                            Behavior on color {
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }

                            SysTrayItem {
                                id: tileItem
                                anchors.centerIn: parent
                                item: overflowTile.modelData
                                inOverflow: true
                                onMenuClosed: root.releaseFocus();
                                onMenuOpened: (qsWindow) => root.setExtraWindowAndGrabFocus(qsWindow);
                            }
                        }
                    }
                }
            }
        }

        Repeater {
            model: ScriptModel {
                values: root.pinnedItems
            }

            delegate: SysTrayItem {
                required property SystemTrayItem modelData
                item: modelData
                Layout.fillHeight: !root.vertical
                Layout.fillWidth: root.vertical
                onMenuClosed: root.releaseFocus();
                onMenuOpened: (qsWindow) => {
                    root.setExtraWindowAndGrabFocus(qsWindow);
                }
            }
        }
    }
}

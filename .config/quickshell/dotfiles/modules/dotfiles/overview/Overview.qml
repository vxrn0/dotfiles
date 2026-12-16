import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Qt.labs.synchronizer
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false
    property string pendingSearchText: ""
    property bool keepOpen: false

    Timer {
        id: unloadTimer
        interval: Appearance.animation.elementMoveFast.duration + 40
        repeat: false
        onTriggered: {
            overviewScope.keepOpen = false;
            Cliphist.clearPreparedCache();
            Qt.callLater(gc);
        }
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) {
                unloadTimer.stop();
                overviewScope.keepOpen = true;
                FileSearch.refreshIfStale();
            } else {
                overviewScope.dontAutoCancelSearch = false;
                GlobalFocusGrab.dismiss();
                unloadTimer.restart();
            }
        }
    }

    Loader {
        id: overviewLoader
        active: GlobalStates.overviewOpen || overviewScope.keepOpen

        sourceComponent: PanelWindow {
            id: panelWindow
            property string searchingText: ""
            readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
            property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)
            property bool revealed: false
            readonly property bool shown: revealed && GlobalStates.overviewOpen
            visible: overviewLoader.active

            Timer {
                id: revealTimer
                interval: 0
                running: true
                onTriggered: {
                    if (GlobalStates.overviewOpen)
                        panelWindow.revealed = true;
                }
            }

            WlrLayershell.namespace: "quickshell:overview"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: GlobalStates.overviewOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            color: "transparent"

            mask: Region {
                item: GlobalStates.overviewOpen ? columnLayout : null
            }

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            Component.onCompleted: {
                if (overviewScope.pendingSearchText !== "") {
                    panelWindow.setSearchingText(overviewScope.pendingSearchText);
                    overviewScope.pendingSearchText = "";
                } else if (!overviewScope.dontAutoCancelSearch) {
                    searchWidget.cancelSearch();
                }
                if (GlobalStates.overviewOpen) {
                    GlobalFocusGrab.addDismissable(panelWindow);
                }
            }

            Connections {
                target: GlobalStates
                function onOverviewOpenChanged() {
                    if (!GlobalStates.overviewOpen) {
                        searchWidget.disableExpandAnimation();
                    } else {
                        if (overviewScope.pendingSearchText !== "") {
                            panelWindow.setSearchingText(overviewScope.pendingSearchText);
                            overviewScope.pendingSearchText = "";
                        } else if (!overviewScope.dontAutoCancelSearch) {
                            searchWidget.cancelSearch();
                        }
                        GlobalFocusGrab.addDismissable(panelWindow);
                    }
                }
            }

            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    GlobalStates.overviewOpen = false;
                }
            }
            implicitWidth: columnLayout.implicitWidth
            implicitHeight: columnLayout.implicitHeight

            function setSearchingText(text) {
                searchWidget.setSearchingText(text);
                searchWidget.focusFirstItem();
            }

            Column {
                id: columnLayout
                opacity: panelWindow.shown ? 1 : 0
                scale: panelWindow.shown ? 1 : 0.96
                transformOrigin: Item.Top
                Behavior on opacity {
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }
                Behavior on scale {
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    top: parent.top
                }
                spacing: -8

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        GlobalStates.overviewOpen = false;
                    }
                }

                SearchWidget {
                    id: searchWidget
                    anchors.horizontalCenter: parent.horizontalCenter
                    Synchronizer on searchingText {
                        property alias source: panelWindow.searchingText
                    }
                }
            }
        }
    }

    function toggleClipboard() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        LauncherSearch.query = "";
        const prefix = Config.options.search.prefix.clipboard;
        if (overviewLoader.item) {
            overviewLoader.item.setSearchingText(prefix);
        } else {
            overviewScope.pendingSearchText = prefix;
        }
        GlobalStates.overviewOpen = true;
    }

    IpcHandler {
        target: "search"

        function toggle() {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function close() {
            GlobalStates.overviewOpen = false;
        }
        function open() {
            GlobalStates.overviewOpen = true;
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "searchToggle"
        description: "Toggles search on press"

        onPressed: {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release. " + "This is necessary because GlobalShortcut.onReleased in quickshell triggers whether or not you press something else while holding the key. " + "To make sure this works consistently, use binditn = MODKEYS, catchall in an automatically triggered submap that includes everything."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query on overview widget"

        onPressed: {
            overviewScope.toggleClipboard();
        }
    }

}

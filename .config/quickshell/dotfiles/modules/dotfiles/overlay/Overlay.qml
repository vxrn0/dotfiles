import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    property Component regionComponent: Component {
        Region {}
    }
    
    property bool keepOpen: false

    Timer {
        id: closingTimer
        interval: Appearance.animation.elementMoveFast.duration
        onTriggered: root.keepOpen = false
    }

    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            if (GlobalStates.overlayOpen) {
                closingTimer.stop();
                root.keepOpen = false;
            } else {
                root.keepOpen = true;
                closingTimer.restart();
            }
        }
    }

    Loader {
        id: overlayLoader
        active: GlobalStates.overlayOpen || OverlayContext.hasPinnedWidgets || root.keepOpen
        sourceComponent: PanelWindow {
            id: overlayWindow
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:overlay"
            WlrLayershell.layer: WlrLayer.Overlay
            // Use OnDemand for pinned widgets to allow focus switching with mouse clicks
            WlrLayershell.keyboardFocus: GlobalStates.overlayOpen ? WlrKeyboardFocus.Exclusive : (OverlayContext.clickableWidgets.length > 0 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)
            visible: true
            color: "transparent"

            mask: Region {
                id: overlayMaskRegion
                item: GlobalStates.overlayOpen ? overlayContent : null
                regions: overlayWindow.maskRegions
            }

            // Regions were created anew on every re-evaluation of clickableWidgets and
            // the old ones were never destroyed, leaking for the window's lifetime.
            property list<Region> maskRegions: []
            function rebuildMaskRegions() {
                maskRegions.forEach((region) => region.destroy());
                maskRegions = OverlayContext.clickableWidgets.map((widget) =>
                    regionComponent.createObject(overlayMaskRegion, { item: widget }));
            }
            Component.onCompleted: rebuildMaskRegions()
            Connections {
                target: OverlayContext
                function onClickableWidgetsChanged() { overlayWindow.rebuildMaskRegions(); }
            }

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            HyprlandFocusGrab {
                id: grab
                windows: [overlayWindow]
                active: false
                onCleared: () => {
                    if (!active) GlobalStates.overlayOpen = false;
                }
            }

            Connections {
                target: GlobalStates
                function onOverlayOpenChanged() {
                    if (GlobalStates.overlayOpen) {
                        delayedGrabTimer.restart();
                    } else {
                        delayedGrabTimer.stop();
                        grab.active = false;
                    }
                }
            }

            Timer {
                id: delayedGrabTimer
                interval: Appearance.animation.elementMoveFast.duration
                onTriggered: {
                    grab.active = GlobalStates.overlayOpen;
                }
            }

            OverlayContent {
                id: overlayContent
                anchors.fill: parent
            }
        }
    }

    IpcHandler {
        target: "overlay"

        function toggle(): void {
            GlobalStates.overlayOpen = !GlobalStates.overlayOpen;
        }
    }

    GlobalShortcut {
        name: "overlayToggle"
        description: "Toggles overlay on press"

        onPressed: {
            GlobalStates.overlayOpen = !GlobalStates.overlayOpen;
        }
    }
}

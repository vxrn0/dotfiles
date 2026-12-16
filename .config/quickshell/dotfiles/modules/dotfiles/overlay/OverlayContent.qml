import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas

Item {
    id: root
    focus: true
    readonly property bool usePasswordChars: !PolkitService.flow?.responseVisible ?? true

    Keys.onPressed: (event) => { // Esc to close
        if (event.key === Qt.Key_Escape) {
            GlobalStates.overlayOpen = false;
        }
    }

    property bool ready: false
    property real initScale: Config.options.overlay.openingZoomAnimation ? 1.08 : 1.000001
    scale: (ready && (GlobalStates.overlayOpen || OverlayContext.hasPinnedWidgets)) ? 1 : initScale
    opacity: (ready && (GlobalStates.overlayOpen || OverlayContext.hasPinnedWidgets)) ? 1 : 0
    Component.onCompleted: ready = true
    Behavior on scale {
        animation: (GlobalStates.overlayOpen
            ? Appearance.animation.elementMoveEnter
            : Appearance.animation.elementMoveFast).numberAnimation.createObject(this)
    }
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        color: Appearance.colors.colScrim
        visible: Config.options.overlay.darkenScreen && opacity > 0
        opacity: GlobalStates.overlayOpen ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    WidgetCanvas {
        anchors.fill: parent
        onClicked: GlobalStates.overlayOpen = false

        OverlayTaskbar {
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
                topMargin: 50
            }
        }

        Repeater {
            model: ScriptModel {
                values: Persistent.states.overlay.open
                    .map(identifier => OverlayContext.availableWidgets.find(w => w.identifier === identifier))
                    // A saved id can outlive the widget it names; the delegate throws on undefined.
                    .filter(w => w !== undefined)
                objectProp: "identifier"
            }
            delegate: OverlayWidgetDelegateChooser {
                
            }
        }
    }
}

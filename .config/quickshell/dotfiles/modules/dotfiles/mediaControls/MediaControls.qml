pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property var realPlayers: MprisController.players
    readonly property var meaningfulPlayers: filterDuplicatePlayers(realPlayers)
    readonly property real widgetWidth: Appearance.sizes.mediaControlsWidth
    readonly property real widgetHeight: Appearance.sizes.mediaControlsHeight
    property real popupRounding: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1

    function filterDuplicatePlayers(players) {
        let filtered = [];
        let used = new Set();

        for (let i = 0; i < players.length; ++i) {
            if (used.has(i))
                continue;
            let p1 = players[i];
            if (!p1.isPlaying && !p1.trackTitle)
                continue;
            let group = [i];

            // Find duplicates by trackTitle prefix or matching position/length
            for (let j = i + 1; j < players.length; ++j) {
                let p2 = players[j];
                if (!p2.isPlaying && !p2.trackTitle)
                    continue;
                const titleMatch = p1.trackTitle && p2.trackTitle && (p1.trackTitle.includes(p2.trackTitle) || p2.trackTitle.includes(p1.trackTitle));
                const posLenMatch = (p1.length > 0 || p2.length > 0) && Math.abs(p1.position - p2.position) <= 2 && Math.abs(p1.length - p2.length) <= 2;
                if (titleMatch || posLenMatch) {
                    group.push(j);
                }
            }

            // Pick the one with non-empty trackArtUrl, then a playing one, or fallback to the first
            let chosenIdx = group.find(idx => players[idx].trackArtUrl && players[idx].trackArtUrl.length > 0);
            if (chosenIdx === undefined)
                chosenIdx = group.find(idx => players[idx].isPlaying);
            if (chosenIdx === undefined)
                chosenIdx = group[0];

            filtered.push(players[chosenIdx]);
            group.forEach(idx => used.add(idx));
        }
        return filtered;
    }

    // Hyprland clears its focus grab on its own a few seconds after it is taken, which
    // closed this panel at random. A transparent full-screen surface under the card
    // dismisses on any outside click instead.
    PanelWindow {
        id: dismissLayer
        visible: GlobalStates.mediaControlsOpen
        screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
            ?? Quickshell.screens[0] ?? null
        WlrLayershell.namespace: "quickshell:mediaControlsDismiss"
        // Below the card layer, or the catcher would swallow the transport buttons.
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        MouseArea {
            anchors.fill: parent
            onClicked: GlobalStates.mediaControlsOpen = false
        }
    }

    Loader {
        id: mediaControlsLoader
        active: GlobalStates.mediaControlsOpen
        onActiveChanged: {
            if (!mediaControlsLoader.active) {
                if (root.realPlayers.length === 0)
                    GlobalStates.mediaControlsOpen = false;
                Qt.callLater(gc);
            }
        }

        sourceComponent: PanelWindow {
            id: panelWindow
            visible: true

            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            implicitWidth: root.widgetWidth
            implicitHeight: playerColumnLayout.implicitHeight
            color: "transparent"
            WlrLayershell.namespace: "quickshell:mediaControls"
            // The shared focus grab clears itself immediately unless the surface accepts
            // keyboard focus; the right sidebar does the same.
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

            anchors {
                // Our bar only supports the top position.
                top: true
                left: true
            }
            margins {
                top: Appearance.sizes.barHeight
                // Centered under the bar's media capsule, clamped to the screen.
                left: {
                    const centerX = GlobalStates.mediaControlsAnchorX >= 0
                        ? GlobalStates.mediaControlsAnchorX
                        : panelWindow.screen.width / 2;
                    return Math.max(Appearance.sizes.hyprlandGapsOut, Math.min(
                        panelWindow.screen.width - root.widgetWidth - Appearance.sizes.hyprlandGapsOut,
                        centerX - root.widgetWidth / 2
                    ));
                }
            }

            mask: Region {
                item: playerColumnLayout
            }

            Component.onCompleted: {
                focusScope.forceActiveFocus();
            }
            // Keyboard focus follows the open state so Esc reaches the card.
            Connections {
                target: GlobalStates
                function onMediaControlsOpenChanged() {
                    if (GlobalStates.mediaControlsOpen)
                        Qt.callLater(() => focusScope.forceActiveFocus());
                }
            }

            // Hyprland clears the focus grab unless the surface really holds keyboard
            // focus; the right sidebar binds focus the same way.
            FocusScope {
                id: focusScope
                anchors.fill: parent
                focus: GlobalStates.mediaControlsOpen

                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Escape) {
                        GlobalStates.mediaControlsOpen = false;
                        event.accepted = true;
                    }
                }

            ColumnLayout {
                id: playerColumnLayout
                anchors.fill: parent
                spacing: -Appearance.sizes.elevationMargin // Shadow overlap okay

                Repeater {
                    model: ScriptModel {
                        values: root.meaningfulPlayers
                    }
                    delegate: PlayerControl {
                        required property MprisPlayer modelData
                        player: modelData
                        implicitWidth: root.widgetWidth
                        implicitHeight: root.widgetHeight
                        radius: root.popupRounding
                    }
                }

                Item {
                    // No player placeholder
                    Layout.alignment: Qt.AlignHCenter
                    Layout.leftMargin: Appearance.sizes.hyprlandGapsOut
                    Layout.rightMargin: Appearance.sizes.hyprlandGapsOut
                    visible: root.meaningfulPlayers.length === 0
                    implicitWidth: placeholderBackground.implicitWidth + Appearance.sizes.elevationMargin
                    implicitHeight: placeholderBackground.implicitHeight + Appearance.sizes.elevationMargin

                    StyledRectangularShadow {
                        target: placeholderBackground
                    }

                    Rectangle {
                        id: placeholderBackground
                        anchors.centerIn: parent
                        color: Appearance.colors.colBackgroundSurfaceContainer
                        radius: Appearance.rounding.normal
                        property real padding: 20
                        implicitWidth: placeholderLayout.implicitWidth + padding * 2
                        implicitHeight: placeholderLayout.implicitHeight + padding * 2

                        ColumnLayout {
                            id: placeholderLayout
                            anchors.centerIn: parent

                            StyledText {
                                text: Translation.tr("No active player")
                                font.pixelSize: Appearance.font.pixelSize.large
                            }
                            StyledText {
                                color: Appearance.colors.colSubtext
                                text: Translation.tr("Make sure your player has MPRIS support\nor try turning off duplicate player filtering")
                                font.pixelSize: Appearance.font.pixelSize.small
                            }
                        }
                    }
                }
            }
            }
        }
    }

    IpcHandler {
        target: "mediaControls"

        function toggle(): void {
            GlobalStates.mediaControlsOpen = !GlobalStates.mediaControlsOpen;
            if (GlobalStates.mediaControlsOpen)
                Notifications.timeoutAll();
        }

        function close(): void {
            GlobalStates.mediaControlsOpen = false;
        }

        function open(): void {
            GlobalStates.mediaControlsOpen = true;
            Notifications.timeoutAll();
        }
    }

    GlobalShortcut {
        name: "mediaControlsToggle"
        description: "Toggles media controls on press"

        onPressed: {
            GlobalStates.mediaControlsOpen = !GlobalStates.mediaControlsOpen;
        }
    }
    GlobalShortcut {
        name: "mediaControlsOpen"
        description: "Opens media controls on press"

        onPressed: {
            GlobalStates.mediaControlsOpen = true;
        }
    }
    GlobalShortcut {
        name: "mediaControlsClose"
        description: "Closes media controls on press"

        onPressed: {
            GlobalStates.mediaControlsOpen = false;
        }
    }
}

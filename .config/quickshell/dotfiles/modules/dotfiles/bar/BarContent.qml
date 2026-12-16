import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models.hyprland
import qs.modules.common.widgets

Item { // Bar content region
    id: root

    property var screen: root.QsWindow.window?.screen
    // The media item only exists while a player is present
    readonly property bool hasMedia: MprisController.activePlayer != null
    property real useShortenedForm: (Appearance.sizes.barHellaShortenScreenWidthThreshold >= screen?.width) ? 2 : (Appearance.sizes.barShortenScreenWidthThreshold >= screen?.width) ? 1 : 0

    HyprlandConfigOption {
        id: gameModeAnimationsOpt
        key: "animations:enabled"
    }
    readonly property bool gameMode: gameModeAnimationsOpt.value === false

    // Background shadow
    Loader {
        active: Config.options.bar.showBackground
        anchors.fill: barBackground
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined // The loader's anchors act on this, and this should not have any anchor
            target: barBackground
        }
    }
    // Background
    Rectangle {
        id: barBackground
        anchors {
            fill: parent
            margins: root.gameMode ? 0 : Appearance.sizes.hyprlandGapsOut
        }
        color: Config.options.bar.showBackground ? Appearance.colors.colLayer0 : "transparent"
        radius: root.gameMode ? 0 : Appearance.rounding.windowRounding
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
    }

    RowLayout { // Left: clock and running agents, separate pills
        id: leftSectionRowLayout
        anchors {
            top: parent.top
            bottom: parent.bottom
            left: parent.left
            right: middleSection.left
        }
        spacing: 4

        BarGroup {
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: 10

            ClockWidget {
                showDate: false
                Layout.alignment: Qt.AlignVCenter
            }
        }

        BarGroup { // Pixel-style media capsule: art, title, artist, transport
            Layout.alignment: Qt.AlignVCenter
            visible: root.hasMedia

            Media {
                Layout.alignment: Qt.AlignVCenter
            }
        }

        BarGroup { // Running agent CLIs, one pill, absent when none run
            Layout.alignment: Qt.AlignVCenter
            visible: harnessIcons.anyRunning

            HarnessIcons {
                id: harnessIcons
                Layout.alignment: Qt.AlignVCenter
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
        }
    }

    Row { // Centre: workspaces only
        id: middleSection
        anchors {
            top: parent.top
            bottom: parent.bottom
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 4

        Workspaces { // The workspace scroll bar is its own capsule, not nested in a pill
            id: workspacesWidget
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    RowLayout { // Right: system pill, tray pill, status pill
        id: rightSectionRowLayout
        anchors {
            top: parent.top
            bottom: parent.bottom
            left: middleSection.right
            right: parent.right
        }
        spacing: 4
        layoutDirection: Qt.RightToLeft

        BarGroup { // Sidebar toggle with indicators
            Layout.alignment: Qt.AlignVCenter
            Layout.rightMargin: 10

            RippleButton {
                id: rightSidebarButton

                Layout.alignment: Qt.AlignVCenter
                implicitWidth: indicatorsRowLayout.implicitWidth + 8
                implicitHeight: 28

                buttonRadius: Appearance.rounding.full
                // No fill and no ripple: the click wave would read as a lit-up background
                rippleEnabled: false
                colBackground: "transparent"
                colBackgroundHover: "transparent"
                colRipple: Appearance.colors.colLayer1Active
                colBackgroundToggled: "transparent"
                colBackgroundToggledHover: "transparent"
                colRippleToggled: Appearance.colors.colLayer1Active
                toggled: GlobalStates.sidebarRightOpen
                // Same hover rule as BarItem: the glyph goes primary, the pill never lights up
                property color colText: (toggled || hovered) ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1

                Behavior on colText {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                onPressed: {
                    GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                }

                RowLayout {
                    id: indicatorsRowLayout
                    anchors.centerIn: parent
                    spacing: 10

                    MaterialSymbol {
                        text: (Audio.sink?.audio?.muted ?? false) ? "volume_off" : "volume_up"
                        iconSize: 20
                        color: rightSidebarButton.colText
                    }
                    Revealer {
                        reveal: Audio.source?.audio?.muted ?? false
                        Layout.fillHeight: true
                        MaterialSymbol {
                            text: "mic_off"
                            iconSize: 20
                            color: rightSidebarButton.colText
                        }
                    }
                    Revealer {
                        reveal: Notifications.silent || Notifications.unread > 0
                        Layout.fillHeight: true
                        implicitHeight: reveal ? notificationUnreadCount.implicitHeight : 0
                        implicitWidth: reveal ? notificationUnreadCount.implicitWidth : 0
                        NotificationUnreadCount {
                            id: notificationUnreadCount
                            iconColor: rightSidebarButton.colText
                        }
                    }
                    MaterialSymbol {
                        text: Network.materialSymbol
                        iconSize: 20
                        color: rightSidebarButton.colText
                    }
                    MaterialSymbol {
                        // Android shows a bluetooth icon only while the adapter is on; a slashed glyph reads as broken
                        visible: BluetoothStatus.available && BluetoothStatus.enabled
                        text: BluetoothStatus.connected ? "bluetooth_connected" : "bluetooth"
                        iconSize: 20
                        color: rightSidebarButton.colText
                    }
                }
            }
        }

        BarGroup { // Tray
            Layout.alignment: Qt.AlignVCenter
            visible: tray.implicitWidth > 0

            SysTray {
                id: tray
                Layout.fillHeight: true
            }
        }

        BarGroup { // System: metrics and battery
            Layout.alignment: Qt.AlignVCenter
            visible: root.useShortenedForm < 2
            itemSpacing: 0

            Resources {
                Layout.alignment: Qt.AlignVCenter
            }

            BatteryIndicator {
                Layout.alignment: Qt.AlignVCenter
                visible: Battery.available
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
        }
    }
}

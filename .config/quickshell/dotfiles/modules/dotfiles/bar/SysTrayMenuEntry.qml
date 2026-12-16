pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

Item {
    id: root
    required property QsMenuEntry menuEntry
    property bool forceIconColumn: false
    property bool forceSpecialInteractionColumn: false
    property real buttonRadius: Appearance.rounding.small
    readonly property bool hasIcon: menuEntry.icon.length > 0
    readonly property bool hasSpecialInteraction: menuEntry.buttonType !== QsMenuButtonType.None
    readonly property bool entryEnabled: menuEntry?.enabled ?? true

    signal dismiss()
    signal openSubmenu(handle: QsMenuHandle)

    Layout.fillWidth: true
    implicitWidth: menuEntry.isSeparator ? 1 : button.implicitWidth
    implicitHeight: menuEntry.isSeparator ? 9 : button.implicitHeight

    Rectangle {
        visible: root.menuEntry.isSeparator
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 8
            rightMargin: 8
        }
        height: 1
        color: Appearance.colors.colOutlineVariant
    }

    RippleButton {
        id: button
        visible: !root.menuEntry.isSeparator
        anchors.fill: parent
        enabled: !root.menuEntry.isSeparator && root.entryEnabled
        pointingHandCursor: enabled
        opacity: root.entryEnabled ? 1 : 0.45
        buttonRadius: root.buttonRadius

        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active

        horizontalPadding: 12
        implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
        implicitHeight: 38

        releaseAction: () => {
            if (root.menuEntry.hasChildren) {
                root.openSubmenu(root.menuEntry);
                return;
            }
            root.menuEntry.triggered();
            root.dismiss();
        }
        altAction: (event) => { // Not hog right-click
            event.accepted = false;
        }

        contentItem: RowLayout {
            id: contentItem
            anchors {
                verticalCenter: parent.verticalCenter
                left: parent.left
                right: parent.right
                leftMargin: button.horizontalPadding
                rightMargin: button.horizontalPadding
            }
            spacing: 10

            // Interaction: checkbox or radio button
            Item {
                visible: root.hasSpecialInteraction || root.forceSpecialInteractionColumn
                implicitWidth: 18
                implicitHeight: 18

                Loader {
                    anchors.fill: parent
                    active: root.menuEntry.buttonType === QsMenuButtonType.RadioButton

                    sourceComponent: StyledRadioButton {
                        enabled: false
                        padding: 0
                        checked: root.menuEntry.checkState === Qt.Checked
                    }
                }

                Loader {
                    anchors.fill: parent
                    active: root.menuEntry.buttonType === QsMenuButtonType.CheckBox && root.menuEntry.checkState !== Qt.Unchecked

                    sourceComponent: MaterialSymbol {
                        text: root.menuEntry.checkState === Qt.PartiallyChecked ? "check_indeterminate_small" : "check"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                    }
                }
            }

            // Button icon
            Item {
                visible: root.hasIcon || root.forceIconColumn
                implicitWidth: 18
                implicitHeight: 18

                Loader {
                    id: iconLoader
                    anchors.centerIn: parent
                    active: root.menuEntry.icon.length > 0
                    sourceComponent: Item {
                        implicitWidth: 18
                        implicitHeight: 18

                        IconImage {
                            id: entryIcon
                            visible: !Config.options.tray.monochromeIcons
                            asynchronous: true
                            source: root.menuEntry.icon
                            anchors.fill: parent
                            implicitSize: 18
                            mipmap: true
                        }

                        Loader {
                            active: Config.options.tray.monochromeIcons
                            anchors.fill: entryIcon
                            sourceComponent: Item {
                                Desaturate {
                                    id: desaturatedIcon
                                    visible: false
                                    anchors.fill: parent
                                    source: entryIcon
                                    desaturation: 1.0
                                }
                                ColorOverlay {
                                    anchors.fill: desaturatedIcon
                                    source: desaturatedIcon
                                    color: ColorUtils.transparentize(Appearance.colors.colOnSurfaceVariant, 0.75)
                                }
                            }
                        }
                    }
                }
            }

            StyledText {
                id: label
                text: root.menuEntry.text
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurface
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Loader {
                active: root.menuEntry.hasChildren

                sourceComponent: MaterialSymbol {
                    text: "chevron_right"
                    iconSize: 18
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }
}

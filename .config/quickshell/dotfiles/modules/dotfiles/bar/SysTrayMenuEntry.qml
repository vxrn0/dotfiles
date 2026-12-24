pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    required property QsMenuEntry menuEntry
    property bool forceSpecialInteractionColumn: false
    property bool isFirstInGroup: true
    property bool isLastInGroup: true
    property bool showSeparator: false
    property real separatorHeight: 6
    property real outerRadius: 16
    property real innerRadius: 4
    property real pressedRadius: 12
    property color cardColor: Appearance.m3colors.darkmode
        ? Appearance.m3colors.m3surfaceContainerHigh
        : Appearance.m3colors.m3surfaceContainerLowest
    property color cardHoverColor: ColorUtils.mix(cardColor, Appearance.m3colors.m3onSurface, 0.92)
    property color cardRippleColor: ColorUtils.mix(cardColor, Appearance.m3colors.m3onSurface, 0.84)

    readonly property real topCornerRadius: root.isFirstInGroup ? root.outerRadius : (button.down ? root.pressedRadius : root.innerRadius)
    readonly property real bottomCornerRadius: root.isLastInGroup ? root.outerRadius : (button.down ? root.pressedRadius : root.innerRadius)
    readonly property bool hasSpecialInteraction: menuEntry.buttonType !== QsMenuButtonType.None
    readonly property bool entryEnabled: menuEntry?.enabled ?? true

    signal dismiss()
    signal openSubmenu(handle: QsMenuHandle)

    Layout.fillWidth: true
    visible: !menuEntry.isSeparator || root.showSeparator
    implicitWidth: menuEntry.isSeparator ? 1 : button.implicitWidth
    implicitHeight: menuEntry.isSeparator ? (root.showSeparator ? root.separatorHeight : 0) : button.implicitHeight

    // Keep the segmented card surface intact behind disabled entries
    Rectangle {
        visible: !root.menuEntry.isSeparator && !root.entryEnabled
        anchors.fill: parent
        color: root.cardColor
        topLeftRadius: root.topCornerRadius
        topRightRadius: root.topCornerRadius
        bottomLeftRadius: root.bottomCornerRadius
        bottomRightRadius: root.bottomCornerRadius
    }

    RippleButton {
        id: button
        visible: !root.menuEntry.isSeparator
        anchors.fill: parent
        enabled: !root.menuEntry.isSeparator && root.entryEnabled
        pointingHandCursor: enabled
        buttonTopLeftRadius: root.topCornerRadius
        buttonTopRightRadius: root.topCornerRadius
        buttonBottomLeftRadius: root.bottomCornerRadius
        buttonBottomRightRadius: root.bottomCornerRadius
        rippleDuration: 380
        rippleFadeDuration: 240

        Behavior on buttonTopLeftRadius {
            NumberAnimation {
                duration: 280
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
            }
        }
        Behavior on buttonTopRightRadius {
            NumberAnimation {
                duration: 280
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
            }
        }
        Behavior on buttonBottomLeftRadius {
            NumberAnimation {
                duration: 280
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
            }
        }
        Behavior on buttonBottomRightRadius {
            NumberAnimation {
                duration: 280
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
            }
        }

        colBackground: root.cardColor
        colBackgroundHover: root.cardHoverColor
        colRipple: root.cardRippleColor

        horizontalPadding: 16
        implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
        implicitHeight: 42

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
            spacing: 12

            // Interaction: checkbox or radio button
            Item {
                visible: root.hasSpecialInteraction || root.forceSpecialInteractionColumn
                Layout.preferredWidth: 18
                Layout.preferredHeight: 18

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

            StyledText {
                id: label
                text: root.menuEntry.text
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.m3colors.m3onSurface
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }
}

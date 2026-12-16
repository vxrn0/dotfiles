import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

/**
 * Material 3 dialog button. See https://m3.material.io/components/dialogs/overview
 */
RippleButton {
    id: root

    property string buttonText
    property bool tonal: false
    padding: 16
    implicitHeight: 38
    implicitWidth: buttonTextWidget.implicitWidth + padding * 2
    buttonRadius: Appearance?.rounding.full ?? 9999

    property color colEnabled: tonal ? (Appearance?.colors.colOnSecondaryContainer ?? "#FFFFFF") : (Appearance?.colors.colPrimary ?? "#65558F")
    property color colDisabled: Appearance?.m3colors.m3outline ?? "#8D8C96"
    colBackground: tonal ? Appearance.colors.colSecondaryContainer : ColorUtils.transparentize(Appearance.colors.colLayer3)
    colBackgroundHover: tonal ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer3Hover
    colRipple: tonal ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer3Active
    property alias colText: buttonTextWidget.color

    contentItem: StyledText {
        id: buttonTextWidget
        anchors.fill: parent
        anchors.leftMargin: root.padding
        anchors.rightMargin: root.padding
        text: buttonText
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.pixelSize: Appearance?.font.pixelSize.small ?? 15
        font.weight: Font.Medium
        color: root.enabled ? root.colEnabled : root.colDisabled

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }

}

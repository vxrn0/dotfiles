import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

RippleButton {
    id: root
    property bool active: false

    horizontalPadding: 14
    verticalPadding: 10

    clip: true
    pointingHandCursor: !active    
    implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
    implicitHeight: contentItem.implicitHeight + verticalPadding * 2
    Behavior on implicitHeight {
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }

    colBackground: active ? Appearance.colors.colSecondaryContainer : ColorUtils.transparentize(Appearance.colors.colLayer3)
    colBackgroundHover: active ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer3Hover
    colRipple: active ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer3Active
    buttonRadius: Appearance.rounding.small
}

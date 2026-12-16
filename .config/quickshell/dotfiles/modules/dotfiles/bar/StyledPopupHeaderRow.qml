import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

Row {
    id: root
    required property var icon
    required property var label
    spacing: 8

    MaterialSymbol {
        anchors.verticalCenter: parent.verticalCenter
        fill: 1
        text: root.icon
        iconSize: Appearance.font.pixelSize.larger
        color: Appearance.colors.colPrimary
    }

    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        font {
            weight: Font.DemiBold
            pixelSize: Appearance.font.pixelSize.normal
        }
        color: Appearance.colors.colOnSurface
    }
}
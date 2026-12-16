import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

RowLayout {
    id: root
    required property string icon
    required property string label
    required property string value
    spacing: 6

    MaterialSymbol {
        visible: root.icon.length > 0
        text: root.icon
        color: Appearance.colors.colOnSurfaceVariant
        iconSize: Appearance.font.pixelSize.normal
    }
    StyledText {
        text: root.label
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: Appearance.colors.colOnSurfaceVariant
    }
    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        horizontalAlignment: Text.AlignRight
        visible: root.value !== ""
        color: Appearance.colors.colOnSurface
        font {
            pixelSize: Appearance.font.pixelSize.smallie
            weight: Font.Medium
            features: ["tnum"]
        }
        text: root.value
    }
}

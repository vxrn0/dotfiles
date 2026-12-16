import qs.modules.common
import qs.services
import QtQuick
import QtQuick.Layouts

// Battery in the shared bar anatomy: a level glyph, the percentage, and a bolt while
// charging. The old inset progress bar was a second surface inside the pill.
Item {
    id: root
    readonly property bool isCharging: Battery.isCharging
    readonly property real percentage: Battery.percentage
    readonly property bool isLow: percentage <= Config.options.battery.low / 100 && !isCharging

    // The glyph carries the coarse level, the number the exact one.
    readonly property string levelGlyph: Icons.getBatteryIcon(Math.round(percentage * 100))

    implicitWidth: item.implicitWidth
    implicitHeight: 28

    BarItem {
        id: item
        anchors.centerIn: parent
        glyph: root.levelGlyph
        label: Math.round(root.percentage * 100) + "%"
        warning: root.isLow
        active: root.isCharging
        trailingGlyph: root.isCharging && root.percentage < 1 ? "bolt" : ""
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: !Config.options.bar.tooltips.clickToShow

        BatteryPopup {
            hoverTarget: mouseArea
        }
    }
}

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

WindowDialog {
    id: root

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        WindowDialogTitle {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: Translation.tr("Bluetooth devices")
        }

        DialogButton {
            Layout.alignment: Qt.AlignVCenter
            tonal: true
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
    WindowDialogSeparator {
        visible: !(Bluetooth.defaultAdapter?.discovering ?? false)
    }
    StyledIndeterminateProgressBar {
        visible: Bluetooth.defaultAdapter?.discovering ?? false
        Layout.fillWidth: true
    }
    StyledListView {
        id: deviceListView
        Layout.fillHeight: true
        Layout.fillWidth: true
        implicitHeight: count > 0 ? Math.min(360, contentHeight + topMargin + bottomMargin) : 140

        clip: true
        topMargin: 2
        bottomMargin: 2
        spacing: 4
        animateAppearance: false

        model: ScriptModel {
            values: BluetoothStatus.friendlyDeviceList
        }
        delegate: BluetoothDeviceItem {
            required property BluetoothDevice modelData
            device: modelData
            anchors {
                left: parent?.left
                right: parent?.right
            }
        }

        PagePlaceholder {
            icon: "bluetooth_searching"
            title: Translation.tr("No devices found")
            shown: deviceListView.count === 0
            shape: MaterialShape.Shape.Cookie7Sided
        }
    }
}

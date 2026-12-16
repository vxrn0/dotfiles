import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

WindowDialog {
    id: root

    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        WindowDialogTitle {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: Translation.tr("Connect to Wi-Fi")
        }

        DialogButton {
            Layout.alignment: Qt.AlignVCenter
            tonal: true
            buttonText: Translation.tr("Done")
            onClicked: root.dismiss()
        }
    }
    WindowDialogSeparator {
        visible: !Network.wifiScanning
    }
    StyledIndeterminateProgressBar {
        visible: Network.wifiScanning
        Layout.fillWidth: true
    }
    StyledListView {
        id: wifiListView
        Layout.fillHeight: true
        Layout.fillWidth: true
        implicitHeight: count > 0 ? Math.min(360, contentHeight + topMargin + bottomMargin) : 140

        clip: true
        topMargin: 2
        bottomMargin: 2
        spacing: 4
        animateAppearance: false

        model: ScriptModel {
            values: Network.friendlyWifiNetworks
        }
        delegate: WifiNetworkItem {
            required property WifiAccessPoint modelData
            wifiNetwork: modelData
            width: ListView.view.width
        }

        PagePlaceholder {
            icon: "wifi_find"
            title: Translation.tr("No networks found")
            shown: wifiListView.count === 0
            shape: MaterialShape.Shape.Cookie7Sided
        }
    }
}
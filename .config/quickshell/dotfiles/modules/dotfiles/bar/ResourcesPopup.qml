import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    // Helper function to format KB to GB
    function formatKB(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GB";
    }

    RowLayout {
        anchors.centerIn: parent
        spacing: 8

        Repeater {
            model: [
                {
                    shown: true,
                    icon: "memory",
                    title: "RAM",
                    usage: ResourceUsage.memoryUsedPercentage,
                    rows: [
                        { label: Translation.tr("Used"), value: root.formatKB(ResourceUsage.memoryUsed) },
                        { label: Translation.tr("Free"), value: root.formatKB(ResourceUsage.memoryFree) },
                        { label: Translation.tr("Total"), value: root.formatKB(ResourceUsage.memoryTotal) }
                    ]
                },
                {
                    shown: ResourceUsage.swapTotal > 0,
                    icon: "swap_horiz",
                    title: "Swap",
                    usage: ResourceUsage.swapUsedPercentage,
                    rows: [
                        { label: Translation.tr("Used"), value: root.formatKB(ResourceUsage.swapUsed) },
                        { label: Translation.tr("Free"), value: root.formatKB(ResourceUsage.swapFree) },
                        { label: Translation.tr("Total"), value: root.formatKB(ResourceUsage.swapTotal) }
                    ]
                },
                {
                    shown: true,
                    icon: "speed",
                    title: "CPU",
                    usage: ResourceUsage.cpuUsage,
                    rows: [
                        { label: Translation.tr("Load"), value: `${Math.round(ResourceUsage.cpuUsage * 100)}%` }
                    ]
                }
            ]

            delegate: Rectangle {
                id: card
                required property var modelData

                visible: modelData.shown
                Layout.fillHeight: true
                Layout.alignment: Qt.AlignTop
                color: Appearance.m3colors.m3surfaceContainerHigh
                radius: Appearance.rounding.small
                implicitWidth: Math.max(145, cardLayout.implicitWidth + 24)
                implicitHeight: cardLayout.implicitHeight + 24

                ColumnLayout {
                    id: cardLayout
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                        margins: 12
                    }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        StyledPopupHeaderRow {
                            icon: card.modelData.icon
                            label: card.modelData.title
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        StyledText {
                            text: `${Math.round(card.modelData.usage * 100)}%`
                            font {
                                pixelSize: Appearance.font.pixelSize.smallie
                                weight: Font.DemiBold
                                features: ["tnum"]
                            }
                            color: Appearance.colors.colPrimary
                        }
                    }

                    StyledProgressBar {
                        Layout.fillWidth: true
                        valueBarWidth: 120
                        value: card.modelData.usage
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: card.modelData.rows
                            delegate: StyledPopupValueRow {
                                required property var modelData
                                Layout.fillWidth: true
                                icon: ""
                                label: modelData.label
                                value: modelData.value
                            }
                        }
                    }
                }
            }
        }
    }
}

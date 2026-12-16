import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    readonly property date today: DateTime.clock.date
    readonly property int currentYear: today.getFullYear()
    readonly property int currentMonth: today.getMonth()
    readonly property int currentDay: today.getDate()
    readonly property int firstDow: Qt.locale().firstDayOfWeek % 7
    readonly property int startOffset: (new Date(currentYear, currentMonth, 1).getDay() - firstDow + 7) % 7
    readonly property int daysInMonth: new Date(currentYear, currentMonth + 1, 0).getDate()
    readonly property int totalCells: Math.ceil((startOffset + daysInMonth) / 7) * 7

    ColumnLayout {
        anchors.centerIn: parent
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            StyledPopupHeaderRow {
                icon: "calendar_month"
                label: Qt.locale().toString(root.today, "dddd, MMMM d")
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: Qt.locale().toString(root.today, "yyyy")
                font {
                    pixelSize: Appearance.font.pixelSize.smallie
                    weight: Font.DemiBold
                    features: ["tnum"]
                }
                color: Appearance.colors.colPrimary
            }
        }

        Rectangle {
            Layout.fillWidth: true
            color: Appearance.m3colors.m3surfaceContainerHigh
            radius: Appearance.rounding.small
            implicitWidth: calendarGrid.implicitWidth + 20
            implicitHeight: calendarGrid.implicitHeight + 20

            GridLayout {
                id: calendarGrid
                anchors.centerIn: parent
                columns: 7
                columnSpacing: 4
                rowSpacing: 2

                Repeater {
                    model: 7
                    delegate: Item {
                        required property int index
                        readonly property int jsDay: (root.firstDow + index) % 7
                        readonly property int qtDay: jsDay === 0 ? 7 : jsDay
                        implicitWidth: 26
                        implicitHeight: 22

                        StyledText {
                            anchors.centerIn: parent
                            text: Qt.locale().dayName(parent.qtDay, Locale.NarrowFormat)
                            font {
                                pixelSize: Appearance.font.pixelSize.smaller
                                weight: Font.DemiBold
                            }
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }

                Repeater {
                    model: root.totalCells
                    delegate: Item {
                        required property int index
                        readonly property date cellDate: new Date(root.currentYear, root.currentMonth, 1 - root.startOffset + index)
                        readonly property bool inMonth: cellDate.getMonth() === root.currentMonth
                        readonly property bool isToday: inMonth && cellDate.getDate() === root.currentDay

                        implicitWidth: 26
                        implicitHeight: 26

                        Rectangle {
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            radius: height / 2
                            visible: parent.isToday
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            anchors.centerIn: parent
                            text: parent.cellDate.getDate()
                            opacity: parent.inMonth ? 1 : 0.35
                            font {
                                pixelSize: Appearance.font.pixelSize.smaller
                                weight: parent.isToday ? Font.DemiBold : Font.Medium
                                features: ["tnum"]
                            }
                            color: parent.isToday
                                ? Appearance.colors.colOnPrimary
                                : (parent.inMonth ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant)
                        }
                    }
                }
            }
        }
    }
}

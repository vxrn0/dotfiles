pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "shapes"
import "shapes/material-shapes.js" as MaterialShapes

// Exact mirror of dotfiles/modules/dotfiles/lock/PasswordChars.qml
Flickable {
    id: root

    required property int length
    property int selectionStart: 0
    property int selectionEnd: 0
    property int cursorPosition: 0

    property color primaryColor: "#bacf83"
    property color onLayerColor: "#c6c8b8"
    property color selectedTextColor: "#dfe6c5"
    property color selectionColor: "#434931"

    property list<real> expressiveFastSpatial: [0.42, 1.67, 0.21, 0.90, 1, 1]
    property list<real> expressiveEffects: [0.34, 0.80, 0.34, 1.00, 1, 1]
    property list<real> emphasizedDecel: [0.05, 0.7, 0.1, 1, 1, 1]

    property int charSize: 20

    clip: true
    interactive: false
    contentWidth: dotsRow.implicitWidth
    contentX: Math.max(contentWidth - width, 0)
    Behavior on contentX {
        NumberAnimation {
            alwaysRunToEnd: true
            duration: 400
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.emphasizedDecel
        }
    }

    Rectangle {
        id: cursor
        anchors {
            verticalCenter: parent.verticalCenter
            left: parent.left
            leftMargin: root.charSize * root.cursorPosition
        }
        color: root.primaryColor
        implicitWidth: 2
        implicitHeight: root.charSize
        Behavior on anchors.leftMargin {
            NumberAnimation {
                alwaysRunToEnd: true
                duration: 400
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.emphasizedDecel
            }
        }
    }

    Row {
        id: dotsRow
        anchors {
            left: parent.left
            verticalCenter: parent.verticalCenter
            leftMargin: -1
        }
        spacing: 0

        Repeater {
            model: ScriptModel {
                values: Array(root.length)
            }

            delegate: Rectangle {
                id: charItem
                required property int index
                implicitWidth: root.charSize
                implicitHeight: root.charSize
                property bool selected: index >= root.selectionStart && index < root.selectionEnd

                color: selected ? root.selectionColor : "transparent"

                ShapeCanvas {
                    id: shapeItem
                    anchors.centerIn: parent
                    polygonIsNormalized: true
                    roundedPolygon: {
                        switch (charItem.index % 7) {
                            case 0: return MaterialShapes.getClover4Leaf();
                            case 1: return MaterialShapes.getArrow();
                            case 2: return MaterialShapes.getPill();
                            case 3: return MaterialShapes.getSoftBurst();
                            case 4: return MaterialShapes.getDiamond();
                            case 5: return MaterialShapes.getClamShell();
                            default: return MaterialShapes.getPentagon();
                        }
                    }
                    color: charItem.selected ? root.selectedTextColor : root.primaryColor
                    implicitWidth: 0
                    implicitHeight: 0
                    opacity: 0
                    scale: 0.5
                    Component.onCompleted: appearAnim.start()

                    ParallelAnimation {
                        id: appearAnim
                        NumberAnimation {
                            target: shapeItem
                            property: "opacity"
                            to: 1
                            duration: 50
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: root.expressiveEffects
                        }
                        NumberAnimation {
                            target: shapeItem
                            property: "scale"
                            to: 1
                            duration: 200
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: root.expressiveFastSpatial
                        }
                        NumberAnimation {
                            target: shapeItem
                            properties: "implicitWidth,implicitHeight"
                            to: 18
                            duration: 350
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: root.expressiveFastSpatial
                        }
                        ColorAnimation {
                            target: shapeItem
                            property: "color"
                            from: root.primaryColor
                            to: root.onLayerColor
                            duration: 1000
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: root.expressiveEffects
                        }
                    }
                }
            }
        }
    }
}

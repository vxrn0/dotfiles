pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Qt5Compat.GraphicalEffects

// Exact visual, animation, and behavioral mirror of dotfiles/modules/dotfiles/lock/LockSurface.qml
MouseArea {
    id: root
    required property var shell
    property string mainFontFamily: "Google Sans Flex"
    property string iconFontFamily: "Material Symbols Rounded Filled"

    // Material 3 Expressive curves matching Appearance.qml
    readonly property list<real> expressiveFastSpatial: [0.42, 1.67, 0.21, 0.90, 1, 1]
    readonly property list<real> expressiveDefaultSpatial: [0.38, 1.21, 0.22, 1.00, 1, 1]
    readonly property list<real> expressiveEffects: [0.34, 0.80, 0.34, 1.00, 1, 1]
    readonly property list<real> standardDecel: [0, 0, 0, 1, 1, 1]

    readonly property color colSurfaceContainer: shell.palette.surface_container
    readonly property color colSurfaceContainerLow: shell.palette.surface_container_low
    readonly property color colOnSurface: shell.palette.on_surface
    readonly property color colOnSurfaceVariant: shell.palette.on_surface_variant
    readonly property color colSubtext: shell.palette.outline
    readonly property color colPrimary: shell.palette.primary
    readonly property color colOnPrimary: shell.palette.on_primary
    readonly property color colSecondaryContainer: shell.palette.secondary_container
    readonly property color colOnSecondaryContainer: shell.palette.on_secondary_container
    readonly property color colError: shell.palette.error

    function forceFieldFocus() {
        passwordBox.forceActiveFocus();
    }

    Connections {
        target: root.shell
        function onShouldReFocus() {
            root.forceFieldFocus();
        }
    }

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    onPressed: forceFieldFocus()
    onPositionChanged: forceFieldFocus()

    // Toolbar appearing animation matching LockSurface.qml
    property real toolbarScale: 0.9
    property real toolbarOpacity: 0
    Behavior on toolbarScale {
        NumberAnimation {
            duration: 500
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.expressiveFastSpatial
        }
    }
    Behavior on toolbarOpacity {
        NumberAnimation {
            duration: 200
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.expressiveEffects
        }
    }

    Component.onCompleted: {
        forceFieldFocus();
        toolbarScale = 1;
        toolbarOpacity = 1;
    }

    Keys.onPressed: event => {
        root.shell.resetClearTimer();
        if (event.key === Qt.Key_Escape) {
            root.shell.clearText();
        }
        forceFieldFocus();
    }

    function mixColor(c1, c2, ratio) {
        const a = Qt.color(c1);
        const b = Qt.color(c2);
        return Qt.rgba(
            ratio * a.r + (1 - ratio) * b.r,
            ratio * a.g + (1 - ratio) * b.g,
            ratio * a.b + (1 - ratio) * b.b,
            ratio * a.a + (1 - ratio) * b.a
        );
    }

    // Inline Toolbar matching common/widgets/Toolbar.qml
    component IslandToolbar: Item {
        id: bar
        property real padding: 8
        default property alias toolbarData: barLayout.data
        implicitWidth: barBg.implicitWidth
        implicitHeight: barBg.implicitHeight

        RectangularShadow {
            anchors.fill: barBg
            radius: barBg.radius
            blur: 9
            offset: Qt.vector2d(0.0, 1.0)
            spread: 1
            color: Qt.rgba(0, 0, 0, 0.3)
            cached: true
        }

        Rectangle {
            id: barBg
            anchors.fill: parent
            color: root.colSurfaceContainer
            implicitHeight: 56
            implicitWidth: barLayout.implicitWidth + bar.padding * 2
            radius: height / 2

            RowLayout {
                id: barLayout
                spacing: 4
                anchors {
                    fill: parent
                    margins: bar.padding
                }
            }
        }
    }

    // Inline Material symbol matching common/widgets/MaterialSymbol.qml
    component IconGlyph: Text {
        property real iconSize: 22
        property bool animateChange: false
        renderType: Text.QtRendering
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        font {
            hintingPreference: Font.PreferNoHinting
            family: root.iconFontFamily
            pixelSize: iconSize
        }
        color: root.colOnSurfaceVariant
    }

    // Inline StyledText with LockSurface's vertical slide+fade text transition
    component LabelText: Text {
        id: lbl
        property bool animateChange: false
        renderType: Text.NativeRendering
        verticalAlignment: Text.AlignVCenter
        color: root.colOnSurfaceVariant
        font {
            hintingPreference: Font.PreferDefaultHinting
            family: root.mainFontFamily
            pixelSize: 15
            variableAxes: ({ "wght": 500, "wdth": 100 })
        }

        Behavior on text {
            id: textAnim
            property real origY: lbl.y
            enabled: lbl.animateChange
            SequentialAnimation {
                alwaysRunToEnd: true
                ParallelAnimation {
                    NumberAnimation { target: lbl; property: "y"; to: textAnim.origY - 6; duration: 150; easing.type: Easing.InSine }
                    NumberAnimation { target: lbl; property: "opacity"; to: 0; duration: 150; easing.type: Easing.InSine }
                }
                PropertyAction {}
                PropertyAction { target: lbl; property: "y"; value: textAnim.origY + 6 }
                ParallelAnimation {
                    NumberAnimation { target: lbl; property: "y"; to: textAnim.origY; duration: 150; easing.type: Easing.OutSine }
                    NumberAnimation { target: lbl; property: "opacity"; to: 1; duration: 150; easing.type: Easing.OutSine }
                }
            }
        }
    }

    // Inline RippleButton matching common/widgets/RippleButton.qml + IconToolbarButton.qml
    component RoundButton: Button {
        id: btn
        property bool toggled: false
        property string glyph: ""
        property real glyphSize: 22
        property color colBg: Qt.rgba(0, 0, 0, 0)
        property color colBgHover: root.mixColor(root.colSurfaceContainerLow, root.colOnSurfaceVariant, 0.92)
        property color colBgToggled: root.colPrimary
        property color colBgToggledHover: root.mixColor(root.colPrimary, root.colSurfaceContainerLow, 0.87)
        property color colRipple: root.mixColor(root.colSurfaceContainerLow, root.colOnSurfaceVariant, 0.85)
        property color colRippleToggled: root.mixColor(root.colPrimary, root.colSurfaceContainerLow, 0.7)
        property color colIcon: toggled ? root.colOnPrimary : root.colOnSurfaceVariant

        Layout.fillHeight: true
        implicitWidth: height
        opacity: enabled ? 1 : 0.4

        property color effectiveBg: btn.toggled
            ? (btn.hovered ? btn.colBgToggledHover : btn.colBgToggled)
            : (btn.hovered ? btn.colBgHover : btn.colBg)
        property color effectiveRipple: btn.toggled ? btn.colRippleToggled : btn.colRipple

        function triggerRipple(x, y) {
            const d = (ox, oy) => ox * ox + oy * oy;
            const r = Math.sqrt(Math.max(d(0, 0), d(width, 0), d(0, height), d(width, height)));
            rippleAnim.x = x;
            rippleAnim.y = y;
            rippleAnim.radius = r;
            rippleFade.complete();
            rippleAnim.restart();
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: event => {
                btn.down = true;
                btn.triggerRipple(event.x, event.y);
            }
            onReleased: event => {
                btn.down = false;
                const inside = event.x >= 0 && event.y >= 0 && event.x < width && event.y < height;
                if (inside) btn.click();
                rippleFade.restart();
            }
            onCanceled: {
                btn.down = false;
                rippleFade.restart();
            }
        }

        NumberAnimation {
            id: rippleFade
            target: rippleItem
            property: "opacity"
            to: 0
            duration: 600
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.standardDecel
        }

        SequentialAnimation {
            id: rippleAnim
            property real x
            property real y
            property real radius
            PropertyAction { target: rippleItem; property: "x"; value: rippleAnim.x }
            PropertyAction { target: rippleItem; property: "y"; value: rippleAnim.y }
            PropertyAction { target: rippleItem; property: "opacity"; value: 1 }
            NumberAnimation {
                target: rippleItem
                properties: "width,height"
                from: 0
                to: rippleAnim.radius * 2
                duration: 400
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.standardDecel
            }
        }

        background: Rectangle {
            id: btnBg
            radius: 9999
            color: btn.effectiveBg
            Behavior on color {
                ColorAnimation {
                    duration: 200
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.expressiveEffects
                }
            }
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: btnBg.width
                    height: btnBg.height
                    radius: 9999
                }
            }
            Item {
                id: rippleItem
                width: 0
                height: 0
                opacity: 0
                visible: width > 0 && height > 0
                RadialGradient {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: btn.effectiveRipple }
                        GradientStop { position: 0.3; color: btn.effectiveRipple }
                        GradientStop { position: 0.5; color: Qt.rgba(btn.effectiveRipple.r, btn.effectiveRipple.g, btn.effectiveRipple.b, 0) }
                    }
                }
                transform: Translate {
                    x: -rippleItem.width / 2
                    y: -rippleItem.height / 2
                }
            }
        }

        contentItem: IconGlyph {
            anchors.centerIn: parent
            iconSize: btn.glyphSize
            text: btn.glyph
            color: btn.colIcon
        }
    }

    // Center island: password box + confirm button
    IslandToolbar {
        id: mainIsland
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 20
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        TextField {
            id: passwordBox
            Layout.fillHeight: true
            Layout.rightMargin: -Layout.leftMargin
            implicitWidth: 200
            padding: 10
            clip: true

            placeholderText: root.shell.unlockFailed ? "Incorrect password" : "Enter password"
            placeholderTextColor: root.shell.unlockFailed ? root.colError : root.colSubtext
            color: "transparent"
            selectedTextColor: "transparent"
            selectionColor: "transparent"
            font {
                family: root.mainFontFamily
                pixelSize: 15
                hintingPreference: Font.PreferFullHinting
                variableAxes: ({ "wght": 500, "wdth": 100 })
            }
            renderType: Text.NativeRendering
            enabled: !root.shell.unlockInProgress
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData

            background: Rectangle {
                color: root.colSurfaceContainerLow
                radius: 9999
            }

            onTextChanged: root.shell.currentText = this.text
            onAccepted: root.shell.tryUnlock()

            Connections {
                target: root.shell
                function onCurrentTextChanged() {
                    if (passwordBox.text !== root.shell.currentText) {
                        passwordBox.text = root.shell.currentText;
                    }
                }
            }

            Keys.onPressed: root.shell.resetClearTimer()

            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: Math.max(0, passwordBox.width - 8)
                    height: passwordBox.height
                    radius: height / 2
                }
            }

            // ErrorShakeAnimation matching common/widgets/ErrorShakeAnimation.qml
            SequentialAnimation {
                id: wrongPasswordShakeAnim
                NumberAnimation { target: passwordBox; property: "Layout.leftMargin"; to: -30; duration: 50 }
                NumberAnimation { target: passwordBox; property: "Layout.leftMargin"; to: 30; duration: 50 }
                NumberAnimation { target: passwordBox; property: "Layout.leftMargin"; to: -15; duration: 40 }
                NumberAnimation { target: passwordBox; property: "Layout.leftMargin"; to: 15; duration: 40 }
                NumberAnimation { target: passwordBox; property: "Layout.leftMargin"; to: 0; duration: 30 }
            }

            Connections {
                target: root.shell
                function onUnlockFailedChanged() {
                    if (root.shell.unlockFailed) wrongPasswordShakeAnim.restart();
                }
            }

            PasswordChars {
                anchors {
                    fill: parent
                    leftMargin: passwordBox.padding
                    rightMargin: passwordBox.padding
                }
                length: root.shell.currentText.length
                selectionStart: passwordBox.selectionStart
                selectionEnd: passwordBox.selectionEnd
                cursorPosition: passwordBox.cursorPosition
                primaryColor: root.colPrimary
                onLayerColor: root.colOnSurfaceVariant
                selectedTextColor: root.colOnSecondaryContainer
                selectionColor: root.colSecondaryContainer
                expressiveFastSpatial: root.expressiveFastSpatial
                expressiveEffects: root.expressiveEffects
                emphasizedDecel: [0.05, 0.7, 0.1, 1, 1, 1]
            }
        }

        RoundButton {
            id: confirmButton
            toggled: true
            enabled: !root.shell.unlockInProgress
            glyph: "arrow_right_alt"
            glyphSize: 24
            colIcon: enabled ? root.colOnPrimary : root.colSubtext
            onClicked: root.shell.tryUnlock()
        }
    }

    // Left island: username + keyboard layout
    IslandToolbar {
        id: leftIsland
        anchors {
            right: mainIsland.left
            top: mainIsland.top
            bottom: mainIsland.bottom
            rightMargin: 10
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        Row {
            spacing: 4
            Layout.fillHeight: true
            Layout.leftMargin: 18
            Layout.rightMargin: 10
            IconGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: "account_circle"
            }
            LabelText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.shell.username
            }
        }

        Row {
            spacing: 8
            Layout.fillHeight: true
            Layout.leftMargin: 10
            Layout.rightMargin: 18
            IconGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: "keyboard_alt"
            }
            LabelText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.shell.currentLayoutCode
                animateChange: true
            }
        }
    }

    // Right island: suspend, poweroff, reboot
    IslandToolbar {
        id: rightIsland
        anchors {
            left: mainIsland.right
            top: mainIsland.top
            bottom: mainIsland.bottom
            leftMargin: 10
        }
        scale: root.toolbarScale
        opacity: root.toolbarOpacity

        RoundButton {
            glyph: "dark_mode"
            onClicked: root.shell.runPowerAction("suspend")
        }
        RoundButton {
            glyph: "power_settings_new"
            onClicked: root.shell.runPowerAction("poweroff")
        }
        RoundButton {
            glyph: "restart_alt"
            onClicked: root.shell.runPowerAction("reboot")
        }
    }
}

pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

PopupWindow {
    id: root
    required property QsMenuHandle trayItemMenuHandle
    property string trayItemId: ""
    property real popupBackgroundMargin: 0

    signal menuClosed
    signal menuOpened(qsWindow: var) // Correct type is QsWindow, but QML does not like that

    color: "transparent"
    property real padding: Appearance.sizes.elevationMargin
    property real topOffset: 0
    property bool isOpen: false
    property bool closing: false
    property bool animateSize: false

    implicitHeight: {
        let result = 0;
        for (let child of stackView.children) {
            result = Math.max(child.implicitHeight, result);
        }
        return result + popupBackground.padding * 2 + root.padding * 2 + root.topOffset;
    }
    implicitWidth: {
        let result = 0;
        for (let child of stackView.children) {
            result = Math.max(child.implicitWidth, result);
        }
        return result + popupBackground.padding * 2 + root.padding * 2;
    }

    function open() {
        closeTimer.stop();
        root.closing = false;
        root.visible = true;
        root.menuOpened(root);
        Qt.callLater(() => {
            root.isOpen = true;
            resizeEnableTimer.restart();
        });
    }

    function close() {
        if (root.closing || !root.visible)
            return;
        root.closing = true;
        root.isOpen = false;
        root.animateSize = false;
        resizeEnableTimer.stop();
        closeTimer.restart();
    }

    Timer {
        id: resizeEnableTimer
        interval: 80
        onTriggered: {
            if (root.isOpen && !root.closing)
                root.animateSize = true;
        }
    }

    Timer {
        id: closeTimer
        interval: 150
        onTriggered: {
            root.visible = false;
            root.closing = false;
            if (stackView.depth > 1)
                stackView.pop(null, StackView.Immediate);
            root.menuClosed();
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.RightButton
        onPressed: event => {
            if ((event.button === Qt.BackButton || event.button === Qt.RightButton) && stackView.depth > 1)
                stackView.pop();
        }

        Item {
            id: popupContainer
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: root.padding
                topMargin: root.padding + root.topOffset
            }
            height: popupBackground.implicitHeight
            transformOrigin: Item.Top

            property real yOffset: root.isOpen ? 0 : (root.closing ? -4 : -6)
            opacity: root.isOpen ? 1 : 0
            scale: root.isOpen ? 1 : (root.closing ? 0.94 : 0.92)
            transform: Translate {
                y: popupContainer.yOffset
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.isOpen ? 180 : 140
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.isOpen
                        ? Appearance.animationCurves.expressiveEffects
                        : Appearance.animationCurves.emphasizedAccel
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: root.isOpen ? 320 : 140
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.isOpen
                        ? Appearance.animationCurves.expressiveDefaultSpatial
                        : Appearance.animationCurves.emphasizedAccel
                }
            }
            Behavior on yOffset {
                NumberAnimation {
                    duration: root.isOpen ? 320 : 140
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.isOpen
                        ? Appearance.animationCurves.expressiveDefaultSpatial
                        : Appearance.animationCurves.emphasizedAccel
                }
            }

            StyledRectangularShadow {
                target: popupBackground
            }

            Rectangle {
                id: popupBackground
                readonly property real padding: 8
                readonly property real cardOuterRadius: 16
                readonly property real cardInnerRadius: 4
                readonly property real cardPressedRadius: 12
                readonly property real groupGap: 10
                readonly property color cardColor: Appearance.m3colors.darkmode
                    ? Appearance.m3colors.m3surfaceContainerHigh
                    : Appearance.m3colors.m3surfaceContainerLowest
                readonly property color cardHoverColor: ColorUtils.mix(cardColor, Appearance.m3colors.m3onSurface, 0.92)
                readonly property color cardRippleColor: ColorUtils.mix(cardColor, Appearance.m3colors.m3onSurface, 0.84)
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                }

                color: Appearance.m3colors.darkmode
                    ? ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLow, Appearance.backgroundTransparency)
                    : Appearance.colors.colBackgroundSurfaceContainer
                radius: cardOuterRadius + padding
                clip: true

                implicitWidth: stackView.implicitWidth + popupBackground.padding * 2
                implicitHeight: stackView.implicitHeight + popupBackground.padding * 2

                Behavior on implicitHeight {
                    enabled: root.animateSize
                    NumberAnimation {
                        duration: 320
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on implicitWidth {
                    enabled: root.animateSize
                    NumberAnimation {
                        duration: 320
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }

                StackView {
                    id: stackView
                    anchors {
                        fill: parent
                        margins: popupBackground.padding
                    }
                    pushEnter: SharedAxisEnter {
                        fromX: 30
                    }
                    pushExit: SharedAxisExit {
                        toX: -30
                    }
                    popEnter: SharedAxisEnter {
                        fromX: -30
                    }
                    popExit: SharedAxisExit {
                        toX: 30
                    }

                    implicitWidth: currentItem.implicitWidth
                    implicitHeight: currentItem.implicitHeight

                    initialItem: SubMenu {
                        handle: root.trayItemMenuHandle
                    }
                }
            }
        }
    }

    component SharedAxisEnter: Transition {
        id: enterTransition
        property real fromX: 30
        ParallelAnimation {
            NumberAnimation {
                property: "x"
                from: enterTransition.fromX
                to: 0
                duration: 300
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
            NumberAnimation {
                property: "opacity"
                from: 0
                to: 1
                duration: 180
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
        }
    }

    component SharedAxisExit: Transition {
        id: exitTransition
        property real toX: -30
        ParallelAnimation {
            NumberAnimation {
                property: "x"
                from: 0
                to: exitTransition.toX
                duration: 160
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
            }
            NumberAnimation {
                property: "opacity"
                from: 1
                to: 0
                duration: 120
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
            }
        }
    }

    component SubMenu: ColumnLayout {
        id: submenu
        required property QsMenuHandle handle
        property bool isSubMenu: false

        StackView.onRemoved: destroy()

        QsMenuOpener {
            id: menuOpener
            menu: submenu.handle
        }

        Layout.minimumWidth: 210
        spacing: 2

        readonly property bool hasMenuItems: {
            const values = menuOpener.children.values;
            for (let i = 0; i < values.length; i++) {
                if (!isItemSeparator(values[i]))
                    return true;
            }
            return false;
        }

        function isItemSeparator(entry) {
            return !entry || entry.isSeparator;
        }

        function isVisibleSeparator(idx) {
            const values = menuOpener.children.values;
            if (idx < 0 || idx >= values.length || !isItemSeparator(values[idx]))
                return false;
            if (idx > 0 && isItemSeparator(values[idx - 1]))
                return false;
            let hasBefore = false;
            for (let i = idx - 1; i >= 0; i--) {
                if (!isItemSeparator(values[i])) {
                    hasBefore = true;
                    break;
                }
            }
            if (!hasBefore)
                return false;
            for (let i = idx + 1; i < values.length; i++) {
                if (!isItemSeparator(values[i]))
                    return true;
            }
            return false;
        }

        function isFirstInGroup(idx) {
            const values = menuOpener.children.values;
            if (idx < 0 || idx >= values.length || isItemSeparator(values[idx]))
                return false;
            if (idx === 0)
                return true;
            return isItemSeparator(values[idx - 1]);
        }

        function isLastInGroup(idx) {
            const values = menuOpener.children.values;
            if (idx < 0 || idx >= values.length || isItemSeparator(values[idx]))
                return false;
            if (idx === values.length - 1)
                return true;
            return isItemSeparator(values[idx + 1]);
        }

        Loader {
            Layout.fillWidth: true
            Layout.bottomMargin: submenu.hasMenuItems ? (popupBackground.groupGap - submenu.spacing) : 0
            visible: submenu.isSubMenu
            active: visible
            sourceComponent: RippleButton {
                id: backButton
                buttonRadius: popupBackground.cardOuterRadius
                buttonRadiusPressed: popupBackground.cardPressedRadius
                rippleDuration: 380
                rippleFadeDuration: 240
                colBackground: popupBackground.cardColor
                colBackgroundHover: popupBackground.cardHoverColor
                colRipple: popupBackground.cardRippleColor
                horizontalPadding: 16
                implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
                implicitHeight: 42

                Behavior on buttonTopLeftRadius {
                    NumberAnimation {
                        duration: 280
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on buttonTopRightRadius {
                    NumberAnimation {
                        duration: 280
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on buttonBottomLeftRadius {
                    NumberAnimation {
                        duration: 280
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on buttonBottomRightRadius {
                    NumberAnimation {
                        duration: 280
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }

                downAction: () => stackView.pop()

                contentItem: StyledText {
                    text: Translation.tr("Back")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.m3colors.m3onSurface
                    horizontalAlignment: Text.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }
        RippleButton {
            id: pinEntry
            buttonRadius: popupBackground.cardOuterRadius
            buttonRadiusPressed: popupBackground.cardPressedRadius
            rippleDuration: 380
            rippleFadeDuration: 240
            colBackground: popupBackground.cardColor
            colBackgroundHover: popupBackground.cardHoverColor
            colRipple: popupBackground.cardRippleColor
            horizontalPadding: 16
            implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
            implicitHeight: 42
            Layout.fillWidth: true
            Layout.bottomMargin: submenu.hasMenuItems ? (popupBackground.groupGap - submenu.spacing) : 0

            Behavior on buttonTopLeftRadius {
                NumberAnimation {
                    duration: 280
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }
            Behavior on buttonTopRightRadius {
                NumberAnimation {
                    duration: 280
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }
            Behavior on buttonBottomLeftRadius {
                NumberAnimation {
                    duration: 280
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }
            Behavior on buttonBottomRightRadius {
                NumberAnimation {
                    duration: 280
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }

            visible: root.trayItemId !== undefined && root.trayItemId.length > 0 && stackView.depth === 1
            releaseAction: () => TrayService.togglePin(root.trayItemId);

            contentItem: StyledText {
                text: TrayService.isPinned(root.trayItemId) ? Translation.tr("Unpin") : Translation.tr("Pin")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.m3colors.m3onSurface
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }

        Repeater {
            id: menuEntriesRepeater
            property bool specialInteractionColumnNeeded: {
                for (let i = 0; i < menuOpener.children.values.length; i++) {
                    if (menuOpener.children.values[i].buttonType !== QsMenuButtonType.None)
                        return true;
                }
                return false;
            }
            model: menuOpener.children
            delegate: SysTrayMenuEntry {
                required property int index
                required property QsMenuEntry modelData
                forceSpecialInteractionColumn: menuEntriesRepeater.specialInteractionColumnNeeded
                menuEntry: modelData

                isFirstInGroup: submenu.isFirstInGroup(index)
                isLastInGroup: submenu.isLastInGroup(index)
                showSeparator: submenu.isVisibleSeparator(index)
                separatorHeight: popupBackground.groupGap - submenu.spacing * 2

                outerRadius: popupBackground.cardOuterRadius
                innerRadius: popupBackground.cardInnerRadius
                pressedRadius: popupBackground.cardPressedRadius
                cardColor: popupBackground.cardColor
                cardHoverColor: popupBackground.cardHoverColor
                cardRippleColor: popupBackground.cardRippleColor

                onDismiss: root.close()
                onOpenSubmenu: handle => {
                    stackView.push(subMenuComponent.createObject(null, {
                        handle: handle,
                        isSubMenu: true
                    }));
                }
            }
        }
    }

    Component {
        id: subMenuComponent
        SubMenu {}
    }
}

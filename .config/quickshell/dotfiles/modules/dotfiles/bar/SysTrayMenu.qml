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

    readonly property real targetMenuWidth: Math.max(popupBackground.minMenuWidth, stackView.implicitWidth) + popupBackground.padding * 2
    readonly property real targetMenuHeight: stackView.implicitHeight + popupBackground.padding * 2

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
        return Math.max(popupBackground.minMenuWidth, result) + popupBackground.padding * 2 + root.padding * 2;
    }

    function open() {
        const wasClosing = root.closing;
        root.closing = false;
        root.visible = true;
        root.menuOpened(root);
        // Prime initial geometry and enter from zero only when not already mid-flight
        if (!wasClosing && !root.isOpen) {
            openSpatial.resetTo(0);
            openEffects.resetTo(0);
            sizeWidthSpring.resetTo(root.targetMenuWidth);
            sizeHeightSpring.resetTo(root.targetMenuHeight);
            root.animateSize = false;
        }
        Qt.callLater(() => {
            if (!root.closing) {
                root.isOpen = true;
                resizeEnableTimer.restart();
            }
        });
    }

    function finishClose() {
        root.visible = false;
        root.closing = false;
        if (stackView.depth > 1)
            stackView.pop(null, StackView.Immediate);
        root.menuClosed();
    }

    function close() {
        if (root.closing || !root.visible)
            return;
        root.closing = true;
        root.isOpen = false;
        root.animateSize = false;
        resizeEnableTimer.stop();
        if (!openEffects.running && openEffects.value <= openEffects.visibilityThreshold)
            root.finishClose();
    }

    // M3 Expressive physics: Default Spatial (380 / 0.8) for menu geometry,
    // Fast Effects (3800 / 1.0) for opacity so fades never overshoot.
    M3Spring {
        id: openSpatial
        preset: "defaultSpatial"
        target: root.isOpen ? 1 : 0
        visibilityThreshold: 0.001
    }

    M3Spring {
        id: openEffects
        preset: "fastEffects"
        target: root.isOpen ? 1 : 0
        visibilityThreshold: 0.005
        onSettled: {
            if (root.closing && !root.isOpen)
                root.finishClose();
        }
    }

    M3Spring {
        id: sizeWidthSpring
        preset: "defaultSpatial"
        target: root.targetMenuWidth
        visibilityThreshold: 0.25
        onTargetChanged: {
            if (!root.animateSize)
                stopAtTarget();
        }
    }

    M3Spring {
        id: sizeHeightSpring
        preset: "defaultSpatial"
        target: root.targetMenuHeight
        visibilityThreshold: 0.25
        onTargetChanged: {
            if (!root.animateSize)
                stopAtTarget();
        }
    }

    Timer {
        id: resizeEnableTimer
        interval: 60
        onTriggered: {
            if (root.isOpen && !root.closing)
                root.animateSize = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.RightButton
        onPressed: event => {
            if ((event.button === Qt.BackButton || event.button === Qt.RightButton) && stackView.depth > 1)
                stackView.popSubmenu();
        }

        Item {
            id: popupContainer
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: root.padding + root.topOffset
            width: popupBackground.width
            height: popupBackground.height
            transformOrigin: Item.Top

            opacity: Math.max(0, Math.min(1, openEffects.value))
            transform: [
                Scale {
                    origin.x: popupContainer.width / 2
                    origin.y: 0
                    xScale: 0.90 + 0.10 * openSpatial.value
                    yScale: 0.78 + 0.22 * openSpatial.value
                },
                Translate {
                    y: -10 * (1 - openSpatial.value)
                }
            ]

            StyledRectangularShadow {
                target: popupBackground
            }

            Rectangle {
                id: popupBackground
                readonly property real padding: 8
                readonly property real minMenuWidth: 210
                readonly property real cardOuterRadius: 16
                readonly property real cardInnerRadius: 4
                readonly property real cardPressedRadius: 14
                readonly property real cardStandalonePressedRadius: 11
                readonly property real groupGap: 10
                readonly property color cardColor: Appearance.m3colors.darkmode
                    ? Appearance.m3colors.m3surfaceContainerHigh
                    : Appearance.m3colors.m3surfaceContainerLowest
                readonly property color cardHoverColor: ColorUtils.mix(cardColor, Appearance.m3colors.m3onSurface, 0.92)
                readonly property color cardRippleColor: ColorUtils.mix(cardColor, Appearance.m3colors.m3onSurface, 0.84)

                width: Math.max(1, sizeWidthSpring.value)
                height: Math.max(1, sizeHeightSpring.value)
                implicitWidth: root.targetMenuWidth
                implicitHeight: root.targetMenuHeight

                color: Appearance.m3colors.darkmode
                    ? ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLow, Appearance.backgroundTransparency)
                    : Appearance.colors.colBackgroundSurfaceContainer
                radius: cardOuterRadius + padding
                clip: true

                StackView {
                    id: stackView
                    property int lastNavDirection: 1 // 1 = push (forward), -1 = pop (back)

                    function pushSubmenu(handle) {
                        lastNavDirection = 1;
                        push(subMenuComponent.createObject(null, {
                            handle: handle,
                            isSubMenu: true,
                            enterFromX: 36
                        }));
                    }

                    function popSubmenu() {
                        if (depth <= 1)
                            return;
                        lastNavDirection = -1;
                        pop();
                    }

                    anchors {
                        fill: parent
                        margins: popupBackground.padding
                    }

                    // Keep exiting item alive long enough for its M3Spring exit to complete;
                    // actual slide/opacity motion is physics-driven inside SubMenu.
                    pushEnter: Transition { PauseAnimation { duration: 1 } }
                    pushExit: Transition { PauseAnimation { duration: 260 } }
                    popEnter: Transition { PauseAnimation { duration: 1 } }
                    popExit: Transition { PauseAnimation { duration: 260 } }

                    implicitWidth: currentItem.implicitWidth
                    implicitHeight: currentItem.implicitHeight

                    initialItem: SubMenu {
                        handle: root.trayItemMenuHandle
                    }
                }
            }
        }
    }

    component SubMenu: ColumnLayout {
        id: submenu
        required property QsMenuHandle handle
        property bool isSubMenu: false
        property real enterFromX: 0
        property real slideTarget: 0
        property real opacityTarget: 1
        property bool _activatedOnce: false

        M3Spring {
            id: slideSpring
            preset: "defaultSpatial"
            target: submenu.slideTarget
            visibilityThreshold: 0.25
        }

        M3Spring {
            id: fadeSpring
            preset: "defaultEffects"
            target: submenu.opacityTarget
            visibilityThreshold: 0.005
        }

        opacity: Math.max(0, Math.min(1, fadeSpring.value))
        transform: Translate {
            x: slideSpring.value
        }

        Component.onCompleted: {
            if (submenu.enterFromX !== 0) {
                slideSpring.resetTo(submenu.enterFromX);
                fadeSpring.resetTo(0);
            }
        }

        StackView.onActivating: {
            if (submenu._activatedOnce) {
                submenu.slideTarget = 0;
                submenu.opacityTarget = 1;
            } else {
                submenu._activatedOnce = true;
            }
        }
        StackView.onDeactivating: {
            submenu.slideTarget = -stackView.lastNavDirection * 36;
            submenu.opacityTarget = 0;
        }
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
                M3Spring {
                    id: backRadiusSpring
                    preset: "fastSpatial"
                    target: backButton.down ? popupBackground.cardStandalonePressedRadius : popupBackground.cardOuterRadius
                    visibilityThreshold: 0.05
                }
                M3Spring {
                    id: backScaleSpring
                    preset: "fastSpatial"
                    target: backButton.down ? 0.985 : 1.0
                    visibilityThreshold: 0.001
                }
                buttonRadius: backRadiusSpring.value
                scale: backScaleSpring.value
                transformOrigin: Item.Center
                rippleDuration: 380
                rippleFadeDuration: 240
                colBackground: popupBackground.cardColor
                colBackgroundHover: popupBackground.cardHoverColor
                colRipple: popupBackground.cardRippleColor
                topInset: 0
                bottomInset: 0
                leftInset: 0
                rightInset: 0
                topPadding: 0
                bottomPadding: 0
                leftPadding: 16
                rightPadding: 16
                implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
                implicitHeight: 42

                downAction: () => stackView.popSubmenu()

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
            M3Spring {
                id: pinRadiusSpring
                preset: "fastSpatial"
                target: pinEntry.down ? popupBackground.cardStandalonePressedRadius : popupBackground.cardOuterRadius
                visibilityThreshold: 0.05
            }
            M3Spring {
                id: pinScaleSpring
                preset: "fastSpatial"
                target: pinEntry.down ? 0.985 : 1.0
                visibilityThreshold: 0.001
            }
            buttonRadius: pinRadiusSpring.value
            scale: pinScaleSpring.value
            transformOrigin: Item.Center
            rippleDuration: 380
            rippleFadeDuration: 240
            colBackground: popupBackground.cardColor
            colBackgroundHover: popupBackground.cardHoverColor
            colRipple: popupBackground.cardRippleColor
            topInset: 0
            bottomInset: 0
            leftInset: 0
            rightInset: 0
            topPadding: 0
            bottomPadding: 0
            leftPadding: 16
            rightPadding: 16
            implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
            implicitHeight: 42
            Layout.fillWidth: true
            Layout.bottomMargin: submenu.hasMenuItems ? (popupBackground.groupGap - submenu.spacing) : 0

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
                onOpenSubmenu: handle => stackView.pushSubmenu(handle)
            }
        }
    }

    Component {
        id: subMenuComponent
        SubMenu {}
    }
}


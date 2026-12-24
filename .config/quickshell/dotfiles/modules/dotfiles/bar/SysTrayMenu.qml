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
        root.visible = true;
        root.menuOpened(root);
    }

    function close() {
        root.visible = false;
        while (stackView.depth > 1)
            stackView.pop();
        root.menuClosed();
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.RightButton
        onPressed: event => {
            if ((event.button === Qt.BackButton || event.button === Qt.RightButton) && stackView.depth > 1)
                stackView.pop();
        }

        StyledRectangularShadow {
            target: popupBackground
            opacity: popupBackground.opacity
        }

        Rectangle {
            id: popupBackground
            readonly property real padding: 8
            readonly property real cardOuterRadius: 16
            readonly property real cardInnerRadius: 4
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
                margins: root.padding
                topMargin: root.padding + root.topOffset
            }

            color: Appearance.m3colors.darkmode
                ? ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLow, Appearance.backgroundTransparency)
                : Appearance.colors.colBackgroundSurfaceContainer
            radius: cardOuterRadius + padding
            clip: true

            opacity: 0
            Component.onCompleted: opacity = 1
            implicitWidth: stackView.implicitWidth + popupBackground.padding * 2
            implicitHeight: stackView.implicitHeight + popupBackground.padding * 2

            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            Behavior on implicitHeight {
                animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
            }
            Behavior on implicitWidth {
                animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
            }

            StackView {
                id: stackView
                anchors {
                    fill: parent
                    margins: popupBackground.padding
                }
                pushEnter: NoAnim {}
                pushExit: NoAnim {}
                popEnter: NoAnim {}
                popExit: NoAnim {}

                implicitWidth: currentItem.implicitWidth
                implicitHeight: currentItem.implicitHeight

                initialItem: SubMenu {
                    handle: root.trayItemMenuHandle
                }
            }
        }
    }

    component NoAnim: Transition {
        NumberAnimation {
            duration: 0
        }
    }

    component SubMenu: ColumnLayout {
        id: submenu
        required property QsMenuHandle handle
        property bool isSubMenu: false
        property bool shown: false
        opacity: shown ? 1 : 0

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        Component.onCompleted: shown = true
        StackView.onActivating: shown = true
        StackView.onDeactivating: shown = false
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
                colBackground: popupBackground.cardColor
                colBackgroundHover: popupBackground.cardHoverColor
                colRipple: popupBackground.cardRippleColor
                horizontalPadding: 16
                implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
                implicitHeight: 42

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
            colBackground: popupBackground.cardColor
            colBackgroundHover: popupBackground.cardHoverColor
            colRipple: popupBackground.cardRippleColor
            horizontalPadding: 16
            implicitWidth: contentItem.implicitWidth + horizontalPadding * 2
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

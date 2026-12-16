pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

Item { // Player instance
    id: root
    required property MprisPlayer player
    property string trackKey: ""
    // Some players send an empty art URL mid-track (#3580); keep the last real one per track.
    property string lastArtUrl: ""
    property string activeRequestKey: ""
    property string lastGoodArtPath: "" // stays until the next cover is ready
    readonly property color artDominantColor: root.displayedArtFilePath.length > 0
        ? (ColorUtils.mix((colorQuantizer?.colors[0] ?? Appearance.colors.colPrimary), Appearance.colors.colPrimaryContainer, 0.8) || Appearance.m3colors.m3secondaryContainer)
        : Appearance.m3colors.m3secondaryContainer
    property real radius
    // Some streams report a bogus length (YouTube sends ~2^63 ns); treat it as unknown.
    readonly property real length: (root.player?.length > 0 && root.player.length < 86400)
        ? root.player.length : 0

    readonly property bool artIsLocalFile: root.lastArtUrl.startsWith("file://") || root.lastArtUrl.startsWith("/")
    // Cached copy wins over the direct path: Firefox hands out temp files and
    // deletes them seconds later, so showing the temp file directly loses the cover.
    readonly property string displayedArtFilePath: root.lastGoodArtPath.length > 0
        ? root.lastGoodArtPath
        : (root.artIsLocalFile
            ? (root.lastArtUrl.startsWith("/") ? "file://" + root.lastArtUrl : root.lastArtUrl)
            : "")

    // MPRIS sends no position signal; sample it often enough for the bar to move
    // smoothly. Quickshell extrapolates position between the player's own updates,
    // so a local read is cheap and already correct.
    property real displayPosition: 0
    property bool seeking: false

    function syncPosition() {
        root.displayPosition = Math.max(0, root.player?.position ?? 0);
    }

    function syncCover() {
        const p = root.player;
        const rawTitle = p?.trackTitle ?? "";
        const rawArtist = p?.trackArtist ?? "";
        const rawAlbum = p?.trackAlbum ?? "";
        const currentTrackKey = `${rawTitle}\0${rawArtist}\0${rawAlbum}`;
        const isNewTrack = currentTrackKey !== root.trackKey;
        const currentArt = p?.trackArtUrl ?? "";

        if (isNewTrack) {
            root.trackKey = currentTrackKey;
            root.lastArtUrl = currentArt;
            root.activeRequestKey = "";
            if (currentArt === "")
                root.lastGoodArtPath = "";
        } else if (currentArt !== "") {
            root.lastArtUrl = currentArt;
        }

        if (root.lastArtUrl !== "") {
            fallbackTimer.stop();
            root.activeRequestKey = root.lastArtUrl;
            const cached = MprisController.requestArt(root.lastArtUrl);
            if (cached !== "") {
                root.lastGoodArtPath = cached;
            } else if (isNewTrack) {
                root.lastGoodArtPath = "";
            }
            return;
        }

        if (p && rawTitle !== "" && (rawArtist !== "" || rawAlbum !== "")) {
            const metaKey = MprisController.metaKeyFor(rawTitle, rawArtist, rawAlbum);
            root.activeRequestKey = metaKey;
            const cachedMeta = MprisController.cachedArtMap[metaKey] ?? "";
            if (cachedMeta !== "") {
                fallbackTimer.stop();
                root.lastGoodArtPath = cachedMeta;
            } else {
                fallbackTimer.restart();
            }
        } else {
            fallbackTimer.stop();
            root.activeRequestKey = "";
            root.lastGoodArtPath = "";
        }
    }

    Timer {
        id: fallbackTimer
        interval: 600
        repeat: false
        onTriggered: {
            const p = root.player;
            if (!p || (p.trackArtUrl ?? "") !== "")
                return;
            const title = p.trackTitle ?? "";
            const artist = p.trackArtist ?? "";
            const album = p.trackAlbum ?? "";
            if (title === "" || (artist === "" && album === ""))
                return;
            const cached = MprisController.requestMetadataArt(title, artist, album);
            if (cached !== "" && root.activeRequestKey === MprisController.metaKeyFor(title, artist, album))
                root.lastGoodArtPath = cached;
        }
    }

    Timer {
        running: (root.player?.isPlaying ?? false) && !root.seeking
        interval: 100
        repeat: true
        onTriggered: root.syncPosition()
    }

    Connections {
        target: root.player
        function onPositionChanged() { root.syncPosition() }
        function onIsPlayingChanged() { root.syncPosition() }
        function onReady() { root.syncCover() }
        function onTrackChanged() {
            root.syncCover();
            root.syncPosition();
        }
        function onPostTrackChanged() { root.syncCover() }
        function onTrackTitleChanged() { root.syncCover() }
        function onTrackArtUrlChanged() { root.syncCover() }
    }

    Connections {
        target: MprisController
        function onArtReady(requestKey, fileUrl) {
            if (requestKey === root.activeRequestKey)
                root.lastGoodArtPath = fileUrl;
        }
    }

    Component.onCompleted: {
        root.syncCover();
        root.syncPosition();
    }

    ColorQuantizer {
        id: colorQuantizer
        source: root.displayedArtFilePath
        depth: 0 // 2^0 = 1 color
        rescaleSize: 1 // Rescale to 1x1 pixel for faster processing
    }

    property QtObject blendedColors: AdaptedMaterialScheme {
        color: artDominantColor
    }

    StyledRectangularShadow {
        target: background
    }
    Rectangle { // Background
        id: background
        anchors.fill: parent
        anchors.margins: Appearance.sizes.elevationMargin
        color: ColorUtils.applyAlpha(blendedColors.colLayer0, 1)
        radius: root.radius

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: background.width
                height: background.height
                radius: background.radius
            }
        }

        StyledImage {
            id: blurredArt
            anchors.fill: parent
            source: root.displayedArtFilePath
            fillMode: Image.PreserveAspectCrop
            cache: false
            antialiasing: true
            asynchronous: true

            layer.enabled: true
            layer.effect: StyledBlurEffect {
                source: blurredArt
            }

            Rectangle {
                anchors.fill: parent
                color: ColorUtils.transparentize(blendedColors.colLayer0, 0.3)
                radius: root.radius
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 13
            spacing: 15

            Rectangle { // Art background
                id: artBackground
                Layout.fillHeight: true
                implicitWidth: height
                radius: Appearance.rounding.verysmall
                color: ColorUtils.transparentize(blendedColors.colLayer1, 0.5)

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: artBackground.width
                        height: artBackground.height
                        radius: artBackground.radius
                    }
                }

                StyledImage { // Art image
                    id: mediaArt
                    property int size: parent.height
                    anchors.fill: parent

                    source: root.displayedArtFilePath
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    antialiasing: true

                    width: size
                    height: size
                }

                // The player may send no art at all (e.g. YouTube in Firefox);
                // show a note instead of an empty grey box.
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: mediaArt.status !== Image.Ready
                    text: "music_note"
                    iconSize: 32
                    color: blendedColors.colOnLayer1
                }
            }

            ColumnLayout { // Info & controls
                Layout.fillHeight: true
                spacing: 2

                StyledText {
                    id: trackTitle
                    Layout.fillWidth: true
                    font.pixelSize: Appearance.font.pixelSize.large
                    color: blendedColors.colOnLayer0
                    elide: Text.ElideRight
                    text: StringUtils.cleanMusicTitle(root.player?.trackTitle) || "Untitled"
                    animateChange: true
                    animationDistanceX: 6
                    animationDistanceY: 0
                }
                StyledText {
                    id: trackArtist
                    Layout.fillWidth: true
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: blendedColors.colSubtext
                    elide: Text.ElideRight
                    text: root.player?.trackArtist
                    animateChange: true
                    animationDistanceX: 6
                    animationDistanceY: 0
                }
                Item { Layout.fillHeight: true }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: trackTime.implicitHeight + sliderRow.implicitHeight

                    StyledText {
                        id: trackTime
                        anchors.bottom: sliderRow.top
                        anchors.bottomMargin: 5
                        anchors.left: parent.left
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: blendedColors.colSubtext
                        elide: Text.ElideRight
                        text: root.length > 0
                            ? `${StringUtils.friendlyTimeForSeconds(root.displayPosition)} / ${StringUtils.friendlyTimeForSeconds(root.length)}`
                            : StringUtils.friendlyTimeForSeconds(root.displayPosition)
                    }
                    RowLayout {
                        id: sliderRow
                        anchors {
                            bottom: parent.bottom
                            left: parent.left
                            right: parent.right
                        }
                        TrackChangeButton {
                            blendedColors: root.blendedColors
                            iconName: "skip_previous"
                            downAction: () => root.player?.previous()
                        }
                        Item {
                            id: progressBarContainer
                            Layout.fillWidth: true
                            implicitHeight: Math.max(sliderLoader.implicitHeight, progressBarLoader.implicitHeight)

                            Loader {
                                id: sliderLoader
                                anchors.fill: parent
                                active: root.player?.canSeek ?? false
                                sourceComponent: StyledSlider { 
                                    configuration: StyledSlider.Configuration.Wavy
                                    highlightColor: blendedColors.colPrimary
                                    trackColor: blendedColors.colSecondaryContainer
                                    handleColor: blendedColors.colPrimary
                                    value: root.length > 0 ? root.displayPosition / root.length : 0
                                    onPressedChanged: {
                                        root.seeking = pressed;
                                        if (!pressed)
                                            root.syncPosition();
                                    }
                                    onMoved: {
                                        if (root.length > 0) {
                                            root.displayPosition = value * root.length;
                                            root.player.position = root.displayPosition;
                                        }
                                    }
                                }
                            }

                            Loader {
                                id: progressBarLoader
                                anchors {
                                    verticalCenter: parent.verticalCenter
                                    left: parent.left
                                    right: parent.right
                                }
                                active: !(root.player?.canSeek ?? false)
                                sourceComponent: StyledProgressBar { 
                                    wavy: root.player?.isPlaying
                                    highlightColor: blendedColors.colPrimary
                                    trackColor: blendedColors.colSecondaryContainer
                                    value: root.length > 0 ? root.displayPosition / root.length : 0
                                }
                            }

                            
                        }
                        TrackChangeButton {
                            blendedColors: root.blendedColors
                            iconName: "skip_next"
                            downAction: () => root.player?.next()
                        }
                    }

                    RippleButton {
                        id: playPauseButton
                        anchors.right: parent.right
                        anchors.bottom: sliderRow.top
                        anchors.bottomMargin: 5
                        property real size: 44
                        implicitWidth: size
                        implicitHeight: size
                        downAction: () => root.player.togglePlaying();

                        buttonRadius: root.player?.isPlaying ? Appearance?.rounding.normal : size / 2
                        colBackground: root.player?.isPlaying ? blendedColors.colPrimary : blendedColors.colSecondaryContainer
                        colBackgroundHover: root.player?.isPlaying ? blendedColors.colPrimaryHover : blendedColors.colSecondaryContainerHover
                        colRipple: root.player?.isPlaying ? blendedColors.colPrimaryActive : blendedColors.colSecondaryContainerActive

                        contentItem: MaterialSymbol {
                            iconSize: Appearance.font.pixelSize.huge
                            fill: 1
                            horizontalAlignment: Text.AlignHCenter
                            color: root.player?.isPlaying ? blendedColors.colOnPrimary : blendedColors.colOnSecondaryContainer
                            text: root.player?.isPlaying ? "pause" : "play_arrow"

                            Behavior on color {
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }
                        }
                    }
                }
            }
        }
    }
}

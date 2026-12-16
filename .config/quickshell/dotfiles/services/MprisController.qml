pragma Singleton
pragma ComponentBehavior: Bound

// From https://git.outfoxxed.me/outfoxxed/nixnew
// It does not have a license, but the author is okay with redistribution.

import QtQml.Models
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.modules.common

/**
 * A service that provides easy access to the active Mpris player.
 */
Singleton {
	id: root;
	property list<MprisPlayer> players: Mpris.players.values.filter(player => isRealPlayer(player));
	property MprisPlayer trackedPlayer: null;
	property MprisPlayer activePlayer: trackedPlayer ?? Mpris.players.values[0] ?? null;
	signal trackChanged(reverse: bool);

	property bool __reverse: false;

	property var activeTrack: ({
		uniqueId: 0,
		artUrl: "",
		rawArtUrl: "",
		artRequestKey: "",
		rawTitle: "",
		rawArtist: "",
		rawAlbum: "",
		title: "",
		artist: "",
		album: "",
	});

	readonly property string coverScriptPath: `${Directories.scriptPath}/images/fetch-cover.py`
	property var cachedArtMap: ({})
	property var failedLookupMap: ({})
	property var artQueue: []
	property var activeArtJob: null

	signal artReady(string requestKey, string fileUrl)
	signal artFailed(string requestKey)

	function metaKeyFor(title, artist, album) {
		return `meta:${artist ?? ""}\0${album ?? ""}\0${title ?? ""}`;
	}

	function pumpArtQueue() {
		if (artCacher.running || root.artQueue.length === 0)
			return;
		const next = root.artQueue.shift();
		root.activeArtJob = next;
		artCacher.command = next.args;
		artCacher.running = true;
	}

	function enqueueArtJob(key, target, args) {
		if (root.activeArtJob?.key === key || root.artQueue.some(j => j.key === key))
			return;
		root.artQueue.push({ key: key, target: target, args: args });
		root.pumpArtQueue();
	}

	// Cache every cover locally: players like Firefox delete temp files right after
	// emitting them, and HTTP covers may fail Qt's direct loader or rate-limit.
	function requestArt(src) {
		if (!src || src.length === 0)
			return "";
		if (src.includes(Directories.coverArt))
			return src.startsWith("/") ? "file://" + src : src;
		const target = Directories.coverArt + "/" + Qt.md5(src);
		enqueueArtJob(src, target, ["python3", root.coverScriptPath, "--url", src, "--target", target]);
		return root.cachedArtMap[src] ?? "";
	}

	function requestMetadataArt(title, artist, album) {
		if (!title || (!artist && !album))
			return "";
		const key = metaKeyFor(title, artist, album);
		if (root.cachedArtMap[key])
			return root.cachedArtMap[key];
		const lastFail = root.failedLookupMap[key];
		if (lastFail && (Date.now() - lastFail) < 300000)
			return "";
		const target = Directories.coverArt + "/meta_" + Qt.md5(key);
		enqueueArtJob(key, target, [
			"python3", root.coverScriptPath, "--lookup",
			"--title", title ?? "",
			"--artist", artist ?? "",
			"--album", album ?? "",
			"--target", target,
		]);
		return "";
	}

	Process {
		id: artCacher
		onExited: (exitCode, exitStatus) => {
			const job = root.activeArtJob;
			root.activeArtJob = null;
			if (job) {
				if (exitCode === 0) {
					const fileUrl = "file://" + job.target;
					const nextMap = Object.assign({}, root.cachedArtMap);
					nextMap[job.key] = fileUrl;
					const keys = Object.keys(nextMap);
					if (keys.length > 32)
						delete nextMap[keys[0]];
					root.cachedArtMap = nextMap;
					if (root.activeTrack?.artRequestKey === job.key)
						root.activeTrack = Object.assign({}, root.activeTrack, { artUrl: fileUrl });
					root.artReady(job.key, fileUrl);
				} else {
					if (job.key.startsWith("meta:")) {
						const nextFail = Object.assign({}, root.failedLookupMap);
						nextFail[job.key] = Date.now();
						const fKeys = Object.keys(nextFail);
						if (fKeys.length > 32)
							delete nextFail[fKeys[0]];
						root.failedLookupMap = nextFail;
					}
					root.artFailed(job.key);
				}
			}
			root.pumpArtQueue();
		}
	}

	Timer {
		id: fallbackLookupTimer
		interval: 600
		repeat: false
		onTriggered: {
			const p = root.activePlayer;
			if (!p || (p.trackArtUrl ?? "") !== "")
				return;
			const title = p.trackTitle ?? "";
			const artist = p.trackArtist ?? "";
			const album = p.trackAlbum ?? "";
			if (title === "" || (artist === "" && album === ""))
				return;
			const cached = root.requestMetadataArt(title, artist, album);
			if (cached !== "" && root.activeTrack?.artRequestKey === root.metaKeyFor(title, artist, album))
				root.activeTrack = Object.assign({}, root.activeTrack, { artUrl: cached });
		}
	}

	readonly property bool hasActivePlasmaIntegration: Mpris.players.values.some(
		p => p.dbusName?.startsWith('org.mpris.MediaPlayer2.plasma-browser-integration')
	)
	function isRealPlayer(player) {
        if (!Config.options.media.filterDuplicatePlayers) {
            return true;
        }
        return (
            // Remove native browser buses only if plasma-browser-integration is actually active on D-Bus
            !(hasActivePlasmaIntegration && player.dbusName.startsWith('org.mpris.MediaPlayer2.firefox')) && !(hasActivePlasmaIntegration && player.dbusName.startsWith('org.mpris.MediaPlayer2.chromium')) &&
            // playerctld just copies other buses and we don't need duplicates
            !player.dbusName?.startsWith('org.mpris.MediaPlayer2.playerctld') &&
            // Non-instance mpd bus
            !(player.dbusName?.endsWith('.mpd') && !player.dbusName.endsWith('MediaPlayer2.mpd')));
    }

	// Original stuff from fox below
	Instantiator {
		model: Mpris.players;

		Connections {
			required property MprisPlayer modelData;
			target: modelData;

			Component.onCompleted: {
				if (root.trackedPlayer == null || modelData.isPlaying) {
					root.trackedPlayer = modelData;
				}
			}

			Component.onDestruction: {
				if (root.trackedPlayer == null || !root.trackedPlayer.isPlaying) {
					for (const player of Mpris.players.values) {
						if (player.playbackState.isPlaying) {
							root.trackedPlayer = player;
							break;
						}
					}

					if (trackedPlayer == null && Mpris.players.values.length != 0) {
						trackedPlayer = Mpris.players.values[0];
					}
				}
			}

			function onPlaybackStateChanged() {
				if (root.trackedPlayer !== modelData) root.trackedPlayer = modelData;
			}
		}
	}

	Connections {
		target: activePlayer

		function onReady() {
			root.updateTrack();
		}

		function onPostTrackChanged() {
			root.updateTrack();
		}

		function onTrackTitleChanged() {
			root.updateTrack();
		}

		function onTrackArtUrlChanged() {
			// Some players (and Cantata) briefly send an empty art URL after a cover
			// update; ignore those so the previous cover stays on screen instead of
			// disappearing (#3580).
			const newUrl = root.activePlayer?.trackArtUrl ?? "";
			if (!newUrl)
				return;
			if (newUrl !== root.activeTrack?.rawArtUrl) {
				// cantata likes to send cover updates *BEFORE* updating the track info.
				// as such, art url changes shouldn't be able to break the reverse animation
				const r = root.__reverse;
				root.updateTrack();
				root.__reverse = r;
			}
		}
	}

	Component.onCompleted: this.updateTrack();
	onActivePlayerChanged: this.updateTrack();

	function updateTrack() {
		const p = this.activePlayer;
		const rawTitle = p?.trackTitle ?? "";
		const rawArtist = p?.trackArtist ?? "";
		const rawAlbum = p?.trackAlbum ?? "";
		const newArtUrl = p?.trackArtUrl ?? "";
		const uid = p?.uniqueId ?? 0;

		const sameTrack = this.activeTrack
			&& uid === this.activeTrack.uniqueId
			&& rawTitle === this.activeTrack.rawTitle
			&& rawArtist === this.activeTrack.rawArtist
			&& rawAlbum === this.activeTrack.rawAlbum;

		// Keep the last known cover when a player sends an empty art URL mid-track (#3580).
		let effectiveRawArt = newArtUrl;
		if (effectiveRawArt === "" && sameTrack)
			effectiveRawArt = this.activeTrack.rawArtUrl ?? "";

		let displayArt = "";
		let requestKey = "";

		if (effectiveRawArt !== "") {
			fallbackLookupTimer.stop();
			requestKey = effectiveRawArt;
			const cached = this.requestArt(effectiveRawArt);
			if (cached !== "") {
				displayArt = cached;
			} else if (effectiveRawArt.startsWith("file://") || effectiveRawArt.startsWith("/")) {
				displayArt = effectiveRawArt.startsWith("/") ? "file://" + effectiveRawArt : effectiveRawArt;
			} else if (sameTrack && this.activeTrack.artUrl) {
				displayArt = this.activeTrack.artUrl;
			}
		} else if (sameTrack && this.activeTrack.artUrl) {
			displayArt = this.activeTrack.artUrl;
			requestKey = this.activeTrack.artRequestKey;
		} else if (p && rawTitle !== "" && (rawArtist !== "" || rawAlbum !== "")) {
			const metaKey = this.metaKeyFor(rawTitle, rawArtist, rawAlbum);
			requestKey = metaKey;
			const cachedMeta = this.cachedArtMap[metaKey] ?? "";
			if (cachedMeta !== "") {
				fallbackLookupTimer.stop();
				displayArt = cachedMeta;
			} else {
				fallbackLookupTimer.restart();
			}
		} else {
			fallbackLookupTimer.stop();
		}

		const changed = !sameTrack
			|| displayArt !== this.activeTrack.artUrl
			|| effectiveRawArt !== this.activeTrack.rawArtUrl
			|| requestKey !== this.activeTrack.artRequestKey;

		this.activeTrack = {
			uniqueId: uid,
			artUrl: displayArt,
			rawArtUrl: effectiveRawArt,
			artRequestKey: requestKey,
			rawTitle: rawTitle,
			rawArtist: rawArtist,
			rawAlbum: rawAlbum,
			title: rawTitle || Translation.tr("Unknown Title"),
			artist: rawArtist || Translation.tr("Unknown Artist"),
			album: rawAlbum || Translation.tr("Unknown Album"),
		};

		if (!sameTrack || changed)
			this.trackChanged(__reverse);
		this.__reverse = false;
	}

	property bool isPlaying: this.activePlayer && this.activePlayer.isPlaying;
	property bool canTogglePlaying: this.activePlayer?.canTogglePlaying ?? false;
	function togglePlaying() {
		if (this.canTogglePlaying) this.activePlayer.togglePlaying();
	}

	property bool canGoPrevious: this.activePlayer?.canGoPrevious ?? false;
	function previous() {
		if (this.canGoPrevious) {
			this.__reverse = true;
			this.activePlayer.previous();
		}
	}

	property bool canGoNext: this.activePlayer?.canGoNext ?? false;
	function next() {
		if (this.canGoNext) {
			this.__reverse = false;
			this.activePlayer.next();
		}
	}

	property bool canChangeVolume: this.activePlayer && this.activePlayer.volumeSupported && this.activePlayer.canControl;

	property bool loopSupported: this.activePlayer && this.activePlayer.loopSupported && this.activePlayer.canControl;
	property var loopState: this.activePlayer?.loopState ?? MprisLoopState.None;
	function setLoopState(loopState: var) {
		if (this.loopSupported) {
			this.activePlayer.loopState = loopState;
		}
	}

	property bool shuffleSupported: this.activePlayer && this.activePlayer.shuffleSupported && this.activePlayer.canControl;
	property bool hasShuffle: this.activePlayer?.shuffle ?? false;
	function setShuffle(shuffle: bool) {
		if (this.shuffleSupported) {
			this.activePlayer.shuffle = shuffle;
		}
	}

	function setActivePlayer(player: MprisPlayer) {
		const targetPlayer = player ?? Mpris.players[0];
		console.log(`[Mpris] Active player ${targetPlayer} << ${activePlayer}`)

		if (targetPlayer && this.activePlayer) {
			this.__reverse = Mpris.players.indexOf(targetPlayer) < Mpris.players.indexOf(this.activePlayer);
		} else {
			// always animate forward if going to null
			this.__reverse = false;
		}

		this.trackedPlayer = targetPlayer;
	}

	IpcHandler {
		target: "mpris"

		function pauseAll(): void {
			for (const player of Mpris.players.values) {
				if (player.canPause) player.pause();
			}
		}

		function playPause(): void { root.togglePlaying(); }
		function previous(): void { root.previous(); }
		function next(): void { root.next(); }
	}
}

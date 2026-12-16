pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * File index for the launcher: `rg --files` over the home directory (shallow,
 * no hidden files) plus ~/.config. Refreshed when the launcher opens and the
 * index is older than a minute.
 */
Singleton {
    id: root

    property var entries: []
    property var prepared: []
    property real lastScan: 0
    readonly property string home: FileUtils.trimFileProtocol(Directories.home).replace(/\/+$/, "")

    function refreshIfStale() {
        if (scanProc.running) return;
        if (root.entries.length > 0 && Date.now() - root.lastScan < 60000) return;
        scanProc.buffer = [];
        scanProc.running = true;
    }

    // threshold: fuzzysort score in 0..1; scattered-letter matches score around 0.3.
    function query(search, limit, threshold = 0.5) {
        const q = (search ?? "").trim();
        if (q.length === 0) return [];
        evictTimer.restart();
        return Fuzzy.go(q, root.prepared, { key: "key", limit: limit, threshold: threshold }).map(r => r.obj.entry);
    }

    function clearCache() {
        root.entries = [];
        root.prepared = [];
        root.lastScan = 0;
        Qt.callLater(gc);
    }

    Timer {
        id: evictTimer
        interval: 120000
        repeat: false
        onTriggered: {
            if (!GlobalStates.overviewOpen)
                root.clearCache();
        }
    }

    Process {
        id: scanProc
        property list<string> buffer: []
        command: ["bash", "-c",
            'cd "$HOME" && { rg --files --max-depth 5 -g "!node_modules" -g "!target" . ; '
            + 'rg --files --hidden --max-depth 4 -g "!.git" -g "!*cache*" -g "!*Cache*" .config ; } 2>/dev/null '
            + '| sed "s|^\\./||" | sort -u | head -n 2000']
        stdout: SplitParser {
            onRead: line => scanProc.buffer.push(line)
        }
        onExited: {
            const list = scanProc.buffer.map(rel => {
                const slash = rel.lastIndexOf("/");
                return {
                    path: `${root.home}/${rel}`,
                    name: rel.slice(slash + 1),
                    dir: slash > 0 ? `~/${rel.slice(0, slash)}` : "~"
                };
            });
            scanProc.buffer = [];
            root.entries = list;
            root.prepared = list.map(e => ({ key: Fuzzy.prepare(e.name), entry: e }));
            root.lastScan = Date.now();
            evictTimer.restart();
        }
    }
}

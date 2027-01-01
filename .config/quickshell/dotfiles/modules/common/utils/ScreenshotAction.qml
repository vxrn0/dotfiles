pragma ComponentBehavior: Bound
pragma Singleton
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import Qt.labs.synchronizer
import Quickshell

Singleton {
    id: root

    enum Action {
        Copy,
        Edit,
        Search,
        CharRecognition,
        Record,
        RecordWithSound
    }

    property string imageSearchEngineBaseUrl: Config.options.search.imageSearch.imageSearchEngineBaseUrl
    property string lensUploadEndpoint: "https://lens.google.com/v3/upload"

    function getCommand(x, y, width, height, screenshotPath, action, saveDir = "") {
        // Set command for action
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(width);
        const rh = Math.round(height);
        const escapedPath = StringUtils.shellSingleQuoteEscape(screenshotPath);
        const cropBase = `magick ${escapedPath} `
            + `-crop ${rw}x${rh}+${rx}+${ry} +repage`
        const cropToStdout = `${cropBase} -`
        const cropInPlace = `${cropBase} '${escapedPath}'`
        const cleanup = `rm -f '${escapedPath}'`
        const slurpRegion = `${rx},${ry} ${rw}x${rh}`
        // Submit directly from the user's browser so Google receives matching session cookies.
        const lensUploadCmd = `html="$(mktemp --suffix=.html /tmp/lens-XXXXXX)" && { `
            + `printf '%s' '<!doctype html><meta charset="utf-8"><title>Google Lens</title><body style="font:14px system-ui;display:grid;place-items:center;height:100vh;margin:0">Uploading to Google Lens...<form id="f" method="POST" enctype="multipart/form-data" action="${root.lensUploadEndpoint}" hidden><input type="file" name="encoded_image" id="i"></form><script>const b="'; `
            + `base64 -w0 '${escapedPath}'; `
            + `printf '%s' '";const s=atob(b),a=new Uint8Array(s.length);for(let k=0;k<s.length;k++)a[k]=s.charCodeAt(k);const d=new DataTransfer();d.items.add(new File([a],"lens.jpg",{type:"image/jpeg"}));document.getElementById("i").files=d.files;document.getElementById("f").submit();</script></body>'; `
            + `} > "$html" && xdg-open "$html"; [ -n "$html" ] && nohup bash -c 'sleep 15; rm -f "$1"' _ "$html" >/dev/null 2>&1 &`
        const annotationCommand = `${Config.options.regionSelector.annotation.useSatty ? "satty" : "swappy"} -f -`;
        switch (action) {
            case ScreenshotAction.Action.Copy:
                if (saveDir === "") {
                    // not saving the screenshot, just copy to clipboard
                    return ["bash", "-c", `${cropToStdout} | wl-copy && ${cleanup}`]
                    break;
                }
                return [
                    "bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(saveDir)}' && \
                    saveFileName="screenshot-$(date '+%Y-%m-%d_%H.%M.%S').png" && \
                    savePath="${saveDir}/$saveFileName" && \
                    ${cropToStdout} | tee >(wl-copy) > "$savePath" && \
                    ${cleanup}`
                ]

                break;
            case ScreenshotAction.Action.Edit:
                return ["bash", "-c", `${cropToStdout} | ${annotationCommand} && ${cleanup}`]
                break;
            case ScreenshotAction.Action.Search:
                return ["bash", "-c", `trap "${cleanup}" EXIT; ${cropBase} -quality 88 jpg:'${escapedPath}' && ${lensUploadCmd}`]
                break;
            case ScreenshotAction.Action.CharRecognition:
                return ["bash", "-c", `${cropInPlace} && tesseract '${escapedPath}' stdout -l $(tesseract --list-langs | awk 'NR>1{print $1}' | tr '\\n' '+' | sed 's/\\+$/\\n/') | wl-copy && ${cleanup}`]
                break;
            case ScreenshotAction.Action.Record:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${slurpRegion}'`]
                break;
            case ScreenshotAction.Action.RecordWithSound:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${slurpRegion}' --sound`]
                break;
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                return;
        }
    }
}

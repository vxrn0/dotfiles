import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.models.hyprland
import qs.services

QuickToggleModel {
    id: root
    name: Translation.tr("Game mode")
    toggled: !confOpt.value
    icon: "sports_esports"

    readonly property string gpuScriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/gamemode-gpu.sh`)

    mainAction: () => {
        // Do not assign toggled here: it is bound to confOpt and the assignment broke
        // the binding, so the toggle stopped following the real Hyprland state.
        if (confOpt.value) {
            HyprlandConfig.setMany({
                "animations:enabled": 0,
                "decoration:shadow:enabled": 0,
                "decoration:blur:enabled": 0,
                "decoration:dim_inactive": 0,
                "general:gaps_in": 0,
                "general:gaps_out": 0,
                "general:border_size": 1,
                "decoration:rounding": 0,
                "general:allow_tearing": 1
            });
            Quickshell.execDetached([root.gpuScriptPath, "on"]);
        } else {
            HyprlandConfig.resetMany([ //
                "animations:enabled", //
                "decoration:shadow:enabled", //
                "decoration:blur:enabled", //
                "decoration:dim_inactive", //
                "general:gaps_in", //
                "general:gaps_out", //
                "general:border_size", //
                "decoration:rounding", //
                "general:allow_tearing", //
            ]);
            Quickshell.execDetached([root.gpuScriptPath, "off"]);
        }
    }

    HyprlandConfigOption {
        id: confOpt
        key: "animations:enabled"
    }

    tooltipText: Translation.tr("Game mode")
}

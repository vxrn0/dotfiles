#!/usr/bin/env bash
# Sync Hex dictation language with the active Hyprland keyboard layout.
set -u

command -v hex >/dev/null 2>&1 || exit 0
command -v socat >/dev/null 2>&1 || exit 0

sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-}/.socket2.sock"
[ -S "$sock" ] || exit 0

last_lang=""

sync_lang() {
    local keymap="$1"
    local lang=""
    case "$keymap" in
        *Russian*) lang="ru" ;;
        *English*) lang="en" ;;
        *) return 0 ;;
    esac
    [ "$lang" = "$last_lang" ] && return 0
    last_lang="$lang"
    hex model use nemotron_3_5_asr --language "$lang" >/dev/null 2>&1 &
}

# Initial sync from main keyboard
if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    init_keymap="$(hyprctl devices -j 2>/dev/null | jq -r '.keyboards[] | select(.main == true) | .active_keymap' | head -n1)"
    [ -n "$init_keymap" ] && sync_lang "$init_keymap"
fi

socat -U - "UNIX-CONNECT:$sock" | while IFS= read -r line; do
    case "$line" in
        activelayout\>\>*)
            keymap="${line#*,}"
            sync_lang "$keymap"
            ;;
    esac
done

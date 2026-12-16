#!/usr/bin/env bash
# Free GPU/VRAM resources when Game Mode is enabled and restore them when disabled.
set -u

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/dotfiles-gamemode"
STATE_FILE="$STATE_DIR/state"
LOCK_FILE="$STATE_DIR/lock"

mkdir -p "$STATE_DIR"
exec 9>"$LOCK_FILE"
flock -w 15 9 || exit 1

kill_mpvpaper() {
    pkill -x mpvpaper 2>/dev/null || true
    for _ in $(seq 1 30); do
        pgrep -x mpvpaper >/dev/null 2>&1 || return 0
        sleep 0.1
    done
    pkill -9 -x mpvpaper 2>/dev/null || true
}

sync_hex_layout() {
    command -v hex >/dev/null 2>&1 || return 0
    command -v hyprctl >/dev/null 2>&1 || return 0
    command -v jq >/dev/null 2>&1 || return 0

    local keymap lang=""
    keymap="$(hyprctl devices -j 2>/dev/null | jq -r '.keyboards[] | select(.main == true) | .active_keymap' | head -n1)"
    case "$keymap" in
        *Russian*) lang="ru" ;;
        *English*) lang="en" ;;
        *) return 0 ;;
    esac
    hex model use nemotron_3_5_asr --language "$lang" >/dev/null 2>&1 9>&- &
}

enable_gamemode() {
    if [ ! -f "$STATE_FILE" ]; then
        local hex_active=0 mpvpaper_active=0 snowhush_active=0

        if systemctl --user is-active --quiet hex.service 2>/dev/null; then
            hex_active=1
        fi
        if pgrep -x mpvpaper >/dev/null 2>&1; then
            mpvpaper_active=1
        fi
        if pgrep -x snowhush >/dev/null 2>&1; then
            snowhush_active=1
        fi

        printf 'hex_active=%d\nmpvpaper_active=%d\nsnowhush_active=%d\n' \
            "$hex_active" "$mpvpaper_active" "$snowhush_active" > "$STATE_FILE"
    fi

    systemctl --user stop hex.service >/dev/null 2>&1 || true
    kill_mpvpaper
    pkill -x snowhush 2>/dev/null || true
}

disable_gamemode() {
    local hex_active=0 mpvpaper_active=0 snowhush_active=0
    local restore_script="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/custom/scripts/__restore_video_wallpaper.sh"

    if [ -f "$STATE_FILE" ]; then
        while IFS='=' read -r k v; do
            case "$k" in
                hex_active) hex_active="$v" ;;
                mpvpaper_active) mpvpaper_active="$v" ;;
                snowhush_active) snowhush_active="$v" ;;
            esac
        done < "$STATE_FILE"
        rm -f "$STATE_FILE"
    fi

    if [ "$hex_active" = "1" ]; then
        systemctl --user start hex.service >/dev/null 2>&1 || true
        sync_hex_layout
    fi

    if [ "$mpvpaper_active" = "1" ] && [ -x "$restore_script" ] && ! pgrep -x mpvpaper >/dev/null 2>&1; then
        "$restore_script" >/dev/null 2>&1 9>&- &
    fi

    if [ "$snowhush_active" = "1" ] && command -v snowhush >/dev/null 2>&1; then
        if ! pgrep -x snowhush >/dev/null 2>&1; then
            nohup snowhush >/dev/null 2>&1 9>&- &
        fi
    fi
}

case "${1:-}" in
    on) enable_gamemode ;;
    off) disable_gamemode ;;
    *)
        echo "usage: $0 {on|off}" >&2
        exit 2
        ;;
esac

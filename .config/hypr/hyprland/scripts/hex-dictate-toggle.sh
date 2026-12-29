#!/usr/bin/env bash
# Toggle Hex dictation, syncing its language with the active Hyprland layout
# only right before starting a recording so layout switches never wake the model.
set -u

command -v hex >/dev/null 2>&1 || exit 0

if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    status_json="$(hex status --json 2>/dev/null || true)"
    if [ -n "$status_json" ]; then
        capture_state="$(jq -r '.capture.state // "idle"' <<< "$status_json" 2>/dev/null || echo "idle")"
        if [ "$capture_state" = "idle" ]; then
            cur_lang="$(jq -r '.model.language // ""' <<< "$status_json" 2>/dev/null || true)"
            keymap="$(hyprctl devices -j 2>/dev/null | jq -r '.keyboards[] | select(.main == true) | .active_keymap' | head -n1)"
            lang=""
            case "$keymap" in
                *Russian*) lang="ru" ;;
                *English*) lang="en" ;;
            esac
            if [ -n "$lang" ] && [ "$lang" != "$cur_lang" ]; then
                hex model use nemotron_3_5_asr --language "$lang" >/dev/null 2>&1 || true
            fi
        fi
    fi
fi

exec hex dictation toggle

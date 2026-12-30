#!/usr/bin/env bash
set -uo pipefail

export PATH="$HOME/.local/bin:$HOME/.local/node/bin:$PATH"

ok=0
bad=0

check() {
    local label="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        printf 'ok    %s\n' "$label"
        ok=$((ok + 1))
    else
        printf 'FAIL  %s\n' "$label"
        bad=$((bad + 1))
    fi
}

check_file() {
    if [ -e "$1" ]; then
        printf 'ok    %s\n' "$2"
        ok=$((ok + 1))
    else
        printf 'FAIL  %s (%s)\n' "$2" "$1"
        bad=$((bad + 1))
    fi
}

check_shell() {
    if sh -c "$1" >/dev/null 2>&1; then
        printf 'ok    %s\n' "$2"
        ok=$((ok + 1))
    else
        printf 'FAIL  %s\n' "$2"
        bad=$((bad + 1))
    fi
}

for c in Hyprland hyprctl hypridle hyprlock qs foot fish starship cliphist grim slurp \
         wl-copy wl-paste matugen jq tesseract wf-recorder brightnessctl btop \
         hex zen-browser wtype uvx codex claude gemini opencode; do
    check "command $c" command -v "$c"
done

for b in foot dots-applycolor dots-colors dots-hyprconfig dots-keyring-is-unlocked \
         dots-keyring-unlock dots-material-code dots-prune dots-recognize \
         dots-record dots-regions dots-theme dots-thumbnails; do
    check_file "$HOME/.local/bin/$b" "$b"
done

for f in \
    "$HOME/.bashrc" \
    "$HOME/.bash_profile" \
    "$HOME/.profile" \
    "$HOME/.config/hypr/hyprland.lua" \
    "$HOME/.config/hypr/hyprland/colors.lua" \
    "$HOME/.config/hypr/hyprland/execs.lua" \
    "$HOME/.config/hypr/hypridle.conf" \
    "$HOME/.config/matugen/config.toml" \
    "$HOME/.config/foot/foot.ini" \
    "$HOME/.config/foot/colors.ini" \
    "$HOME/.config/fish/config.fish" \
    "$HOME/.config/chrome-flags.conf" \
    "$HOME/.config/code-flags.conf" \
    "$HOME/.config/darklyrc" \
    "$HOME/.config/dolphinrc" \
    "$HOME/.config/mimeapps.list" \
    "$HOME/.config/user-dirs.dirs" \
    "$HOME/.config/systemd/user/cliphist-prune.timer" \
    "$HOME/.config/zen/user.js" \
    "$HOME/.local/share/hex/settings.json" \
    "$HOME/.local/share/applications/monaco.desktop" \
    "$HOME/.config/dotfiles/config.json" \
    "$HOME/.local/bin/monaco" \
    "$HOME/.local/bin/dots-monaco" \
    "$HOME/.local/bin/dots-cover" \
    "$HOME/.local/bin/dots-recolor" \
    "$HOME/.local/bin/dots-gamemode" \
    "$HOME/.local/lib/hyprland/dynamic-cursors.so" \
    "$HOME/.config/quickshell/dotfiles/shell.qml" \
    "/etc/greetd/config.toml" \
    "/etc/greetd/hyprland.lua" \
    "/etc/greetd/quickshell/shell.qml" \
    "/etc/modules-load.d/i2c-dev.conf" \
    "/etc/systemd/zram-generator.conf" \
    "/etc/X11/xorg.conf.d/00-keyboard.conf" \
    "/etc/zen-browser/policies/policies.json"
do
    check_file "$f" "$(basename "$f")"
done

check_shell "grep -qx 'shell=/usr/bin/fish' \"\$HOME/.config/foot/foot.ini\"" "foot runs fish"
check_shell "fc-match -f '%{file}' 'Material Symbols Rounded' | grep -q ttf" "material symbols rounded resolves"
check_shell "fc-list | grep -qi 'google sans flex'" "google sans flex installed"
check_shell "[ \"\$(dconf read /org/gnome/desktop/interface/color-scheme 2>/dev/null)\" = \"'prefer-dark'\" ]" "dconf dark theme"
check_shell "[ \"\$(dconf read /org/gnome/desktop/interface/cursor-theme 2>/dev/null)\" = \"'Bibata-Modern-Classic'\" ]" "dconf cursor theme"
check "greetd enabled" systemctl is-enabled greetd
check "networkmanager enabled" systemctl is-enabled NetworkManager
check "fstrim.timer enabled" systemctl is-enabled fstrim.timer
check "hex service enabled" systemctl --user is-enabled hex.service
check "ydotool service enabled" systemctl --user is-enabled ydotool.service
check "cliphist-prune timer enabled" systemctl --user is-enabled cliphist-prune.timer
check "hyprland lua parses" luac -p "$HOME/.config/hypr/hyprland.lua"

printf '\n%d ok, %d failed\n' "$ok" "$bad"
[ "$bad" -eq 0 ]

#!/usr/bin/env bash
set -euo pipefail

STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
COLORS_FILE="$STATE_HOME/quickshell/user/generated/icons-colors.env"
SRC_DIR="/usr/share/icons/Adwaita/scalable"
DST_DIR="$DATA_HOME/icons/Adwaita-Matugen"

[ -f "$COLORS_FILE" ] || exit 0
[ -d "$SRC_DIR/places" ] || exit 0

PRIMARY_FRONT=""
PRIMARY_HIGHLIGHT=""
PRIMARY_TAB=""
while IFS='=' read -r key val; do
    case "$key" in
        PRIMARY_FRONT) PRIMARY_FRONT="$val" ;;
        PRIMARY_HIGHLIGHT) PRIMARY_HIGHLIGHT="$val" ;;
        PRIMARY_TAB) PRIMARY_TAB="$val" ;;
    esac
done < "$COLORS_FILE"

is_hex() { [[ "$1" =~ ^#[0-9a-fA-F]{6}$ ]]; }
is_hex "$PRIMARY_FRONT" && is_hex "$PRIMARY_HIGHLIGHT" && is_hex "$PRIMARY_TAB" || exit 0

blend_hex() {
    local a="${1#\#}" b="${2#\#}"
    local r1=$((16#${a:0:2})) g1=$((16#${a:2:2})) b1=$((16#${a:4:2}))
    local r2=$((16#${b:0:2})) g2=$((16#${b:2:2})) b2=$((16#${b:4:2}))
    printf '#%02x%02x%02x' $(((r1 + r2) / 2)) $(((g1 + g2) / 2)) $(((b1 + b2) / 2))
}

PRIMARY_FOLD="$(blend_hex "$PRIMARY_FRONT" "$PRIMARY_TAB")"

mkdir -p "$DST_DIR/scalable/places" "$DST_DIR/scalable/mimetypes"

cat > "$DST_DIR/index.theme" <<'EOF'
[Icon Theme]
Name=Adwaita-Matugen
Comment=Adwaita with Matugen folder colors
Inherits=Adwaita
Example=folder

Directories=scalable/places,scalable/mimetypes

[scalable/places]
Context=Places
Size=128
MinSize=16
MaxSize=512
Type=Scalable

[scalable/mimetypes]
Context=MimeTypes
Size=128
MinSize=16
MaxSize=512
Type=Scalable
EOF

recolor_svg() {
    local src="$1" dst="$2"
    sed \
        -e "s/#438de6/$PRIMARY_TAB/gi" \
        -e "s/#62a0ea/$PRIMARY_FOLD/gi" \
        -e "s/#a4caee/$PRIMARY_FRONT/gi" \
        -e "s/#afd4ff/$PRIMARY_HIGHLIGHT/gi" \
        -e "s/#c0d5ea/$PRIMARY_HIGHLIGHT/gi" \
        "$src" > "$dst"
}

for src in \
    "$SRC_DIR"/places/folder*.svg \
    "$SRC_DIR"/places/user-bookmarks.svg \
    "$SRC_DIR"/places/user-desktop.svg \
    "$SRC_DIR"/places/user-home.svg
do
    [ -f "$src" ] || continue
    recolor_svg "$src" "$DST_DIR/scalable/places/$(basename "$src")"
done

if [ -f "$SRC_DIR/mimetypes/inode-directory.svg" ]; then
    recolor_svg "$SRC_DIR/mimetypes/inode-directory.svg" "$DST_DIR/scalable/mimetypes/inode-directory.svg"
fi

if command -v gtk4-update-icon-cache >/dev/null 2>&1; then
    gtk4-update-icon-cache -f -t "$DST_DIR" >/dev/null 2>&1 || true
elif command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$DST_DIR" >/dev/null 2>&1 || true
fi

if command -v gsettings >/dev/null 2>&1; then
    current="$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'" || true)"
    if [ "$current" = "Adwaita-Matugen" ]; then
        gsettings set org.gnome.desktop.interface icon-theme Adwaita >/dev/null 2>&1 || true
        gsettings set org.gnome.desktop.interface icon-theme Adwaita-Matugen >/dev/null 2>&1 || true
    elif [ "$current" = "Adwaita" ] || [ -z "$current" ]; then
        gsettings set org.gnome.desktop.interface icon-theme Adwaita-Matugen >/dev/null 2>&1 || true
    fi
fi

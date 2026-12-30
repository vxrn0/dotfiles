#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE=install
GPU_MODE=auto
SKIP_UPDATE_CHECK=0
FAILED=()
AUR_HELPER=""

for arg in "$@"; do
    case "$arg" in
        --check) MODE=check ;;
        --dry-run) MODE=dry-run ;;
        --skip-update-check) SKIP_UPDATE_CHECK=1 ;;
        --gpu=*) GPU_MODE="${arg#--gpu=}" ;;
        -h|--help)
            cat <<EOF
usage: install.sh [--check | --dry-run] [--skip-update-check] [--gpu=auto|nvidia|intel|amd|none]

  (no flag)            preflight, then install
  --check              preflight only, changes nothing
  --dry-run            preflight, then print the plan without running it
  --skip-update-check  skip the pending pacman update check during preflight
  --gpu=MODE           hardware GPU driver profile (default: auto)
EOF
            exit 0
            ;;
        *) echo "unknown argument: $arg" >&2; exit 2 ;;
    esac
done

case "$GPU_MODE" in
    auto|nvidia|intel|amd|none) ;;
    *) echo "invalid --gpu value: $GPU_MODE" >&2; exit 2 ;;
esac

say() { printf '\n==> %s\n' "$*"; }
fail() { printf 'preflight: %s\n' "$*" >&2; exit 1; }

if [ "$(id -u)" -eq 0 ]; then
    echo "run this as your normal user, not root" >&2
    exit 1
fi
command -v pacman >/dev/null || { echo "this is not an Arch system" >&2; exit 1; }

detect_hw_packages() {
    local -n out_pkgs="$1"
    local cpu_vendor="" vga_info=""
    cpu_vendor="$(awk -F: '/^vendor_id/{gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
    case "$cpu_vendor" in
        GenuineIntel) out_pkgs+=(intel-ucode) ;;
        AuthenticAMD) out_pkgs+=(amd-ucode) ;;
    esac

    if [ "$GPU_MODE" = auto ]; then
        if command -v lspci >/dev/null 2>&1; then
            vga_info="$(lspci | grep -iE 'vga|3d|display' || true)"
        elif [ -d /sys/class/drm ]; then
            vga_info="$(grep -h . /sys/class/drm/card*/device/vendor 2>/dev/null || true)"
        fi
        if printf '%s' "$vga_info" | grep -qiE '\bnvidia\b|0x10de'; then
            HAS_NVIDIA=1
            out_pkgs+=(nvidia-open-dkms nvidia-settings nvidia-utils lib32-nvidia-utils libva-nvidia-driver)
        fi
        if printf '%s' "$vga_info" | grep -qiE '\bintel\b|0x8086'; then
            out_pkgs+=(intel-media-driver vulkan-intel libva-intel-driver)
        fi
        if printf '%s' "$vga_info" | grep -qiE '\b(amd|ati|radeon)\b|0x1002'; then
            out_pkgs+=(vulkan-radeon mesa xf86-video-amdgpu)
        fi
    else
        case "$GPU_MODE" in
            nvidia)
                HAS_NVIDIA=1
                out_pkgs+=(nvidia-open-dkms nvidia-settings nvidia-utils lib32-nvidia-utils libva-nvidia-driver)
                ;;
            intel)
                out_pkgs+=(intel-media-driver vulkan-intel libva-intel-driver)
                ;;
            amd)
                out_pkgs+=(vulkan-radeon mesa xf86-video-amdgpu)
                ;;
            none) ;;
        esac
    fi
}

enable_pacman_options() {
    sudo sed -i \
        -e 's/^#Color$/Color/' \
        -e 's/^#ParallelDownloads.*/ParallelDownloads = 5/' \
        /etc/pacman.conf
    if ! grep -qE '^\[multilib\]' /etc/pacman.conf; then
        sudo awk '
            /^#\[multilib\]/ { print "[multilib]"; in_ml=1; next }
            in_ml && /^#Include =/ { sub(/^#/, ""); print; in_ml=0; next }
            { in_ml=0; print }
        ' /etc/pacman.conf > /tmp/pacman.conf.new
        if grep -qE '^\[multilib\]' /tmp/pacman.conf.new; then
            sudo mv /tmp/pacman.conf.new /etc/pacman.conf
        else
            rm -f /tmp/pacman.conf.new
            printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' | sudo tee -a /etc/pacman.conf >/dev/null
        fi
    fi
}

# ---------------------------------------------------------------- preflight

say "preflight"

[ -d /etc/pacman.d ] || fail "pacman configuration is missing"
command -v curl >/dev/null || fail "curl is required"
command -v python3 >/dev/null || fail "python3 is required"

net_ok() { curl -fsS -m 10 -o /dev/null "$1"; }
net_ok https://archlinux.org/ || fail "cannot reach archlinux.org"
net_ok https://aur.archlinux.org/rpc/ || fail "cannot reach aur.archlinux.org"
net_ok https://dl.flathub.org/ || fail "cannot reach flathub.org"
net_ok https://github.com/ || fail "cannot reach github.com"

if [ "$SKIP_UPDATE_CHECK" -eq 0 ]; then
    updates="$(pacman -Qu 2>/dev/null | wc -l || true)"
    if [ "$updates" -gt 0 ]; then
        fail "$updates pending updates. Run 'sudo pacman -Syu' first: installing against a stale system breaks Arch"
    fi
fi

for f in \
    "$REPO/.config/hypr/hyprland/colors.lua" \
    "$REPO/.config/foot/colors.ini" \
    "$REPO/.config/dotfiles/config.default.json" \
    "$REPO/.config/zen/user.js" \
    "$REPO/install.sh" \
    "$REPO/system/verify.sh" \
    "$REPO/.config/hypr/hyprland/scripts/build-dynamic-cursors.sh" \
    "$REPO/.local/share/fonts/material-symbols-filled/MaterialSymbolsRoundedFilled.ttf" \
    "$REPO/.local/share/fonts/google-sans-flex" \
    "$REPO/system/foot/build.sh" \
    "$REPO/system/sddm/pixie/Main.qml" \
    "$REPO/system/packages.txt" \
    "$REPO/system/flatpaks.txt" \
    "$REPO/system/dconf.ini" \
    "$REPO/system/zen/zen-themes.json" \
    "$REPO/system/zen/zen-space-routing.jsonlz4" \
    "$REPO/system/zen/policies.json" \
    "$REPO/system/etc/modules-load.d/i2c-dev.conf" \
    "$REPO/system/etc/systemd/zram-generator.conf" \
    "$REPO/system/home/.bashrc"
do
    [ -e "$f" ] || fail "missing in the repo: ${f#$REPO/}"
done

available_kb="$(df -Pk "$HOME" | awk 'NR==2{print $4}')"
[ "$available_kb" -gt 4000000 ] || fail "less than 4 GB free in $HOME"

HAS_NVIDIA=0
HW_PKGS=()
detect_hw_packages HW_PKGS

mapfile -t BASE_PKGS < <(grep -v '^[[:space:]]*$' "$REPO/system/packages.txt")
mapfile -t WANTED < <(printf '%s\n' "${BASE_PKGS[@]}" "${HW_PKGS[@]}" | awk 'NF && !seen[$0]++')

MULTILIB_ENABLED=0
if grep -qE '^\[multilib\]' /etc/pacman.conf; then
    MULTILIB_ENABLED=1
elif [ "$MODE" = install ]; then
    sudo -v || fail "sudo is required to enable [multilib] in /etc/pacman.conf"
    enable_pacman_options
    sudo pacman -Sy --noconfirm
    MULTILIB_ENABLED=1
fi

REPO_PKGS=()
AUR_PKGS=()
UNKNOWN=()
for p in "${WANTED[@]}"; do
    if pacman -Si "$p" >/dev/null 2>&1; then
        REPO_PKGS+=("$p")
    elif [ "$MULTILIB_ENABLED" -eq 0 ] && [[ "$p" == lib32-* || "$p" == steam ]]; then
        REPO_PKGS+=("$p")
    else
        AUR_PKGS+=("$p")
    fi
done

if [ ${#AUR_PKGS[@]} -gt 0 ]; then
    query=""
    for p in "${AUR_PKGS[@]}"; do query+="arg[]=$p&"; done
    aur_json="$(curl -fsS -m 30 "https://aur.archlinux.org/rpc/v5/info?${query}")" || fail "AUR lookup failed"
    for p in "${AUR_PKGS[@]}"; do
        printf '%s' "$aur_json" | grep -q "\"Name\":\"$p\"" || UNKNOWN+=("$p")
    done
fi
[ ${#UNKNOWN[@]} -eq 0 ] || fail "not in any repository: ${UNKNOWN[*]}"

if [ "$MULTILIB_ENABLED" -eq 1 ]; then
    resolve_log="$(mktemp)"
    resolve_cmd=(pacman -S --print --print-format '%n %v')
    [ "$SKIP_UPDATE_CHECK" -eq 1 ] && resolve_cmd=(pacman -Su --print --print-format '%n %v')
    if ! "${resolve_cmd[@]}" "${REPO_PKGS[@]}" >/dev/null 2>"$resolve_log"; then
        echo "pacman cannot resolve the package set:" >&2
        head -5 "$resolve_log" >&2
        rm -f "$resolve_log"
        fail "package resolution failed"
    fi
    if grep -qi "conflict" "$resolve_log"; then
        echo "pacman reports conflicts:" >&2
        grep -i "conflict" "$resolve_log" | head -5 >&2
        rm -f "$resolve_log"
        fail "conflicting packages"
    fi
    rm -f "$resolve_log"
else
    echo "note: [multilib] is currently disabled in /etc/pacman.conf (install mode will enable it automatically)"
fi

mapfile -t FLATPAKS < <(cut -f1 "$REPO/system/flatpaks.txt" | grep -v '^[[:space:]]*$')
BAD_FLATPAK=()
for app in "${FLATPAKS[@]}"; do
    curl -fsS -m 20 -o /dev/null "https://flathub.org/api/v2/summary/$app" || BAD_FLATPAK+=("$app")
done
[ ${#BAD_FLATPAK[@]} -eq 0 ] || fail "not on flathub: ${BAD_FLATPAK[*]}"

printf 'packages: %d from repo, %d from AUR (hw: %s)\n' "${#REPO_PKGS[@]}" "${#AUR_PKGS[@]}" "${HW_PKGS[*]:-none}"
printf 'flatpaks: %d\n' "${#FLATPAKS[@]}"
echo "preflight passed"

if [ "$MODE" = check ]; then
    exit 0
fi

if [ "$MODE" = dry-run ]; then
    say "plan"
    printf 'install repo packages:\n  %s\n' "${REPO_PKGS[*]}"
    printf 'install AUR packages:\n  %s\n' "${AUR_PKGS[*]}"
    printf 'install flatpaks:\n  %s\n' "${FLATPAKS[*]}"
    cat <<EOF

enable Color, ParallelDownloads=5, and [multilib] in /etc/pacman.conf
install AnixApp (.pkg.tar.zst) from Anixapp-Community/anixapp GitHub release if missing
install /etc configs (i2c-dev, zram-generator, sddm pixie, keyboard, hid_apple, nvidia if present)
copy $REPO/.config into ~/.config (existing files are backed up first)
copy $REPO/.local into ~/.local (including fonts and @HOME@ desktop overrides)
copy $REPO/system/home/{.bashrc,.bash_profile,.profile} into ~/
seed non-secret AI configs (~/.claude/settings.json, ~/.codex/config.toml) if missing
refresh the font cache and copy the pixie SDDM theme
build and install patched foot to ~/.local/bin/foot
build and install hypr-dynamic-cursors
build and install rust binaries to ~/.local/bin
install global Node tools to ~/.local/node (monaco-editor, codex, claude-code, gemini-cli, opencode, impeccable)
install opencode plugins (~/.config/opencode)
configure Zen Browser policies and profile (user.js, Transparent Zen theme, customKeys)
load dconf desktop/GTK/Nautilus settings
add user to i2c, video, input, docker, libvirt groups (where present)
enable system services (greetd, NetworkManager, fstrim.timer, systemd-timesyncd)
enable user services (hex.service, ydotool.service, cliphist-prune.timer, pipewire, wireplumber, gnome-keyring, xdg-user-dirs)
generate Adwaita-Matugen icon theme from seed palette (or run matugen on saved wallpaper)
EOF
    exit 0
fi

sudo -v || fail "sudo is required"

# ---------------------------------------------------------------- install

say "pacman and base tools"
enable_pacman_options
sudo pacman -Syu --needed --noconfirm base-devel git rsync meson ninja

say "AUR helper"
if command -v paru >/dev/null; then
    AUR_HELPER=paru
elif command -v yay >/dev/null; then
    AUR_HELPER=yay
else
    tmp="$(mktemp -d)"
    git clone --depth=1 https://aur.archlinux.org/paru-bin.git "$tmp/paru-bin"
    (cd "$tmp/paru-bin" && makepkg -si --noconfirm)
    rm -rf "$tmp"
    AUR_HELPER=paru
fi

say "packages"
sudo pacman -S --needed --noconfirm "${REPO_PKGS[@]}"
for p in "${AUR_PKGS[@]}"; do
    "$AUR_HELPER" -S --needed --noconfirm "$p" || FAILED+=("$p")
done

say "anixapp"
if ! pacman -Q anixapp >/dev/null 2>&1; then
    anix_url="$(curl -fsSL -m 15 "https://api.github.com/repos/Anixapp-Community/anixapp/releases/latest" \
        | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next((a["browser_download_url"] for a in d.get("assets",[]) if a["name"].endswith("_x64.pkg.tar.zst")), ""))' 2>/dev/null || true)"
    if [ -n "$anix_url" ]; then
        anix_pkg="$(mktemp /tmp/anixapp.XXXXXX.pkg.tar.zst)"
        if curl -fsSL -m 120 -o "$anix_pkg" "$anix_url"; then
            sudo pacman -U --noconfirm "$anix_pkg" || FAILED+=("anixapp")
        else
            FAILED+=("anixapp")
        fi
        rm -f "$anix_pkg"
    else
        echo "warning: could not resolve anixapp release URL, skipping" >&2
    fi
fi

say "flatpak"
sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
for app in "${FLATPAKS[@]}"; do
    sudo flatpak install -y --noninteractive flathub "$app" || FAILED+=("$app")
done

say "system configs"
sudo install -Dm644 "$REPO/system/etc/modules-load.d/i2c-dev.conf" /etc/modules-load.d/i2c-dev.conf
sudo install -Dm644 "$REPO/system/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
sudo install -Dm644 /dev/stdin /etc/greetd/config.toml < <(sed "s|@USER@|$USER|g" "$REPO/system/etc/greetd/config.toml")
sudo install -Dm644 "$REPO/system/etc/greetd/hyprland.lua" /etc/greetd/hyprland.lua
sudo install -Dm644 "$REPO/system/etc/systemd/system/greetd.service.d/wait-logind.conf" /etc/systemd/system/greetd.service.d/wait-logind.conf
sudo rm -rf /etc/greetd/quickshell
sudo cp -a "$REPO/system/etc/greetd/quickshell" /etc/greetd/quickshell
sudo cp -a "$REPO/.config/quickshell/dotfiles/modules/common/widgets/shapes" /etc/greetd/quickshell/shapes
sudo install -Dm644 "$REPO/.local/share/fonts/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf" \
    /etc/greetd/quickshell/fonts/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf
sudo install -Dm644 "$REPO/.local/share/fonts/material-symbols-filled/MaterialSymbolsRoundedFilled.ttf" \
    /etc/greetd/quickshell/fonts/MaterialSymbolsRoundedFilled.ttf
if [ -f "$HOME/.local/state/quickshell/user/generated/colors.json" ]; then
    sudo install -Dm644 "$HOME/.local/state/quickshell/user/generated/colors.json" /etc/greetd/colors.json
fi
if [ -f "$HOME/.config/dotfiles/config.json" ]; then
    wp="$(jq -r '.wallpaper.path // empty' "$HOME/.config/dotfiles/config.json" 2>/dev/null || true)"
    if [ -n "$wp" ] && [ -f "$wp" ]; then
        sudo install -Dm644 "$wp" /etc/greetd/wallpaper
    fi
fi
sudo install -Dm644 "$REPO/system/etc/X11/xorg.conf.d/00-keyboard.conf" /etc/X11/xorg.conf.d/00-keyboard.conf
sudo install -Dm644 "$REPO/system/etc/modprobe.d/hid_apple.conf" /etc/modprobe.d/hid_apple.conf
if [ "$HAS_NVIDIA" -eq 1 ]; then
    sudo install -Dm644 "$REPO/system/etc/modprobe.d/nvidia.conf" /etc/modprobe.d/nvidia.conf
    if ! cmp -s "$REPO/system/etc/mkinitcpio.conf.d/nvidia-kms.conf" /etc/mkinitcpio.conf.d/nvidia-kms.conf 2>/dev/null; then
        sudo install -Dm644 "$REPO/system/etc/mkinitcpio.conf.d/nvidia-kms.conf" /etc/mkinitcpio.conf.d/nvidia-kms.conf
        sudo mkinitcpio -P
    fi
fi

say "configs"
backup="$HOME/dotfiles-preinstall-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$backup/home"
for d in "$REPO"/.config/*; do
    name="$(basename "$d")"
    [ -e "$HOME/.config/$name" ] && cp -a "$HOME/.config/$name" "$backup/" 2>/dev/null || true
done
for f in .bashrc .bash_profile .profile; do
    [ -e "$HOME/$f" ] && cp -a "$HOME/$f" "$backup/home/" 2>/dev/null || true
    cp -f "$REPO/system/home/$f" "$HOME/$f"
done
rsync -a --exclude=dotfiles/config.default.json "$REPO/.config/" "$HOME/.config/"
# foot's include directive needs an absolute path, so the shipped file carries a placeholder
sed -i "s|@HOME@|$HOME|g" "$HOME/.config/foot/foot.ini"
rsync -a "$REPO/.local/" "$HOME/.local/"
if [ -f "$HOME/.local/share/applications/monaco.desktop" ]; then
    sed -i "s|@HOME@|$HOME|g" "$HOME/.local/share/applications/monaco.desktop"
fi
if [ ! -f "$HOME/.config/dotfiles/config.json" ] && [ -f "$REPO/.config/dotfiles/config.default.json" ]; then
    mkdir -p "$HOME/.config/dotfiles"
    sed "s|@HOME@|$HOME|g" "$REPO/.config/dotfiles/config.default.json" > "$HOME/.config/dotfiles/config.json"
fi
if [ ! -f "$HOME/.claude/settings.json" ] && [ -f "$REPO/system/ai/claude/settings.json" ]; then
    mkdir -p "$HOME/.claude"
    cp "$REPO/system/ai/claude/settings.json" "$HOME/.claude/settings.json"
fi
if [ ! -f "$HOME/.codex/config.toml" ] && [ -f "$REPO/system/ai/codex/config.toml" ]; then
    mkdir -p "$HOME/.codex"
    cp "$REPO/system/ai/codex/config.toml" "$HOME/.codex/config.toml"
fi
chmod +x "$HOME/.local/bin/"* "$HOME/.config/hypr/hyprland/scripts/"* "$HOME/.config/matugen/scripts/"* 2>/dev/null || true
echo "previous config saved to $backup"

say "fonts"
fc-cache -f >/dev/null

say "patched foot"
"$REPO/system/foot/build.sh" || FAILED+=("foot-patched")

say "cursor plugin"
"$HOME/.config/hypr/hyprland/scripts/build-dynamic-cursors.sh" || FAILED+=("hypr-dynamic-cursors")

say "rust backend"
mkdir -p "$HOME/.local/bin"
if ( cd "$REPO/rust" && cargo build --release ); then
    cp -f "$REPO/rust/target/release/dots-theme" "$HOME/.local/bin/"
else
    FAILED+=("dots-theme")
fi
for crate in "$REPO/rust"/dots-*; do
    [ -f "$crate/Cargo.toml" ] || continue
    if ( cd "$crate" && cargo build --release ); then
        find "$crate/target/release" -maxdepth 1 -type f -executable -name 'dots-*' ! -name '*.d' \
            -exec cp -f {} "$HOME/.local/bin/" \;
    else
        FAILED+=("$(basename "$crate")")
    fi
done

say "node CLI tools and editor"
mkdir -p "$HOME/.local/node"
npm --prefix "$HOME/.local/node" install -g --silent \
    monaco-editor \
    @openai/codex \
    @anthropic-ai/claude-code \
    @google/gemini-cli \
    @opencode/cli \
    impeccable || FAILED+=("node-tools")

say "opencode plugins"
if [ -f "$HOME/.config/opencode/package.json" ]; then
    ( cd "$HOME/.config/opencode" && npm install --silent ) || FAILED+=("opencode-plugins")
fi

say "zen browser"
if [ -d /opt/zen-browser-bin/distribution ]; then
    sudo install -Dm644 "$REPO/system/zen/policies.json" /opt/zen-browser-bin/distribution/policies.json
fi
sudo install -Dm644 "$REPO/system/zen/policies.json" /etc/zen-browser/policies/policies.json
if command -v zen-browser >/dev/null 2>&1; then
    zen_profile=""
    if [ -d "$HOME/.zen" ]; then
        zen_profile="$(find "$HOME/.zen" -maxdepth 1 -type d -name '*.Default*' | head -n1 || true)"
    fi
    if [ -z "$zen_profile" ]; then
        timeout 15 zen-browser --headless --CreateProfile "Default (release)" >/dev/null 2>&1 || true
        zen_profile="$(find "$HOME/.zen" -maxdepth 1 -type d -name '*.Default*' | head -n1 || true)"
    fi
    if [ -n "$zen_profile" ]; then
        ln -sfn "$HOME/.config/zen/user.js" "$zen_profile/user.js"
        cp -f "$REPO/system/zen/zen-themes.json" "$zen_profile/zen-themes.json"
        cp -f "$REPO/system/zen/customKeys.json" "$zen_profile/customKeys.json"
        cp -f "$REPO/system/zen/zen-space-routing.jsonlz4" "$zen_profile/zen-space-routing.jsonlz4"
        mkdir -p "$zen_profile/chrome"
        cp -a "$REPO/system/zen/chrome/." "$zen_profile/chrome/"
    fi
fi

say "dconf settings"
if command -v dconf >/dev/null 2>&1; then
    if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        dconf load / < "$REPO/system/dconf.ini" || FAILED+=("dconf")
    elif command -v dbus-run-session >/dev/null 2>&1; then
        dbus-run-session -- dconf load / < "$REPO/system/dconf.ini" || FAILED+=("dconf")
    fi
fi

say "user groups and services"
for grp in i2c video input docker libvirt; do
    if getent group "$grp" >/dev/null 2>&1 && ! id -nG "$USER" | grep -qw "$grp"; then
        sudo usermod -aG "$grp" "$USER" || true
    fi
done
if systemctl list-unit-files greetd.service >/dev/null 2>&1; then
    sudo systemctl disable sddm >/dev/null 2>&1 || true
    sudo systemctl enable greetd
else
    echo "greetd is not installed, not enabling the display manager" >&2
    FAILED+=("greetd")
fi
sudo systemctl enable NetworkManager fstrim.timer systemd-timesyncd

enable_user_unit() {
    local unit="$1"
    if systemctl --user list-unit-files "$unit" >/dev/null 2>&1; then
        systemctl --user enable "$unit" || FAILED+=("$unit")
    fi
}
for u in hex.service ydotool.service cliphist-prune.timer pipewire.socket pipewire-pulse.socket \
         wireplumber.service gnome-keyring-daemon.socket xdg-user-dirs.service; do
    enable_user_unit "$u"
done

say "colors and icon theme"
if command -v matugen >/dev/null && command -v jq >/dev/null; then
    wallpaper="$(jq -r '.wallpaper.path // empty' "$HOME/.config/dotfiles/config.json" 2>/dev/null)"
    if [ -n "$wallpaper" ] && [ -f "$wallpaper" ]; then
        matugen image "$wallpaper" -m dark || true
    else
        mkdir -p "$HOME/.local/state/quickshell/user/generated"
        cat > "$HOME/.local/state/quickshell/user/generated/icons-colors.env" <<'EOF'
PRIMARY_FRONT=#afc6ff
PRIMARY_HIGHLIGHT=#d9e2ff
PRIMARY_TAB=#405f90
EOF
        dots-recolor || true
        echo "no wallpaper set, colors stay as the committed seeds"
    fi
fi

say "done"
if [ ${#FAILED[@]} -gt 0 ]; then
    printf 'failed: %s\n' "${FAILED[*]}"
    exit 1
fi

"$REPO/system/verify.sh"
echo "reboot to start the session"

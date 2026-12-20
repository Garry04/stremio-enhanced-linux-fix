#!/usr/bin/env bash
# stremio-enhanced-fix.sh
#
# Fixes Stremio Enhanced (AppImage) on Linux, especially NVIDIA + Wayland:
#   * "Video is not supported" / "Stream is not supported"
#       - the embedded MPV player never loads because the bundled libmpv needs
#         Ubuntu library versions (libnettle.so.8, libhogweed.so.6, libsndio.so.7)
#         that rolling distros (Arch, CachyOS, ...) no longer ship
#         -> use the system libmpv via ELECTRON_LIBMPV_PATH
#       - a streaming server (server.js) left running by a previous session
#         holds ports 11470/12470 -> killed before every launch
#   * random black flickering and black flash when going fullscreen
#       - libmpv's GPU dmabuf frame sharing flickers on NVIDIA/Wayland
#         -> renderer "software" (MPV uses its software frame path)
#       - Chromium VA-API on nvidia-vaapi-driver -> disabled for this app
#
# Usage:
#   ./stremio-enhanced-fix.sh [install] [/path/to/Stremio.Enhanced-x.y.z.AppImage]
#   ./stremio-enhanced-fix.sh uninstall
#   ./stremio-enhanced-fix.sh run [args...]      (what the launcher calls)
#
# Requirements: a system mpv/libmpv (Arch: `pacman -S mpv`, Fedora: `dnf install mpv-libs`,
# Debian/Ubuntu: `apt install libmpv2`).

set -euo pipefail

APP_NAME="stremio-enhanced-fix"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/stremio-enhanced"
FIX_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/$APP_NAME.conf"
WRAPPER="$BIN_DIR/$APP_NAME"
DESKTOP="$APPS_DIR/$APP_NAME.desktop"
BOOT_CONFIG="$CONF_DIR/boot-config.json"

info() { printf '\033[1;32m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

find_libmpv() {
    local p
    for p in /usr/lib/libmpv.so.2 /usr/lib64/libmpv.so.2 /usr/lib/x86_64-linux-gnu/libmpv.so.2; do
        [[ -e $p ]] && { echo "$p"; return 0; }
    done
    p=$(ldconfig -p 2>/dev/null | awk '/libmpv\.so\.2 /{print $NF; exit}')
    [[ -n $p ]] && { echo "$p"; return 0; }
    return 1
}

find_appimage() {
    local dir newest=""
    for dir in "$HOME/Applications" "$HOME/Downloads" "$HOME/.local/bin" "$HOME"; do
        [[ -d $dir ]] || continue
        while IFS= read -r f; do newest=$f; done < <(
            find "$dir" -maxdepth 1 -iname 'Stremio*Enhanced*.AppImage' -type f 2>/dev/null | sort -V)
        [[ -n $newest ]] && { echo "$newest"; return 0; }
    done
    return 1
}

enhanced_running() {
    # main process of an AppImage instance (not its helpers or server.js)
    pgrep -f '/\.mount_Strem[^ ]*/stremio-enhanced( |$)' -a 2>/dev/null \
        | grep -v -e '--type=' -e 'server.js' -q
}

kill_orphan_servers() {
    if ! enhanced_running; then
        pkill -f 'stremio-enhanced/streamingserver/server.js' 2>/dev/null || true
    fi
}

cmd_run() {
    [[ -f $FIX_CONF ]] || die "not installed, run: $0 install"
    # shellcheck source=/dev/null
    source "$FIX_CONF"
    [[ -x ${APPIMAGE_PATH:-} ]] || die "AppImage not found: ${APPIMAGE_PATH:-<unset>} (re-run install)"
    kill_orphan_servers
    export LIBVA_DRIVER_NAME=disabled
    [[ -n ${LIBMPV_PATH:-} && -e $LIBMPV_PATH ]] && export ELECTRON_LIBMPV_PATH="$LIBMPV_PATH"
    exec "$APPIMAGE_PATH" "$@"
}

set_software_renderer() {
    mkdir -p "$CONF_DIR"
    if [[ -f $BOOT_CONFIG && ! -f $BOOT_CONFIG.bak-fix ]]; then
        cp "$BOOT_CONFIG" "$BOOT_CONFIG.bak-fix"
    fi
    if [[ -f $BOOT_CONFIG ]] && grep -q '"renderer"' "$BOOT_CONFIG"; then
        sed -i 's/"renderer"[[:space:]]*:[[:space:]]*"[^"]*"/"renderer": "software"/' "$BOOT_CONFIG"
    else
        printf '{\n  "renderer": "software"\n}\n' > "$BOOT_CONFIG"
    fi
}

hide_other_entries() {
    # Other "Stremio Enhanced" launchers (from AppImage integration) skip the fix; hide them.
    local f
    for f in "$APPS_DIR"/*.desktop; do
        [[ -f $f && $f != "$DESKTOP" ]] || continue
        grep -qi '^Name=Stremio Enhanced' "$f" || continue
        grep -q '^NoDisplay=true' "$f" && continue
        echo 'NoDisplay=true' >> "$f"
        echo "# hidden by $APP_NAME" >> "$f"
        info "hid duplicate launcher: $f"
    done
}

cmd_install() {
    local appimage=${1:-} libmpv
    if [[ -z $appimage ]]; then
        appimage=$(find_appimage) || die "no Stremio Enhanced AppImage found; pass its path as an argument"
    fi
    appimage=$(realpath "$appimage")
    [[ -f $appimage ]] || die "not a file: $appimage"
    chmod +x "$appimage"
    info "AppImage: $appimage"

    if libmpv=$(find_libmpv); then
        info "system libmpv: $libmpv"
    else
        libmpv=""
        warn "no system libmpv found: install mpv (Arch: pacman -S mpv), then re-run."
        warn "without it the embedded MPV player may not load."
    fi

    mkdir -p "$BIN_DIR" "$APPS_DIR"
    printf 'APPIMAGE_PATH=%q\nLIBMPV_PATH=%q\n' "$appimage" "$libmpv" > "$FIX_CONF"
    install -m 755 "$(realpath "${BASH_SOURCE[0]}")" "$WRAPPER"

    cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Stremio Enhanced
Comment=Stremio Enhanced (with Linux/NVIDIA playback fix)
Exec="$WRAPPER" run %U
Icon=stremio-enhanced
Categories=AudioVideo;Video;Player;
MimeType=x-scheme-handler/stremio;
Terminal=false
StartupWMClass=stremio-enhanced
EOF
    hide_other_entries
    set_software_renderer
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true

    info "installed. Fully quit Stremio Enhanced, then open it from your app launcher"
    info "(or run: $WRAPPER run)."
}

cmd_uninstall() {
    rm -f "$WRAPPER" "$DESKTOP" "$FIX_CONF"
    local f
    for f in "$APPS_DIR"/*.desktop; do
        [[ -f $f ]] && grep -q "# hidden by $APP_NAME" "$f" || continue
        sed -i "/^NoDisplay=true$/d; /# hidden by $APP_NAME/d" "$f"
    done
    if [[ -f $BOOT_CONFIG.bak-fix ]]; then
        mv "$BOOT_CONFIG.bak-fix" "$BOOT_CONFIG"
    elif [[ -f $BOOT_CONFIG ]]; then
        sed -i 's/"renderer"[[:space:]]*:[[:space:]]*"software"/"renderer": "auto"/' "$BOOT_CONFIG"
    fi
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
    info "uninstalled."
}

case "${1:-install}" in
    install)   shift || true; cmd_install "$@" ;;
    uninstall) cmd_uninstall ;;
    run)       shift; cmd_run "$@" ;;
    -h|--help) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//' ;;
    *)         cmd_install "$@" ;;
esac

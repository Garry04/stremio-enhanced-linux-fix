# Stremio Enhanced Linux fix

A one-script fix for [Stremio Enhanced](https://github.com/REVENGE977/stremio-enhanced-community) (AppImage) on Linux, especially **NVIDIA + Wayland** (Hyprland, KDE, etc.).

## What it fixes

| Symptom | Cause | Fix |
|---|---|---|
| **"Video is not supported" / "Stream is not supported"** | The embedded MPV player never loads: the bundled `libmpv` needs Ubuntu library versions (`libnettle.so.8`, `libhogweed.so.6`, `libsndio.so.7`) that rolling distros (Arch, CachyOS, …) no longer ship, so it silently falls back to Chromium's player | Uses your **system libmpv** via `ELECTRON_LIBMPV_PATH` |
| "Stream is not supported" after reopening the app | Stremio Enhanced leaves its streaming server (`server.js`) running on exit, so the next launch fails with `EADDRINUSE` on ports 11470/12470 | Kills orphaned servers before every launch |
| **Random black flickering**, black flash when going fullscreen | MPV's GPU dmabuf frame sharing flickers on NVIDIA/Wayland | Sets the app's renderer to `software` (MPV uses its software frame path; 4K still plays fine) |
| | Chromium VA-API on `nvidia-vaapi-driver` | Disables VA-API for this app only (`LIBVA_DRIVER_NAME=disabled`) |

## Install

Install a system mpv first (`pacman -S mpv` / `dnf install mpv-libs` / `apt install libmpv2`), then:

```sh
curl -LO https://raw.githubusercontent.com/Garry04/stremio-enhanced-linux-fix/main/stremio-enhanced-fix.sh
chmod +x stremio-enhanced-fix.sh
./stremio-enhanced-fix.sh                       # finds the newest AppImage in ~/Applications, ~/Downloads, ...
# or
./stremio-enhanced-fix.sh install /path/to/Stremio.Enhanced-1.3.1.AppImage
```

Then fully quit Stremio Enhanced and open it from your app launcher.

The script installs:
- `~/.local/bin/stremio-enhanced-fix`: a launcher wrapper (kills orphaned servers, sets the env, starts the AppImage)
- `~/.local/share/applications/stremio-enhanced-fix.desktop`: the app-menu entry (other "Stremio Enhanced" entries are hidden)
- `"renderer": "software"` in `~/.config/stremio-enhanced/boot-config.json` (the original is backed up)

After updating to a new AppImage, run the script again with the new path.

## Tips

- Don't run official Stremio and Stremio Enhanced at the same time: they fight over the streaming server ports.
- Always open it from the launcher entry, not by double-clicking the AppImage.

## Uninstall

```sh
./stremio-enhanced-fix.sh uninstall
```

Removes the wrapper and the launcher entry, un-hides the other entries and restores `boot-config.json`.

# Obsidian Desktop Setup for Ubuntu 26.04 LTS

A self-contained, FUSE-free Bash setup script ([`setup-obsidian.sh`](setup-obsidian.sh)) that installs an official Obsidian `.AppImage` as a native-feeling desktop application on **Ubuntu 26.04 LTS (GNOME on Wayland + Fcitx5)**.

## Why This Script?

Running an Obsidian AppImage directly on Ubuntu 26.04 LTS runs into several friction points out of the box:

- **No `libfuse2` by default:** Ubuntu 26.04 ships `fuse3` without `libfuse2`, so AppImages often fail to mount.
- **Restricted unprivileged user namespaces (`AppArmor`):** Ubuntu enforces `kernel.apparmor_restrict_unprivileged_userns = 1`, which breaks Electron's Chromium sandbox unless the binary runs under an AppArmor profile that permits `userns`. Ubuntu 26.04 already ships `/etc/apparmor.d/obsidian` targeting `/opt/Obsidian/obsidian`.
- **GNOME Dock icon mismatch:** Without the exact `StartupWMClass=md.obsidian.Obsidian` in the `.desktop` entry and properly installed `hicolor` icons, GNOME shows a duplicate or generic window icon.
- **Fcitx5 on GNOME Wayland:** GNOME Mutter routes Wayland `text-input-v3` to its built-in IBus rather than Fcitx5. Launching Obsidian via XWayland (`--ozone-platform=x11`) with Obsidian-scoped Fcitx5 environment variables makes Fcitx5 work reliably while GNOME's `xwayland-native-scaling` keeps fractional scaling crisp.

## Prerequisites

- Ubuntu 26.04 LTS (or compatible Debian/Ubuntu desktop with GNOME)
- Standard system utilities (preinstalled on Ubuntu Desktop):
  - `readelf` (`binutils`) and `unsquashfs` (`squashfs-tools`) for FUSE-free extraction *(falls back to `--appimage-extract` if unavailable)*
  - `desktop-file-validate` and `update-desktop-database` (`desktop-file-utils`)
  - `gtk-update-icon-cache`
- An official Obsidian Linux AppImage downloaded from [obsidian.md](https://obsidian.md/download)

## Quick Start

1. Download the official `Obsidian-<version>.AppImage` into this directory (or any directory of your choice).
2. Run the setup script with `sudo`:

```bash
# Auto-detects the newest Obsidian-*.AppImage in the script directory
sudo ./setup-obsidian.sh

# Or pass an explicit path
sudo ./setup-obsidian.sh /path/to/Obsidian-1.15.1.AppImage
```

3. Launch **Obsidian** from the GNOME application launcher or from a terminal:

```bash
obsidian
```

The source `.AppImage` file (including its permissions) is left completely untouched.

## Upgrading & Uninstalling

### Upgrade to a newer AppImage

Close any running Obsidian window, then re-run the script with the new AppImage:

```bash
sudo ./setup-obsidian.sh /path/to/Obsidian-x.y.z.AppImage
```

Upgrades are performed via an **atomic directory swap** (`/opt/Obsidian.new` → `/opt/Obsidian`) with automatic rollback if anything fails. Your vaults and `~/.config/obsidian` are never touched.

### Uninstall

Close any running Obsidian window, then run:

```bash
sudo ./setup-obsidian.sh --uninstall
```

This removes only `/opt/Obsidian`, `/usr/local/bin/obsidian`, `/usr/share/applications/obsidian.desktop`, and `/usr/share/icons/hicolor/*/apps/obsidian.{png,svg}`, then refreshes system icon and desktop caches. User vaults and `~/.config/obsidian` are never modified.

### Sandboxed Testing (No `sudo` Required)

You can test the full install → upgrade → uninstall lifecycle inside a temporary directory without touching system paths:

```bash
tmpdir="$(mktemp -d)"
./setup-obsidian.sh --root "$tmpdir" /path/to/Obsidian-1.15.1.AppImage
./setup-obsidian.sh --root "$tmpdir" --uninstall
rm -rf "$tmpdir"
```

## Launcher Configuration & Overrides

`/usr/local/bin/obsidian` defaults to XWayland (`--ozone-platform=x11`) with Obsidian-scoped `GTK_IM_MODULE=fcitx` and `XMODIFIERS=@im=fcitx` (your global session environment is not modified).

You can override launch behavior at runtime via environment variables:

```bash
# Test native Wayland (uses --enable-wayland-ime --wayland-text-input-version=3;
# intended for IBus users on GNOME Wayland)
OBSIDIAN_OZONE_PLATFORM=wayland obsidian

# Pass extra Chromium/Electron flags
OBSIDIAN_EXTRA_FLAGS="--disable-gpu" obsidian
```

## Troubleshooting

- **Fcitx5 not working in Obsidian:** Confirm Fcitx5 is running (`pgrep -a fcitx5`) and that you are launching via `/usr/local/bin/obsidian` (or the GNOME app icon) without `OBSIDIAN_OZONE_PLATFORM=wayland`.
- **AppArmor / sandbox errors on launch:** Verify Ubuntu's profile exists and is active:
  ```bash
  ls -l /etc/apparmor.d/obsidian
  sudo aa-status | grep obsidian
  ```
- **Mixed-DPI multi-monitor scaling:** On Ubuntu 26.04 GNOME with `xwayland-native-scaling` enabled, single-display and matching-scale multi-monitor setups render crisply under XWayland. If you use mixed-DPI monitors and do not rely on Fcitx5, you can try `OBSIDIAN_OZONE_PLATFORM=wayland`.

## Documentation

- [Design Decisions & Trade-offs](doc/spec/design-decisions.md)
- [Implementation Plan & Verification Spec](doc/spec/implementation-plan.md)

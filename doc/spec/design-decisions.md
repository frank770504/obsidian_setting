# Design Decisions & Trade-offs

This document records the architectural choices, Ubuntu 26.04 LTS environment findings, and trade-offs behind [`setup-obsidian.sh`](../../setup-obsidian.sh).

## Target Environment Baseline

Verified on Ubuntu 26.04 LTS (Resolute) with GNOME on Wayland:

- **Display server:** Wayland (`ubuntu:GNOME`) with Mutter experimental features `scale-monitor-framebuffer` and `xwayland-native-scaling` enabled.
- **AppArmor:** Enabled (`aa-enabled = Yes`), `kernel.apparmor_restrict_unprivileged_userns = 1`, and stock profile `/etc/apparmor.d/obsidian` already installed and active targeting `/opt/Obsidian/obsidian` with `userns` permission.
- **FUSE:** `fuse3` installed; `libfuse2` / `libfuse2t64` not installed.
- **Input Method:** Fcitx5 active (with GNOME `kimpanel` extension), while GNOME's default session environment still exports `XMODIFIERS=@im=ibus`.
- **Obsidian 1.15.1 AppImage layout:** Contains `obsidian`, `obsidian-cli`, `chrome-sandbox`, 8 `hicolor` icon sizes (`16x16` through `512x512`) under `usr/share/icons/hicolor/*/apps/obsidian.png`, and `md.obsidian.Obsidian.desktop` declaring `StartupWMClass=md.obsidian.Obsidian`.

---

## Decision 1: Extract into `/opt/Obsidian` vs. Keep as User-Local AppImage

### Chosen Approach
Extract the AppImage into `/opt/Obsidian` (system-wide, via `sudo`) using `readelf` + `unsquashfs`.

### Rationale
1. **Matches Ubuntu 26.04's built-in AppArmor profile:** `/etc/apparmor.d/obsidian` already grants `userns` specifically to `/opt/Obsidian/obsidian`. Installing there enables Chromium's user-namespace sandbox out of the box—no `--no-sandbox` flag, no SUID `chrome-sandbox`, and no custom AppArmor profile to maintain.
2. **Eliminates FUSE / `libfuse2` dependency:** Extracting the SquashFS payload removes any runtime FUSE mount requirement and speeds up startup.
3. **Avoids executing untrusted ELF binaries as `root`:** Primary extraction computes the ELF section-table end offset (`readelf -h` + `awk`) and extracts directly via `unsquashfs -o <offset>`. This avoids copying the ~138 MB AppImage, avoids modifying source file permissions, and never executes the AppImage runtime binary as `root`. (`--appimage-extract` on a temporary copy is retained only as a fallback if `readelf` or `unsquashfs` is absent.)

### Rejected Alternative
- **User-local install under `~`:** Either requires `--no-sandbox` (weakening Electron's security model) or still requires `sudo` to add a custom AppArmor profile and/or install `libfuse2t64`.

---

## Decision 2: XWayland + Obsidian-Scoped Fcitx5 vs. Native Wayland

### Chosen Approach
Launch `/opt/Obsidian/obsidian` via a wrapper at `/usr/local/bin/obsidian` that defaults to `--ozone-platform=x11` and exports `GTK_IM_MODULE=fcitx` and `XMODIFIERS=@im=fcitx` scoped only to Obsidian. Provide `OBSIDIAN_OZONE_PLATFORM` and `OBSIDIAN_EXTRA_FLAGS` environment overrides.

### Rationale
- GNOME Mutter on Wayland routes native Wayland `text-input-v3` to GNOME's built-in **IBus**, not third-party IMEs like **Fcitx5**.
- Running Electron on native Wayland (`--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3`) prevents Fcitx5 input from working inside Obsidian on GNOME Wayland.
- Running via XWayland (`--ozone-platform=x11`) with Obsidian-scoped `GTK_IM_MODULE=fcitx` and `XMODIFIERS=@im=fcitx` enables reliable Fcitx5 input without altering global environment variables.
- Because Ubuntu 26.04 GNOME enables `xwayland-native-scaling`, XWayland Electron windows render crisply under fractional scaling.
- The wrapper uses `exec /opt/Obsidian/obsidian ... "$@"`, preserving the process executable path so Ubuntu's `/etc/apparmor.d/obsidian` profile applies and `obsidian://` URI arguments are forwarded intact.

### Known Trade-offs
- **Mixed-DPI multi-monitor setups:** Dragging an XWayland window across monitors with different scale factors (e.g., 100% and 150%) can rescale with a brief flicker or look slightly softer than native Wayland.
- **Touchpad gestures:** Pinch-to-zoom (e.g., in Canvas or PDFs) and kinetic scrolling can feel slightly less native than pure Wayland.
- **Future switch:** If GNOME Mutter later supports Wayland `input-method` for Fcitx5 (or if a user prefers IBus), switching requires only setting `OBSIDIAN_OZONE_PLATFORM=wayland` or editing the default in `/usr/local/bin/obsidian`.

---

## Decision 3: Desktop Integration, Icons, and MIME Types

### Chosen Approach
- Install `/usr/share/applications/obsidian.desktop` (`0644`) with:
  - `Exec=/usr/local/bin/obsidian %U`
  - `Icon=obsidian`
  - `StartupWMClass` parsed dynamically from the bundled `.desktop` file (`md.obsidian.Obsidian` for Obsidian 1.15.1, with `md.obsidian.Obsidian` fallback)
  - `StartupNotify=true`
  - `MimeType=x-scheme-handler/obsidian;application/x-obsidian-canvas;application/x-obsidian-base;`
- Install all bundled `hicolor` icons (`16x16` through `512x512`) into `/usr/share/icons/hicolor/`, with a fallback to root `obsidian.png` / `.DirIcon` at `512x512`.
- Refresh caches with `gtk-update-icon-cache` and `update-desktop-database`.

### Rationale
- Reading `StartupWMClass=md.obsidian.Obsidian` from the bundled desktop file prevents duplicate generic icons in the GNOME Dock.
- Intentionally omitting `application/pdf` and `text/markdown` from `MimeType` prevents Obsidian from hijacking the system's default PDF viewer or Markdown editor while keeping `obsidian://` deep links and `.canvas`/`.base` types registered.

---

## Decision 4: Lifecycle, Safety, and Testability

### Chosen Approach
- **Idempotent atomic upgrades:** Extract and stage into `/opt/Obsidian.new`, swap `/opt/Obsidian` → `/opt/Obsidian.old` and `/opt/Obsidian.new` → `/opt/Obsidian`, and remove `.old` only after success. An `EXIT` trap restores `.old` if the swap fails mid-flight and cleans up temporary staging directories.
- **Running-process guard:** Checks `pgrep -f '^/opt/Obsidian/obsidian'` before upgrading or uninstalling on `/` so files are never swapped underneath a running Electron session.
- **Clean `--uninstall`:** Removes only exact paths created by the script (`/opt/Obsidian`, `/usr/local/bin/obsidian`, `/usr/share/applications/obsidian.desktop`, `/usr/share/icons/hicolor/*/apps/obsidian.{png,svg}`) and refreshes caches. Never touches `~/.config/obsidian` or user vaults.
- **Sandboxed `--root <DIR>` mode:** Allows full non-root end-to-end automated testing of install, atomic upgrade, and `--uninstall` in a temporary directory before modifying `/`.
- **Non-destructive source handling:** Leaves the input `.AppImage` file and its permissions untouched.

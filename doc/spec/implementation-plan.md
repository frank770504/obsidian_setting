# Implementation Plan & Verification Specification

This document specifies the interface, filesystem layout, safety behavior, and verification checklist for [`setup-obsidian.sh`](../../setup-obsidian.sh).

## CLI Contract

```text
sudo ./setup-obsidian.sh [APPIMAGE_PATH]
sudo ./setup-obsidian.sh --uninstall
./setup-obsidian.sh [--root DIR] [APPIMAGE_PATH | --uninstall]
./setup-obsidian.sh --help
```

| Argument / Option | Behavior |
| --- | --- |
| `APPIMAGE_PATH` | Optional path to an `Obsidian-*.AppImage`. Defaults to the newest `Obsidian-*.AppImage` in the script's directory (ordered with `sort -V`). |
| `--uninstall` | Removes all files installed by this script under the target root and refreshes caches (on `/`). Never touches `~/.config/obsidian` or user vaults. |
| `--root DIR` | Target root prefix (default: `/`). When set to a non-`/` directory, root privileges, `chown root:root`, `pgrep`, cache refreshes, and system AppArmor checks are skipped so the full lifecycle can be tested in a sandbox. |
| `-h`, `--help` | Prints usage text and exits `0`. |

## Installed File Manifest

| Path (under target root) | Mode | Owner (on `/`) | Purpose |
| --- | :---: | :---: | --- |
| `/opt/Obsidian/` | `a+rX` | `root:root` | Extracted Obsidian application tree |
| `/opt/Obsidian/obsidian` | `0755` | `root:root` | Main Electron executable (covered by `/etc/apparmor.d/obsidian`) |
| `/opt/Obsidian/chrome-sandbox` | `0755` | `root:root` | Non-SUID sandbox helper (AppArmor grants `userns`) |
| `/usr/local/bin/obsidian` | `0755` | `root:root` | Launcher wrapper configuring Ozone platform, Fcitx5 env, and extra flags |
| `/usr/share/applications/obsidian.desktop` | `0644` | `root:root` | Desktop entry (`StartupWMClass=md.obsidian.Obsidian`, `obsidian://` handler) |
| `/usr/share/icons/hicolor/*/apps/obsidian.{png,svg}` | `0644` | `root:root` | Application icons (`16x16` through `512x512` for Obsidian 1.15.1) |

## Execution & Rollback Flow

1. **Preflight:** Parse arguments, normalize `--root`, verify `EUID == 0` (when targeting `/`), verify no `/opt/Obsidian/obsidian` process is running (when targeting `/`), and validate the AppImage exists and starts with ELF magic bytes (`7f454c46`).
2. **FUSE-free extraction:** Compute ELF section-table end offset with `readelf -h` + `awk` and extract with `unsquashfs -q -no-progress -d <tmp>/squashfs-root -o <offset> <appimage>`. Fall back to copying to `<tmp>` and running `--appimage-extract` only if `readelf`/`unsquashfs` are unavailable or fail.
3. **Atomic swap:** Move extracted files to `<ROOT>/opt/Obsidian.new`, apply permissions and ownership, then swap `Obsidian` → `Obsidian.old` and `Obsidian.new` → `Obsidian`. Remove `.old` only after the swap succeeds.
4. **Trap cleanup:** On any error or exit, restore `Obsidian.old` if the swap was interrupted mid-flight, and remove `Obsidian.new` and temporary staging directories.
5. **Desktop integration & self-checks:** Install `/usr/local/bin/obsidian`, icons, and `/usr/share/applications/obsidian.desktop`; on `/`, refresh icon and desktop MIME caches, run `desktop-file-validate`, and verify `/etc/apparmor.d/obsidian` is present, enabled, and loaded via `aa-status`.

## Wrapper Runtime Environment

| Variable | Default | Effect |
| --- | --- | --- |
| `OBSIDIAN_OZONE_PLATFORM` | `x11` | `x11` passes `--ozone-platform=x11` and exports Obsidian-scoped `GTK_IM_MODULE=fcitx` + `XMODIFIERS=@im=fcitx`. `wayland` passes `--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3`. Any other value passes `--ozone-platform=<value>`. |
| `OBSIDIAN_EXTRA_FLAGS` | *(unset)* | Optional whitespace-separated flags safely split via `read -ra` and appended before `"$@"`. |

## Deterministic Verification Checklist

### 1. Static & CLI Error Checks
- `bash -n setup-obsidian.sh` exits `0`.
- `./setup-obsidian.sh --help` exits `0`.
- Non-root invocation on `/` exits non-zero with a clear `sudo` message.
- Unknown flag (`--bogus-flag`) and nonexistent AppImage path exit non-zero.

### 2. Sandboxed `--root` Lifecycle Test
Using a temporary directory (`--root "$(mktemp -d)"`):
- Fresh install succeeds via FUSE-free `unsquashfs` extraction.
- Extracted `obsidian` is executable, `chrome-sandbox` is non-SUID `0755`, and `ldd` reports zero missing shared libraries.
- `desktop-file-validate` passes on `obsidian.desktop` (`StartupWMClass=md.obsidian.Obsidian`, `x-scheme-handler/obsidian`).
- All 8 `hicolor` icon sizes (`16x16`–`512x512`) are installed.
- Second install succeeds as an idempotent atomic upgrade with no leftover `.new` or `.old` directories.
- `--uninstall` removes all installed files cleanly.

### 3. Live System Verification (After `sudo ./setup-obsidian.sh`)
- `/opt/Obsidian/obsidian`, `/opt/Obsidian/chrome-sandbox`, and `/usr/local/bin/obsidian` are `0755 root:root`; `/usr/share/applications/obsidian.desktop` is `0644 root:root`.
- `desktop-file-validate /usr/share/applications/obsidian.desktop` passes.
- `xdg-mime query default x-scheme-handler/obsidian` returns `obsidian.desktop`.
- All 8 `hicolor` icon sizes exist under `/usr/share/icons/hicolor/*/apps/obsidian.png`.
- Source `.AppImage` file permissions and `sha256sum` are unchanged.

### 4. Launch Smoke Test
- Run `/usr/local/bin/obsidian` briefly under `timeout` as the desktop user and verify clean startup (`obsidian.asar` loaded, zero AppArmor/sandbox/FUSE/missing-library errors) and clean termination with no lingering processes.
- Manually verify interactive Fcitx5 input and GNOME Dock icon pairing.

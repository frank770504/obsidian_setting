# Obsidian Desktop Setup for Ubuntu 26.04 LTS

Install an official Obsidian build as a native-feeling desktop application on **Ubuntu 26.04 LTS (GNOME on Wayland + Fcitx5)**, with reliable Fcitx5 input.

Two installation methods are provided. Both produce the same effective layout — the app under `/opt/Obsidian` (covered by Ubuntu's stock AppArmor profile) and a Fcitx5-scoping launcher at `/usr/local/bin/obsidian`:

| Method | Script | When to use |
| --- | --- | --- |
| **Official `.deb` + Fcitx5 overlay** *(recommended)* | [`setup-obsidian-deb.sh`](setup-obsidian-deb.sh) | Package-managed (`apt`) install; Obsidian-scoped Fcitx5; a curated MIME list that avoids hijacking the system PDF/Markdown handlers. |
| **AppImage installer** *(alternative)* | [`setup-obsidian.sh`](setup-obsidian.sh) | FUSE-free AppImage extraction with no `apt` package; fully self-contained. |

## Installation

### Method 1 — Official `.deb` + Fcitx5 overlay (recommended)

The official Obsidian `.deb` already installs the app to `/opt/Obsidian`, its AppArmor profile, icons, and a desktop entry — but it launches Obsidian directly on Wayland (where GNOME routes input to IBus instead of Fcitx5) and advertises `application/pdf`/`text/markdown` as handlers. [`setup-obsidian-deb.sh`](setup-obsidian-deb.sh) layers a thin, non-invasive overlay on top of the package:

1. Download the official `.deb` from [obsidian.md](https://obsidian.md/download) and install it:

   ```bash
   sudo apt install ./obsidian_*.deb
   ```

2. Install the Fcitx5/XWayland overlay:

   ```bash
   sudo ./setup-obsidian-deb.sh
   ```

The overlay adds exactly two files — a launcher wrapper at `/usr/local/bin/obsidian` and a shadowing desktop entry at `/usr/local/share/applications/md.obsidian.Obsidian.desktop` — and never modifies package-owned files. A post-install self-check confirms the overlay is the active launcher.

Remove the overlay (the `.deb` package and `/opt/Obsidian` are left untouched):

```bash
sudo ./setup-obsidian-deb.sh --uninstall
```

See the [Official `.deb` + Fcitx5 Overlay spec](doc/spec/deb-install.md) for details.

### Method 2 — AppImage installer (alternative)

A self-contained, FUSE-free Bash script ([`setup-obsidian.sh`](setup-obsidian.sh)) that extracts an official Obsidian `.AppImage` and installs it without `apt`. See **Why This Script?**, **Prerequisites**, and **Quick Start** below.

## Why This Script? (AppImage method)

Running an Obsidian AppImage directly on Ubuntu 26.04 LTS runs into several friction points out of the box:

- **No `libfuse2` by default:** Ubuntu 26.04 ships `fuse3` without `libfuse2`, so AppImages often fail to mount.
- **Restricted unprivileged user namespaces (`AppArmor`):** Ubuntu enforces `kernel.apparmor_restrict_unprivileged_userns = 1`, which breaks Electron's Chromium sandbox unless the binary runs under an AppArmor profile that permits `userns`. Ubuntu 26.04 already ships `/etc/apparmor.d/obsidian` targeting `/opt/Obsidian/obsidian`.
- **GNOME Dock icon mismatch:** Without the exact `StartupWMClass=md.obsidian.Obsidian` in the `.desktop` entry and properly installed `hicolor` icons, GNOME shows a duplicate or generic window icon.
- **Fcitx5 on GNOME Wayland:** GNOME Mutter routes Wayland `text-input-v3` to its built-in IBus rather than Fcitx5. Launching Obsidian via XWayland (`--ozone-platform=x11`) with Obsidian-scoped Fcitx5 environment variables makes Fcitx5 work reliably while GNOME's `xwayland-native-scaling` keeps fractional scaling crisp.

## Prerequisites (AppImage method)

- Ubuntu 26.04 LTS (or compatible Debian/Ubuntu desktop with GNOME)
- Standard system utilities (preinstalled on Ubuntu Desktop):
  - `readelf` (`binutils`) and `unsquashfs` (`squashfs-tools`) for FUSE-free extraction *(falls back to `--appimage-extract` if unavailable)*
  - `desktop-file-validate` and `update-desktop-database` (`desktop-file-utils`)
  - `gtk-update-icon-cache`
- An official Obsidian Linux AppImage downloaded from [obsidian.md](https://obsidian.md/download)

## Quick Start (AppImage method)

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

## Upgrading & Uninstalling (AppImage method)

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

## Vault Management & Multi-Device Sync

To manage a single unified vault across **Ubuntu Desktop, macOS, and Android** using **private GitLab** (with **Google Drive** links for large ~250 MB attachments), run [`init-vault.sh`](init-vault.sh):

```bash
./init-vault.sh "/path/to/Obsidian Vault" --remote git@gitlab.com:<username>/<vault-repo>.git
```

It initializes Git (`main`), configures Unicode/CJK filename display, installs a conflict-free & token-safe `.gitignore` (preserving `.obsidian/plugins/obsidian-git/data.json` locally), and adds a `.git/hooks/pre-commit` guard that blocks staging files larger than 10 MB. See [Vault Management & Multi-Device Sync Guide](doc/spec/vault-sync.md) for the full Ubuntu, macOS, and Android setup.

## FAQ & Quick Tips

- **Where is my current Obsidian vault directory on Ubuntu?**
  Check `~/.config/obsidian/obsidian.json` for registered vault paths (keep quotes around paths with spaces, e.g., `"~/Documents/Obsidian Vault"`).
- **How do I open the Command Palette?**
  - **Ubuntu Desktop:** `Ctrl + P` (or click the `>_` icon on the left ribbon)
  - **macOS:** `Cmd + P`
  - **Android:** Swipe down from the top of the note area (or tap `≡` → **Command palette**)
- **Adding a MacBook (macOS):**
  Clone via GitLab SSH into a folder **not** synced by iCloud Drive (avoid iCloud-synced `~/Documents` to prevent `.git` corruption, e.g., use `~/Obsidian/Vault`), then run `./init-vault.sh ~/Obsidian/Vault` once on the MacBook to install the local >10 MB pre-commit hook.
- **Android push auth failed or stuck at `Initializing fetch`:**
  1. Force-close Obsidian on Android and reopen it (clears stuck `isomorphic-git` state).
  2. Verify **Settings → Git → Authentication**: use your GitLab username (no `@`) for a **Personal Access Token**, or **`oauth2`** (with **Maintainer** role) for a **Project Access Token**, with **`write_repository`** scope and an `https://gitlab.com/.../*.git` remote.
  3. If it still hangs, delete `.git/index.lock` inside the vault folder using Android's Files app (with hidden files enabled).
- **Previewing a standalone `.md` file outside a vault:**
  Obsidian is strictly vault-based and cannot open arbitrary standalone `.md` files directly. Use a standalone viewer (VS Code `Ctrl+Shift+V`, `apostrophe`, `ghostwriter`, or `glow`), or symlink the external file into a `.gitignore`d `scratch/` folder inside your vault.
- **Importing notes from Notion & rearranging files:**
  Use Obsidian's official **Importer** plugin with the **Notion (API)** connection (converts databases to Obsidian Bases `.base` + YAML properties), pause `obsidian-git` auto-sync during import, and rearrange root-level files **inside Obsidian** with **Settings → Files and links → Automatically update internal links** turned **ON** so all links stay intact. See [Importing Notes from Notion to Obsidian](doc/spec/notion-import.md).

## Vim Mode & Keybindings

To enable a minimal, plugin-free Vim editing setup across **Ubuntu Desktop and macOS** (built-in Vim key bindings + **Vimrc Support** + [`obsidian.vimrc`](obsidian.vimrc)):

```bash
cp obsidian.vimrc "/path/to/Obsidian Vault/.obsidian.vimrc"
```

Then enable **Settings → Editor → Vim key bindings** and the **Vimrc Support** community plugin, and restart Obsidian. This flavor keeps standard `<Esc>`, maps wrapped-line `j`/`k` (`gj`/`gk`), ports core `<Space>` editing/centering motions (`<Space>sd`, `J`, `<C-d>`/`<C-u>`, `n`/`N`, `<Space>o`/`<Space>O`, `<Space>d`/`<Space>dp`), and binds `gt`/`gT`, `<C-o>`/`<C-i>`, and `gd` for tab and note navigation. See [Vim Mode & Keybindings Guide](doc/spec/vim-mode.md) for details, built-in shortcuts, and CodeMirror Vim compatibility notes.

## Documentation

- [Design Decisions & Trade-offs](doc/spec/design-decisions.md)
- [Implementation Plan & Verification Spec](doc/spec/implementation-plan.md)
- [Official `.deb` + Fcitx5 Overlay](doc/spec/deb-install.md)
- [Vault Management & Multi-Device Sync Guide](doc/spec/vault-sync.md)
- [Importing Notes from Notion to Obsidian](doc/spec/notion-import.md)
- [Vim Mode & Keybindings Guide](doc/spec/vim-mode.md)

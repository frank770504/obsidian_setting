# Official `.deb` + Fcitx5 Overlay Specification

This document specifies the **recommended** Obsidian installation path on Ubuntu 26.04 LTS:
the **official Obsidian `.deb`** package plus a thin, non-invasive overlay installed by
[`setup-obsidian-deb.sh`](../../setup-obsidian-deb.sh).

It is the package-managed counterpart to the AppImage-based [`setup-obsidian.sh`](../../setup-obsidian.sh).
Both produce the same effective result — a Fcitx5-scoped launcher at `/usr/local/bin/obsidian`
running the app from `/opt/Obsidian` under Ubuntu's stock AppArmor profile — but this path keeps
the application tree owned and upgraded by `apt`/`dpkg`.

## Why the overlay is needed

The official `.deb` already provides a complete, well-integrated install:

- the application tree at `/opt/Obsidian` (covered by `/etc/apparmor.d/obsidian`, which the
  package's `postinst` installs and loads),
- `chrome-sandbox` permissions chosen via an unprivileged-user-namespace probe (`0755`, or `4755`
  fallback),
- a `/usr/bin/obsidian` alternative and 8 `hicolor` icon sizes,
- a desktop entry, `/usr/share/applications/md.obsidian.Obsidian.desktop`, whose
  `Exec=/opt/Obsidian/obsidian %U`.

That entry, however, launches Obsidian **directly** — it does not scope Fcitx5 (which GNOME
Wayland otherwise routes to IBus) and it advertises `application/pdf` and `text/markdown`,
making Obsidian a candidate default handler for those types.

The overlay fixes exactly those two behaviours **without editing or deleting any package-owned
file**.

## Mechanism: shadowing (not diverting)

The overlay is purely **additive** and relies on XDG search order:

| Launch path | Resolution | Result |
| --- | --- | --- |
| GNOME launcher / desktop icon | desktop-entry ID resolved via `XDG_DATA_DIRS` (first match wins) | our entry wins |
| Terminal `obsidian` | `PATH` (`/usr/local/bin` precedes `/usr/bin`) | our wrapper wins |
| `obsidian://` links / `xdg-open` | scheme handler resolves to the shared desktop-entry ID | our entry wins |
| Direct `/opt/Obsidian/obsidian` or `/usr/bin/obsidian` | absolute path (bypasses `PATH` and the entry) | **not** wrapped |

Because `/usr/local/share` precedes `/usr/share` in `XDG_DATA_DIRS`, a desktop entry placed at
`/usr/local/share/applications/md.obsidian.Obsidian.desktop` **shadows** the package's
`/usr/share/applications/md.obsidian.Obsidian.desktop` (identical ID, higher precedence). The
package file is never modified and continues to be upgraded by `dpkg`.

> **Scope:** direct absolute-path invocations are intentionally out of scope. Intercepting them
> would require `dpkg-divert` surgery inside the package-owned `/opt/Obsidian`, which this design
> deliberately avoids.

## Prerequisite

The official Obsidian `.deb` must be installed first:

```bash
sudo apt install ./obsidian_*.deb
```

If it is not installed, `setup-obsidian-deb.sh` warns and exits non-zero with this instruction.

## Installed file manifest

| Path | Mode | Owner (on `/`) | Purpose |
| --- | :---: | :---: | --- |
| `/usr/local/bin/obsidian` | `0755` | `root:root` | Launcher wrapper: scopes Fcitx5 env, defaults to XWayland, forwards `OBSIDIAN_*` overrides |
| `/usr/local/share/applications/md.obsidian.Obsidian.desktop` | `0644` | `root:root` | Shadowing desktop entry (`Exec=/usr/local/bin/obsidian %U`, curated `MimeType`) |

No other paths are created. Nothing under `/opt/Obsidian`, `/usr/share`, or `~/.config/obsidian`
is ever modified.

## CLI contract

```text
sudo ./setup-obsidian-deb.sh
sudo ./setup-obsidian-deb.sh --uninstall
./setup-obsidian-deb.sh [--root DIR] [--uninstall]
./setup-obsidian-deb.sh --help
```

| Argument / Option | Behavior |
| --- | --- |
| *(none)* | Install/refresh the overlay on `/`. Requires root and an installed `.deb`. |
| `--uninstall` | Remove only the two overlay files (and refresh the desktop cache). Never touches the package or `/opt/Obsidian`. |
| `--root DIR` | Target root prefix for non-root sandbox testing of the file layout. Skips privilege, `.deb` presence, running-process, and live self-check steps. |
| `-h`, `--help` | Print usage and exit `0`. |

## Wrapper runtime environment

| Variable | Default | Effect |
| --- | --- | --- |
| `OBSIDIAN_OZONE_PLATFORM` | `x11` | `x11` passes `--ozone-platform=x11` and exports Obsidian-scoped `GTK_IM_MODULE=fcitx` + `XMODIFIERS=@im=fcitx`. `wayland` passes `--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3`. Any other value passes `--ozone-platform=<value>`. |
| `OBSIDIAN_EXTRA_FLAGS` | *(unset)* | Optional whitespace-separated flags safely split via `read -ra` and appended before `"$@"`. |

## Post-install self-check

After installing, the script proves the overlay is the **active** launcher:

1. **Primary check (GLib resolved path).** Using `python3-gi` (`GioUnix.DesktopAppInfo`, falling
   back to `Gio.DesktopAppInfo`), it resolves the shared desktop-entry ID the same way GNOME does
   and asserts:
   - the resolved `get_filename()` equals the overlay path,
   - the resolved `Exec` equals `/usr/local/bin/obsidian %U`,
   - the resolved `MimeType` omits `application/pdf` and `text/markdown`.
   
   A plain `xdg-mime query default x-scheme-handler/obsidian` is **not** sufficient: it returns the
   shared ID, which is identical whether the package's entry or the overlay wins.

2. **On mismatch** the script prints the resolved values, exits non-zero, and **leaves the files in
   place for inspection** (no rollback).

3. **If the check cannot run** (no `python3-gi`, headless/minimal session), the script falls back to
   a logical `XDG_DATA_DIRS` precedence assertion (`/usr/local/share` must precede `/usr/share`)
   plus `desktop-file-validate`, warns that the result is unverified, and exits `0`.

## Verification checklist

### Static & CLI error checks
- `bash -n setup-obsidian-deb.sh` exits `0`.
- `./setup-obsidian-deb.sh --help` exits `0`.
- Non-root invocation on `/` exits non-zero with a clear `sudo` message.
- Unknown flags exit non-zero.
- Missing `.deb` (on `/`) exits non-zero with the `apt install` instruction.

### Sandboxed `--root` lifecycle test
Using `--root "$(mktemp -d)"`:
- Fresh install creates both files with modes `0755` / `0644`.
- `desktop-file-validate` passes on the shadow entry.
- A second install is idempotent.
- `--uninstall` removes the overlay files and leaves no residue (only empty directories).

### Live verification (on `/`, after `sudo ./setup-obsidian-deb.sh`)
- The self-check reports the overlay entry as active.
- `python3 -c "from gi.repository import GioUnix as G; print(G.DesktopAppInfo.new('md.obsidian.Obsidian.desktop').get_filename())"`
  prints `/usr/local/share/applications/md.obsidian.Obsidian.desktop`.
- `type -a obsidian` lists `/usr/local/bin/obsidian` first.
- Launching Obsidian from the GNOME icon and from a terminal both honour Fcitx5 input.

## Relationship to the AppImage installer

| | `.deb` + overlay (this document) | AppImage installer (`setup-obsidian.sh`) |
| --- | --- | --- |
| App source | official `.deb` (`apt`-managed) | official `.AppImage` (extracted) |
| AppArmor profile | installed by the package | pre-existing Ubuntu profile verified |
| Upgrades | `apt install ./obsidian_*.deb` | re-run the script |
| Fcitx5 scoping | overlay wrapper | built-in wrapper |
| MIME curation | overlay shadow entry | built-in desktop entry |
| App updates | dpkg-tracked | manual |

Both methods are supported; the `.deb` path is recommended for new installations.

#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_NAME="$(basename -- "${BASH_SOURCE[0]}")"
readonly PKG_NAME="obsidian"
readonly REAL_BINARY="/opt/Obsidian/obsidian"
readonly DESKTOP_ID="md.obsidian.Obsidian.desktop"
readonly WRAPPER_EXEC="/usr/local/bin/obsidian %U"

ACTION="install"
ROOT_DIR="/"

log() {
  printf '[obsidian-deb] %s\n' "$*"
}

warn() {
  printf '[obsidian-deb] WARNING: %s\n' "$*" >&2
}

die() {
  printf '[obsidian-deb] ERROR: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage:
  sudo ./${SCRIPT_NAME}
  sudo ./${SCRIPT_NAME} --uninstall
  ./${SCRIPT_NAME} [--root DIR] [--uninstall]
  ./${SCRIPT_NAME} --help

Install a thin Fcitx5/XWayland launcher overlay on top of the official
Obsidian .deb package (which provides ${REAL_BINARY}).

The overlay adds two files and never modifies package-owned files:
  /usr/local/bin/obsidian                                  (launcher wrapper)
  /usr/local/share/applications/${DESKTOP_ID}  (shadows the package entry)

Options:
  --uninstall     Remove only the overlay files created by this script.
                  The .deb package and /opt/Obsidian are never touched.
  --root DIR      Target root directory prefix (default: /).
                  Useful for non-root sandbox testing of the file layout.
  -h, --help      Show this help message and exit.

Prerequisite:
  The official Obsidian .deb must already be installed. If it is not:
    sudo apt install ./obsidian_*.deb
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --uninstall)
        ACTION="uninstall"
        shift
        ;;
      --root)
        [[ $# -ge 2 && -n "$2" ]] || die "--root requires a non-empty directory argument."
        ROOT_DIR="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      -*)
        usage >&2
        die "Unknown option: $1"
        ;;
      *)
        usage >&2
        die "Unexpected argument: $1"
        ;;
    esac
  done
}

configure_paths() {
  local normalized="${ROOT_DIR%/}"
  if [[ -z "$normalized" ]]; then
    IS_SYSTEM_ROOT=1
    ROOT_PREFIX=""
  else
    IS_SYSTEM_ROOT=0
    ROOT_PREFIX="$normalized"
  fi

  WRAPPER_PATH="${ROOT_PREFIX}/usr/local/bin/obsidian"
  DESKTOP_DIR="${ROOT_PREFIX}/usr/local/share/applications"
  DESKTOP_PATH="${DESKTOP_DIR}/${DESKTOP_ID}"
  DEB_BINARY_PATH="${ROOT_PREFIX}${REAL_BINARY}"
}

require_privileges() {
  if [[ "$IS_SYSTEM_ROOT" -eq 1 && "$EUID" -ne 0 ]]; then
    die "System-wide ${ACTION} requires root privileges. Re-run with: sudo ./${SCRIPT_NAME}${ACTION_HINT:-}"
  fi
}

require_deb_installed() {
  if [[ "$IS_SYSTEM_ROOT" -ne 1 ]]; then
    warn "Skipping .deb presence check in --root sandbox mode."
    return 0
  fi

  local status=""
  status="$(dpkg-query -W -f='${Status}' "$PKG_NAME" 2>/dev/null || true)"
  if [[ "$status" != "install ok installed" ]]; then
    warn "The official Obsidian .deb package ('${PKG_NAME}') is not installed."
    die "Install it first, then re-run: sudo apt install ./obsidian_*.deb"
  fi

  [[ -x "$DEB_BINARY_PATH" ]] || die "Expected Obsidian binary missing: ${DEB_BINARY_PATH}. Reinstall the .deb package."
}

ensure_not_running() {
  if [[ "$IS_SYSTEM_ROOT" -eq 1 ]] && pgrep -f '^/opt/Obsidian/obsidian' >/dev/null 2>&1; then
    die "Obsidian is currently running (/opt/Obsidian/obsidian). Close it before ${ACTION}."
  fi
}

install_wrapper() {
  mkdir -p -- "$(dirname -- "$WRAPPER_PATH")"
  cat > "$WRAPPER_PATH" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

platform="${OBSIDIAN_OZONE_PLATFORM:-x11}"
flags=()

case "$platform" in
  x11)
    # Scope Fcitx5 input-method variables to Obsidian on GNOME Wayland (XWayland).
    export GTK_IM_MODULE="fcitx"
    export XMODIFIERS="@im=fcitx"
    flags+=(--ozone-platform=x11)
    ;;
  wayland)
    flags+=(--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3)
    ;;
  *)
    flags+=("--ozone-platform=${platform}")
    ;;
esac

if [[ -n "${OBSIDIAN_EXTRA_FLAGS:-}" ]]; then
  read -ra extra_flags <<< "${OBSIDIAN_EXTRA_FLAGS}"
  flags+=("${extra_flags[@]}")
fi

exec /opt/Obsidian/obsidian "${flags[@]}" "$@"
EOF
  chmod 0755 -- "$WRAPPER_PATH"
  if [[ "$IS_SYSTEM_ROOT" -eq 1 ]]; then
    chown root:root -- "$WRAPPER_PATH"
  fi
  log "Installed launcher wrapper at ${WRAPPER_PATH}."
}

install_desktop_entry() {
  mkdir -p -- "$DESKTOP_DIR"
  cat > "$DESKTOP_PATH" <<EOF
[Desktop Entry]
Name=Obsidian
Comment=Knowledge base and Markdown note-taking application
Exec=${WRAPPER_EXEC}
Terminal=false
Type=Application
Icon=obsidian
StartupWMClass=md.obsidian.Obsidian
StartupNotify=true
Categories=Office;
MimeType=x-scheme-handler/obsidian;application/x-obsidian-canvas;application/x-obsidian-base;
EOF
  chmod 0644 -- "$DESKTOP_PATH"
  if [[ "$IS_SYSTEM_ROOT" -eq 1 ]]; then
    chown root:root -- "$DESKTOP_PATH"
  fi
  log "Installed shadow desktop entry at ${DESKTOP_PATH}."
}

refresh_caches() {
  if [[ "$IS_SYSTEM_ROOT" -ne 1 ]]; then
    return 0
  fi

  if command -v update-desktop-database >/dev/null 2>&1 && [[ -d "$DESKTOP_DIR" ]]; then
    update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || warn "update-desktop-database returned non-zero."
  fi
}

# Resolve the desktop entry the way GNOME does: GLib honors XDG_DATA_DIRS
# precedence, so the resolved path proves which file actually "wins".
# Prints FILE/EXEC/MIME lines. Exit codes 2-4 mean "cannot verify".
resolve_desktop_entry() {
  python3 - "$DESKTOP_ID" <<'PY'
import sys
import warnings

warnings.filterwarnings("ignore")

desktop_id = sys.argv[1]
try:
    from gi.repository import GioUnix as Gio
except Exception:
    try:
        from gi.repository import Gio
    except Exception as exc:  # PyGObject not available
        sys.stderr.write("no-gi: %r\n" % (exc,))
        sys.exit(2)

try:
    info = Gio.DesktopAppInfo.new(desktop_id)
except Exception as exc:
    sys.stderr.write("lookup-error: %r\n" % (exc,))
    sys.exit(3)

if info is None:
    sys.stderr.write("not-found: %s\n" % desktop_id)
    sys.exit(4)

print("FILE " + (info.get_filename() or ""))
print("EXEC " + (info.get_string("Exec") or ""))
print("MIME " + (info.get_string("MimeType") or ""))
PY
}

entry_field() {
  local key="$1"
  awk -v k="$key" '$1 == k { sub("^" k " ", ""); print; exit }'
}

xdg_data_rank() {
  local target="${1%/}" index=0 dir
  local dirs="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  local IFS=':'
  for dir in $dirs; do
    [[ "${dir%/}" == "$target" ]] && { printf '%s\n' "$index"; return 0; }
    index=$((index + 1))
  done
  printf '999\n'
}

# Fallback used only when GLib cannot be queried (no python3-gi / headless).
verify_by_precedence() {
  [[ -f "$DESKTOP_PATH" ]] || die "Overlay desktop entry missing: ${DESKTOP_PATH}."

  if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$DESKTOP_PATH" || die "desktop-file-validate failed on ${DESKTOP_PATH}."
  fi

  local local_rank system_rank
  local_rank="$(xdg_data_rank "/usr/local/share")"
  system_rank="$(xdg_data_rank "/usr/share")"
  if [[ "$local_rank" -ge "$system_rank" ]]; then
    die "Cannot confirm overlay precedence (ranks: /usr/local/share=${local_rank}, /usr/share=${system_rank})."
  fi

  warn "Self-check could not run (python3-gi unavailable); overlay precedence verified logically only."
}

self_check() {
  if [[ "$IS_SYSTEM_ROOT" -ne 1 ]]; then
    if command -v desktop-file-validate >/dev/null 2>&1; then
      desktop-file-validate "$DESKTOP_PATH" || die "desktop-file-validate failed on ${DESKTOP_PATH}."
    fi
    log "Sandbox mode: validated desktop entry syntax (live shadow check skipped)."
    return 0
  fi

  local output
  if ! output="$(resolve_desktop_entry 2>/dev/null)"; then
    verify_by_precedence
    return 0
  fi

  local resolved_file resolved_exec resolved_mime failed=0
  resolved_file="$(printf '%s\n' "$output" | entry_field FILE)"
  resolved_exec="$(printf '%s\n' "$output" | entry_field EXEC)"
  resolved_mime="$(printf '%s\n' "$output" | entry_field MIME)"

  [[ "$resolved_file" == "$DESKTOP_PATH" ]] || {
    warn "Shadow did not win: GLib resolved '${resolved_file}', expected '${DESKTOP_PATH}'."
    failed=1
  }
  [[ "$resolved_exec" == "$WRAPPER_EXEC" ]] || {
    warn "Resolved Exec is '${resolved_exec}', expected '${WRAPPER_EXEC}'."
    failed=1
  }
  [[ "$resolved_mime" != *"application/pdf"* && "$resolved_mime" != *"text/markdown"* ]] || {
    warn "Resolved MimeType still advertises pdf/markdown: '${resolved_mime}'."
    failed=1
  }

  if [[ "$failed" -ne 0 ]]; then
    die "Self-check failed: the overlay is not the active desktop entry. Files were left in place for inspection."
  fi

  log "Self-check passed: overlay desktop entry is the active one (${DESKTOP_PATH})."
}

do_install() {
  ACTION_HINT=""
  require_privileges
  require_deb_installed
  ensure_not_running

  log "Installing Fcitx5/XWayland overlay for the installed Obsidian .deb..."

  install_wrapper
  install_desktop_entry
  refresh_caches
  self_check

  log "Overlay installation complete (package files untouched)."
}

do_uninstall() {
  ACTION_HINT=" --uninstall"
  require_privileges
  ensure_not_running

  log "Removing Obsidian overlay from ${ROOT_PREFIX:-/}..."

  rm -f -- "$WRAPPER_PATH"
  rm -f -- "$DESKTOP_PATH"
  rmdir --ignore-fail-on-non-empty -- "$DESKTOP_DIR" 2>/dev/null || true

  refresh_caches
  log "Overlay removed. The .deb package and /opt/Obsidian were not touched."
}

main() {
  parse_args "$@"
  configure_paths

  case "$ACTION" in
    install)   do_install ;;
    uninstall) do_uninstall ;;
    *)         die "Unexpected action: ${ACTION}" ;;
  esac
}

main "$@"

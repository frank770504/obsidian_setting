#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_NAME="$(basename -- "${BASH_SOURCE[0]}")"
readonly APP_NAME="Obsidian"
readonly DEFAULT_WM_CLASS="md.obsidian.Obsidian"

ACTION="install"
ROOT_DIR="/"
APPIMAGE_ARG=""

TMP_DIR=""
STAGE_DIR=""
BACKUP_DIR=""
INSTALL_DIR=""
SWAP_IN_PROGRESS=0

log() {
  printf '[obsidian-setup] %s\n' "$*"
}

warn() {
  printf '[obsidian-setup] WARNING: %s\n' "$*" >&2
}

die() {
  printf '[obsidian-setup] ERROR: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage:
  sudo ./${SCRIPT_NAME} [APPIMAGE_PATH]
  sudo ./${SCRIPT_NAME} --uninstall
  ./${SCRIPT_NAME} [--root DIR] [APPIMAGE_PATH | --uninstall]
  ./${SCRIPT_NAME} --help

Options:
  APPIMAGE_PATH   Path to an Obsidian-*.AppImage file.
                  Defaults to the newest Obsidian-*.AppImage in ${SCRIPT_DIR}.
  --uninstall     Remove Obsidian installed by this script.
                  Never touches user vaults or ~/.config/obsidian.
  --root DIR      Target root directory prefix (default: /).
                  Useful for non-root sandbox testing.
  -h, --help      Show this help message and exit.
EOF
}

cleanup() {
  local exit_code=$?

  if [[ "$SWAP_IN_PROGRESS" -eq 1 && -n "$BACKUP_DIR" && -d "$BACKUP_DIR" && ! -d "$INSTALL_DIR" ]]; then
    warn "Install swap failed; restoring previous installation from ${BACKUP_DIR}."
    mv -- "$BACKUP_DIR" "$INSTALL_DIR" || warn "Failed to restore ${BACKUP_DIR}."
  fi

  if [[ -n "$STAGE_DIR" && -d "$STAGE_DIR" ]]; then
    rm -rf -- "$STAGE_DIR" || true
  fi

  if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
    rm -rf -- "$TMP_DIR" || true
  fi

  exit "$exit_code"
}

trap cleanup EXIT

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --uninstall)
        ACTION="uninstall"
        shift
        ;;
      --root)
        [[ $# -ge 2 ]] || die "--root requires a directory argument."
        [[ -n "$2" ]] || die "--root directory cannot be empty."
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
        if [[ -n "$APPIMAGE_ARG" ]]; then
          usage >&2
          die "Unexpected extra argument: $1"
        fi
        APPIMAGE_ARG="$1"
        shift
        ;;
    esac
  done

  if [[ "$ACTION" == "uninstall" && -n "$APPIMAGE_ARG" ]]; then
    die "Cannot combine --uninstall with an AppImage path."
  fi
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

  INSTALL_DIR="${ROOT_PREFIX}/opt/${APP_NAME}"
  STAGE_DIR="${ROOT_PREFIX}/opt/${APP_NAME}.new"
  BACKUP_DIR="${ROOT_PREFIX}/opt/${APP_NAME}.old"
  WRAPPER_PATH="${ROOT_PREFIX}/usr/local/bin/obsidian"
  DESKTOP_DIR="${ROOT_PREFIX}/usr/share/applications"
  DESKTOP_PATH="${DESKTOP_DIR}/obsidian.desktop"
  ICON_ROOT="${ROOT_PREFIX}/usr/share/icons/hicolor"
}

require_privileges() {
  if [[ "$IS_SYSTEM_ROOT" -eq 1 && "$EUID" -ne 0 ]]; then
    die "System-wide ${ACTION} requires root privileges. Re-run with: sudo ./${SCRIPT_NAME}${ACTION_HINT:-}"
  fi
}

ensure_not_running() {
  if [[ "$IS_SYSTEM_ROOT" -eq 1 ]] && pgrep -f '^/opt/Obsidian/obsidian' >/dev/null 2>&1; then
    die "Obsidian is currently running (/opt/Obsidian/obsidian). Please close it before running ${ACTION}."
  fi
}

resolve_appimage() {
  local candidate=""
  if [[ -n "$APPIMAGE_ARG" ]]; then
    candidate="$APPIMAGE_ARG"
  else
    local matches=()
    shopt -s nullglob
    matches=("${SCRIPT_DIR}"/Obsidian-*.AppImage)
    shopt -u nullglob

    if [[ "${#matches[@]}" -eq 0 ]]; then
      die "No Obsidian-*.AppImage found in ${SCRIPT_DIR}. Pass an explicit path."
    fi

    candidate="$(printf '%s\n' "${matches[@]}" | sort -V | tail -n 1)"
  fi

  [[ -f "$candidate" && -r "$candidate" ]] || die "AppImage not found or not readable: ${candidate}"

  # Verify ELF magic header (\x7fELF) without executing the file.
  local magic=""
  magic="$(LC_ALL=C head -c 4 -- "$candidate" | od -An -tx1 | tr -d ' \n')"
  [[ "$magic" == "7f454c46" ]] || die "File does not look like a valid ELF AppImage: ${candidate}"

  APPIMAGE_PATH="$(cd -- "$(dirname -- "$candidate")" && pwd)/$(basename -- "$candidate")"
}

compute_elf_end_offset() {
  local file="$1"
  readelf -h -- "$file" | awk '
    /Start of section headers:/ { shoff = $5 }
    /Size of section headers:/  { shent = $5 }
    /Number of section headers:/ { shnum = $5 }
    END {
      if (shoff > 0 && shent > 0 && shnum > 0) {
        print shoff + (shent * shnum)
      }
    }
  '
}

extract_appimage() {
  local appimage="$1"
  local out_dir="$2"

  if command -v readelf >/dev/null 2>&1 && command -v unsquashfs >/dev/null 2>&1; then
    local offset=""
    offset="$(compute_elf_end_offset "$appimage")"
    if [[ -n "$offset" ]] && unsquashfs -q -no-progress -d "$out_dir" -o "$offset" "$appimage" >/dev/null 2>&1; then
      log "Extracted AppImage via unsquashfs (offset ${offset}, FUSE-free)."
      return 0
    fi
    warn "Direct unsquashfs extraction failed; falling back to --appimage-extract."
  fi

  local temp_copy="${TMP_DIR}/obsidian.AppImage"
  cp -- "$appimage" "$temp_copy"
  chmod 0755 -- "$temp_copy"
  (
    cd -- "$TMP_DIR"
    ./obsidian.AppImage --appimage-extract >/dev/null
  )
  rm -f -- "$temp_copy"
  [[ -d "${TMP_DIR}/squashfs-root" ]] || die "AppImage extraction produced no squashfs-root directory."
  if [[ "${TMP_DIR}/squashfs-root" != "$out_dir" ]]; then
    mv -- "${TMP_DIR}/squashfs-root" "$out_dir"
  fi
  log "Extracted AppImage via --appimage-extract fallback."
}

read_bundled_wm_class() {
  local extracted_dir="$1"
  local desktop_src=""
  local wm_class=""

  if [[ -f "${extracted_dir}/md.obsidian.Obsidian.desktop" ]]; then
    desktop_src="${extracted_dir}/md.obsidian.Obsidian.desktop"
  else
    local desktop_matches=()
    shopt -s nullglob
    desktop_matches=("${extracted_dir}"/*.desktop)
    shopt -u nullglob
    if [[ "${#desktop_matches[@]}" -gt 0 ]]; then
      desktop_src="${desktop_matches[0]}"
    fi
  fi

  if [[ -n "$desktop_src" ]]; then
    wm_class="$(awk -F= '/^StartupWMClass=/ { print $2; exit }' "$desktop_src" | tr -d '\r')"
  fi

  printf '%s\n' "${wm_class:-$DEFAULT_WM_CLASS}"
}

install_icons() {
  local extracted_dir="$1"
  local installed_count=0

  local icon_files=()
  shopt -s nullglob
  icon_files=(
    "${extracted_dir}"/usr/share/icons/hicolor/*/apps/obsidian.png
    "${extracted_dir}"/usr/share/icons/hicolor/*/apps/obsidian.svg
  )
  shopt -u nullglob

  if [[ "${#icon_files[@]}" -gt 0 ]]; then
    local icon_file rel_path
    for icon_file in "${icon_files[@]}"; do
      rel_path="${icon_file#"${extracted_dir}/usr/share/icons/hicolor/"}"
      install -Dm0644 -- "$icon_file" "${ICON_ROOT}/${rel_path}"
      installed_count=$((installed_count + 1))
    done
  elif [[ -f "${extracted_dir}/obsidian.png" ]]; then
    install -Dm0644 -- "${extracted_dir}/obsidian.png" "${ICON_ROOT}/512x512/apps/obsidian.png"
    installed_count=1
  elif [[ -f "${extracted_dir}/.DirIcon" ]]; then
    install -Dm0644 -- "${extracted_dir}/.DirIcon" "${ICON_ROOT}/512x512/apps/obsidian.png"
    installed_count=1
  else
    warn "No icon file found in extracted AppImage."
  fi

  log "Installed ${installed_count} icon file(s) under ${ICON_ROOT}."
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
    # Scope Fcitx5 IM variables to Obsidian on GNOME Wayland (XWayland + xwayland-native-scaling).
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
  local wm_class="$1"
  mkdir -p -- "$DESKTOP_DIR"
  cat > "$DESKTOP_PATH" <<EOF
[Desktop Entry]
Name=Obsidian
Comment=Knowledge base and Markdown note-taking application
Exec=/usr/local/bin/obsidian %U
Terminal=false
Type=Application
Icon=obsidian
StartupWMClass=${wm_class}
StartupNotify=true
Categories=Office;
MimeType=x-scheme-handler/obsidian;application/x-obsidian-canvas;application/x-obsidian-base;
EOF
  chmod 0644 -- "$DESKTOP_PATH"
  if [[ "$IS_SYSTEM_ROOT" -eq 1 ]]; then
    chown root:root -- "$DESKTOP_PATH"
  fi
  log "Installed desktop entry at ${DESKTOP_PATH} (StartupWMClass=${wm_class})."
}

refresh_caches() {
  if [[ "$IS_SYSTEM_ROOT" -ne 1 ]]; then
    return 0
  fi

  if command -v gtk-update-icon-cache >/dev/null 2>&1 && [[ -d "$ICON_ROOT" ]]; then
    gtk-update-icon-cache -f -t "$ICON_ROOT" >/dev/null 2>&1 || warn "gtk-update-icon-cache returned non-zero."
  fi

  if command -v update-desktop-database >/dev/null 2>&1 && [[ -d "$DESKTOP_DIR" ]]; then
    update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || warn "update-desktop-database returned non-zero."
  fi
}

run_self_checks() {
  if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$DESKTOP_PATH"
    log "Verified desktop entry with desktop-file-validate."
  fi

  if [[ "$IS_SYSTEM_ROOT" -ne 1 ]]; then
    return 0
  fi

  if [[ ! -f /etc/apparmor.d/obsidian ]]; then
    warn "AppArmor profile /etc/apparmor.d/obsidian not found; Chromium sandbox may fail under restricted userns."
  elif [[ -e /etc/apparmor.d/disable/obsidian ]]; then
    warn "AppArmor profile /etc/apparmor.d/obsidian is disabled in /etc/apparmor.d/disable/."
  elif command -v aa-status >/dev/null 2>&1; then
    if aa-status 2>/dev/null | grep -Eq '^[[:space:]]+obsidian$'; then
      log "Verified AppArmor profile 'obsidian' is loaded."
    else
      warn "AppArmor profile 'obsidian' exists at /etc/apparmor.d/obsidian but was not listed by aa-status."
    fi
  fi
}

do_install() {
  ACTION_HINT=""
  require_privileges
  ensure_not_running
  resolve_appimage

  log "Installing from ${APPIMAGE_PATH} into ${INSTALL_DIR}..."

  TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/obsidian-setup.XXXXXX")"
  local extracted_dir="${TMP_DIR}/squashfs-root"
  extract_appimage "$APPIMAGE_PATH" "$extracted_dir"

  [[ -f "${extracted_dir}/obsidian" ]] || die "Extracted AppImage does not contain an 'obsidian' binary."

  local wm_class=""
  wm_class="$(read_bundled_wm_class "$extracted_dir")"

  # Prepare atomic staging directory beside /opt/Obsidian.
  mkdir -p -- "$(dirname -- "$INSTALL_DIR")"
  rm -rf -- "$STAGE_DIR" "$BACKUP_DIR"
  mv -- "$extracted_dir" "$STAGE_DIR"

  chmod -R a+rX -- "$STAGE_DIR"
  chmod 0755 -- "${STAGE_DIR}/obsidian"
  if [[ -f "${STAGE_DIR}/obsidian-cli" ]]; then
    chmod 0755 -- "${STAGE_DIR}/obsidian-cli"
  fi
  if [[ -f "${STAGE_DIR}/chrome-sandbox" ]]; then
    chmod 0755 -- "${STAGE_DIR}/chrome-sandbox"
  fi
  if [[ "$IS_SYSTEM_ROOT" -eq 1 ]]; then
    chown -R root:root -- "$STAGE_DIR"
  fi

  # Perform atomic swap with rollback protection.
  SWAP_IN_PROGRESS=1
  if [[ -d "$INSTALL_DIR" ]]; then
    mv -- "$INSTALL_DIR" "$BACKUP_DIR"
  fi
  mv -- "$STAGE_DIR" "$INSTALL_DIR"
  SWAP_IN_PROGRESS=0

  if [[ -d "$BACKUP_DIR" ]]; then
    rm -rf -- "$BACKUP_DIR"
  fi

  install_wrapper
  install_icons "$INSTALL_DIR"
  install_desktop_entry "$wm_class"
  refresh_caches
  run_self_checks

  log "Obsidian installation complete."
}

do_uninstall() {
  ACTION_HINT=" --uninstall"
  require_privileges
  ensure_not_running

  log "Uninstalling Obsidian from ${ROOT_PREFIX:-/}..."

  rm -rf -- "$INSTALL_DIR"
  rm -f -- "$WRAPPER_PATH" "$DESKTOP_PATH"

  local icon_files=()
  shopt -s nullglob
  icon_files=(
    "${ICON_ROOT}"/*/apps/obsidian.png
    "${ICON_ROOT}"/*/apps/obsidian.svg
  )
  shopt -u nullglob
  if [[ "${#icon_files[@]}" -gt 0 ]]; then
    rm -f -- "${icon_files[@]}"
  fi

  refresh_caches
  log "Uninstall complete. User vaults and ~/.config/obsidian were not touched."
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

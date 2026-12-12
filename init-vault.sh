#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_NAME="$(basename -- "${BASH_SOURCE[0]}")"

VAULT_DIR=""
REMOTE_URL=""
MAX_FILE_MB=10
FORCE=0

log() {
  printf '[vault-init] %s\n' "$*"
}

warn() {
  printf '[vault-init] WARNING: %s\n' "$*" >&2
}

die() {
  printf '[vault-init] ERROR: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage:
  ./${SCRIPT_NAME} <VAULT_DIR> [OPTIONS]
  ./${SCRIPT_NAME} --help

Initialize or harden an Obsidian vault for GitLab sync (Ubuntu Desktop + Android)
with a conflict-free, token-safe .gitignore and a pre-commit large-file guard.

Options:
  --remote URL       Set or update the Git 'origin' remote URL
                     (e.g. git@gitlab.com:<group>/<vault>.git).
  --max-file-mb N    Maximum allowed staged file size in MB (default: 10).
                     Larger files should be hosted in Google Drive and linked.
  --force            Overwrite existing .gitignore and .git/hooks/pre-commit.
                     By default, existing files are preserved untouched.
  -h, --help         Show this help message and exit.
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --remote)
        [[ $# -ge 2 && -n "$2" ]] || die "--remote requires a non-empty URL."
        REMOTE_URL="$2"
        shift 2
        ;;
      --max-file-mb)
        [[ $# -ge 2 && "$2" =~ ^[1-9][0-9]*$ ]] || die "--max-file-mb requires a positive integer."
        MAX_FILE_MB="$2"
        shift 2
        ;;
      --force)
        FORCE=1
        shift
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
        if [[ -n "$VAULT_DIR" ]]; then
          usage >&2
          die "Unexpected extra argument: $1"
        fi
        VAULT_DIR="$1"
        shift
        ;;
    esac
  done

  if [[ -z "$VAULT_DIR" ]]; then
    usage >&2
    die "Missing required <VAULT_DIR> argument."
  fi
}

require_git() {
  command -v git >/dev/null 2>&1 || die "'git' is required but not installed."
}

init_git_repo() {
  mkdir -p -- "$VAULT_DIR"
  VAULT_DIR="$(cd -- "$VAULT_DIR" && pwd)"

  if [[ ! -d "${VAULT_DIR}/.git" ]]; then
    git -C "$VAULT_DIR" init -b main >/dev/null
    log "Initialized new Git repository (branch 'main') in ${VAULT_DIR}."
  else
    log "Using existing Git repository in ${VAULT_DIR}."
  fi

  # Display Unicode/CJK filenames cleanly in git status and diffs.
  git -C "$VAULT_DIR" config core.quotepath false
}

install_gitignore() {
  local target="${VAULT_DIR}/.gitignore"
  if [[ -e "$target" && "$FORCE" -ne 1 ]]; then
    warn "Preserving existing ${target} (pass --force to overwrite)."
    return 0
  fi

  cat > "$target" <<'EOF'
# Obsidian per-device workspace state (prevents constant merge conflicts)
.obsidian/workspace.json
.obsidian/workspace-mobile.json
.obsidian/graph.json
.obsidian/cache

# Keep obsidian-git settings local (protects Android HTTPS tokens & per-device config)
.obsidian/plugins/obsidian-git/data.json

# Obsidian trash
.trash/

# OS and editor noise
.DS_Store
Thumbs.db
*.tmp
*.swp
*.swo
*~
EOF
  log "Installed hardened .gitignore at ${target}."
}

install_pre_commit_hook() {
  local hooks_dir="${VAULT_DIR}/.git/hooks"
  local target="${hooks_dir}/pre-commit"
  mkdir -p -- "$hooks_dir"

  if [[ -e "$target" && "$FORCE" -ne 1 ]]; then
    warn "Preserving existing ${target} (pass --force to overwrite)."
    return 0
  fi

  local max_bytes=$((MAX_FILE_MB * 1024 * 1024))
  cat > "$target" <<EOF
#!/usr/bin/env bash
set -euo pipefail

readonly MAX_FILE_MB=${MAX_FILE_MB}
readonly MAX_BYTES=${max_bytes}

oversized=()
while IFS= read -r -d '' file; do
  size="\$(git cat-file -s ":\${file}" 2>/dev/null || echo 0)"
  if [[ "\$size" -gt "\$MAX_BYTES" ]]; then
    size_mb="\$(awk -v b="\$size" 'BEGIN { printf "%.2f", b / 1048576 }')"
    oversized+=("\${file} (\${size_mb} MB)")
  fi
done < <(git diff --cached --name-only --diff-filter=ACM -z)

if [[ "\${#oversized[@]}" -gt 0 ]]; then
  printf '[vault-guard] Commit blocked: staged file(s) exceed the %d MB limit:\n' "\$MAX_FILE_MB" >&2
  printf '  - %s\n' "\${oversized[@]}" >&2
  printf '\nHost large files in Google Drive and link them in your note instead.\n' >&2
  printf 'To unstage: git reset HEAD -- <file>\n' >&2
  printf 'To bypass once (not recommended): git commit --no-verify\n' >&2
  exit 1
fi
EOF
  chmod 0755 -- "$target"
  log "Installed pre-commit size guard (${MAX_FILE_MB} MB limit) at ${target}."
}

configure_remote() {
  if [[ -z "$REMOTE_URL" ]]; then
    return 0
  fi

  if git -C "$VAULT_DIR" remote get-url origin >/dev/null 2>&1; then
    git -C "$VAULT_DIR" remote set-url origin "$REMOTE_URL"
    log "Updated 'origin' remote to ${REMOTE_URL}."
  else
    git -C "$VAULT_DIR" remote add origin "$REMOTE_URL"
    log "Added 'origin' remote: ${REMOTE_URL}."
  fi
}

main() {
  parse_args "$@"
  require_git
  init_git_repo
  install_gitignore
  install_pre_commit_hook
  configure_remote

  log "Vault setup complete."
  log "Next: open ${VAULT_DIR} in Obsidian and configure obsidian-git (see doc/spec/vault-sync.md)."
}

main "$@"

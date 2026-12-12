# Vault Management & Multi-Device Sync Guide

This guide describes a self-managed, GitLab-backed Obsidian vault setup designed for **Ubuntu Desktop, macOS, and Android**, with **Google Drive** handling large (~250 MB) attachments.

## Architecture Summary

| Concern | Chosen Approach | Why |
| --- | --- | --- |
| **Vault topology** | Single unified vault (1 private GitLab repo) | Seamless `[[wikilinks]]` across all notes; single sync configuration per device. |
| **Notes & small images** | Private **GitLab** repository | Full Git history, line-level conflict resolution, zero server maintenance, avoids GitHub dependency and GitHub's 100 MB file ceiling. |
| **Large attachments (~250 MB)** | **Google Drive** (link-only) | Keeps the Git repo small and fast on mobile, saves Android storage, and avoids Git LFS complexity on Android. |
| **Size guardrail** | Local Git `pre-commit` hook (> 10 MB blocked) | Prevents accidentally committing a large binary into Git history. |
| **Sync client** | `obsidian-git` on both Ubuntu Desktop & Android | Automatic sync inside Obsidian on both devices without external Android widgets. |
| **`.obsidian/` config** | Shared `.obsidian/` with hardened `.gitignore` | Syncs themes, CSS snippets, hotkeys, and plugins while ignoring `workspace*.json` (conflict source) and `obsidian-git/data.json` (Android token safety). |

---

## Step 1: Create Your Private GitLab Repository & Credentials

1. On GitLab, create a new **private** repository (e.g., `obsidian-vault`) without initializing it if you already have local notes, or initialize with a `README` if starting fresh.
2. **Ubuntu Desktop authentication (SSH):**
   - Generate an SSH key if you do not already have one:
     ```bash
     ssh-keygen -t ed25519 -C "obsidian-desktop"
     ```
   - Add the public key (`~/.ssh/id_ed25519.pub`) to **GitLab → Preferences → SSH Keys**.
   - Test connectivity:
     ```bash
     ssh -T git@gitlab.com
     ```
3. **Android authentication (scoped HTTPS token):**
   - Android's `obsidian-git` uses `isomorphic-git` over HTTPS (SSH is not supported on mobile).
   - In GitLab, create a **Personal Access Token** (or **Project Access Token** if available on your tier) with **only** the `write_repository` scope and a sensible expiry date.
   - Store the token in your password manager—**never commit it to your vault**.

---

## Step 2: Bootstrap the Vault with `init-vault.sh`

Run [`init-vault.sh`](../../init-vault.sh) on a new or existing vault directory:

```bash
# New or existing vault + GitLab SSH remote
./init-vault.sh /path/to/your-vault \
  --remote git@gitlab.com:<username>/<vault-repo>.git

# Optional: customize the pre-commit file size limit (default: 10 MB)
./init-vault.sh /path/to/your-vault --max-file-mb 15
```

What `init-vault.sh` does (non-destructively by default; pass `--force` to overwrite existing `.gitignore` or hook):
- Initializes Git on branch `main` (if not already a Git repo) and sets `core.quotepath=false` so CJK/Unicode filenames display cleanly.
- Installs a hardened `.gitignore` that excludes:
  - `.obsidian/workspace.json` and `.obsidian/workspace-mobile.json`
  - `.obsidian/plugins/obsidian-git/data.json` (keeps your Android token local and allows independent desktop/mobile sync intervals)
  - `.obsidian/graph.json`, `.obsidian/cache`, `.trash/`, and OS/editor temporary files.
- Installs `.git/hooks/pre-commit` to block staging any file larger than `--max-file-mb` (default 10 MB).

Make your first commit and push from Ubuntu Desktop:

```bash
cd /path/to/your-vault
git add -A
git commit -m "Initialize Obsidian vault"
git push -u origin main
```

---

## Step 3: Configure `obsidian-git` on Ubuntu Desktop

1. Open your vault in Obsidian and install the **Git** (`obsidian-git`) community plugin.
2. Recommended settings in **Settings → Git**:
   - **Auto pull on startup:** Enabled
   - **Auto commit-and-sync interval (minutes):** `5`–`10`
   - **Auto backup after file change:** Optional (interval-based is quieter)
   - **Pull before push:** Enabled
   - **Commit message:** `vault backup: {{date}}`
   - **Authentication:** Uses your system `git` binary and SSH key automatically—no token needed on Desktop.
3. Open the **Command Palette** anytime with `Ctrl + P` (or the `>_` left ribbon icon) to run `Git: Commit-and-sync`, `Git: Pull`, or `Git: Edit remotes`.

---

## Step 3b: Add a MacBook (macOS)

macOS runs Desktop Obsidian with real system `git` + SSH, just like Ubuntu:

1. Ensure Git is installed (`git --version`), add your Mac's `~/.ssh/id_ed25519.pub` to **GitLab → Preferences → SSH Keys**, and verify with `ssh -T git@gitlab.com`.
2. **Clone into a non-iCloud folder:** If **iCloud Drive → Desktop & Documents Folders** is enabled, do **not** clone into `~/Documents` (mixing iCloud Drive with `.git` can corrupt Git objects). Clone into a local directory such as `~/Obsidian/Vault`:
   ```bash
   mkdir -p ~/Obsidian
   git clone git@gitlab.com:<username>/<vault-repo>.git ~/Obsidian/Vault
   ```
3. **Install the local >10 MB pre-commit hook** (Git does not sync `.git/hooks/` across clones):
   ```bash
   ./init-vault.sh ~/Obsidian/Vault
   ```
   *(Existing `.gitignore` and notes are preserved untouched.)*
4. Open `~/Obsidian/Vault` in Obsidian for macOS (**Open folder as vault**). Themes, hotkeys, snippets, and plugins come across via `.obsidian/`; enable the same `obsidian-git` auto-pull and sync interval settings (open Command Palette with `Cmd + P`).

---

## Step 4: Configure `obsidian-git` on Android

> **Prerequisite:** Push at least one commit (including `.gitignore`) to branch `main` from Ubuntu Desktop before cloning on Android.

1. Install **Obsidian** on Android and create a new **empty** local vault (e.g., `Notes`).
2. Tap **Settings** (gear icon) → **Community plugins** → **Turn on community plugins** → **Browse** → install and enable **Git** (`obsidian-git`).
3. In **Settings → Community plugins → Git**, configure **Authentication / Commit author**:
   - **Username on your git server:**
     - **Personal Access Token** (*GitLab → Edit profile → Access tokens*): your exact **GitLab username** (no `@`).
     - **Project Access Token** (*Project → Settings → Access tokens*): literally **`oauth2`**, with role **Maintainer** (GitLab's default `main` branch protection blocks `Developer` tokens from pushing).
   - **Password / Personal access token:** paste your scoped **`write_repository`** token (no leading/trailing spaces).
   - **Author name / email for commit:** your commit display name and email (or GitLab's private no-reply email; this only appears in `git log`, separate from the Git server login username above).
4. Open the **Command Palette** (swipe down from the top of the note area, or tap `≡` → **Command palette**) and run **Git: Clone an existing remote repo**:
   - **Remote URL:** `https://gitlab.com/<username>/<vault-repo>.git` *(must be `https://`, not `git@gitlab.com:`)*
   - **Directory for clone:** leave blank (clone into the vault root)
   - **Depth of clone:** leave blank (full clone)
5. **Force-close and reopen Obsidian** after cloning completes so synced `.obsidian/` themes and plugins load cleanly.
6. Enable recommended mobile settings in **Settings → Git**:
   - **Auto pull on startup:** Enabled
   - **Pull before push:** Enabled
   - **Auto commit-and-sync interval (minutes):** `5`–`10`

> **Token hygiene:** Because `.obsidian/plugins/obsidian-git/data.json` is listed in `.gitignore`, your Android token stays strictly on your phone and is never pushed to GitLab. Set a calendar reminder before the token's expiry date to rotate it.

### Android Troubleshooting (`push auth failed` / stuck at `Initializing fetch`)

- **Force-close Obsidian** (swipe away from Recent Apps) after any auth failure to clear stuck `isomorphic-git` state.
- **Check `.git/index.lock`:** If `Git: Pull` still hangs on `Initializing fetch`, open Android's **Files** app with hidden files enabled and delete `.git/index.lock` inside your vault folder if present.
- **Verify token & permissions from Desktop:**
  ```bash
  curl -sI -u "<username>:<token>" \
    "https://gitlab.com/<username>/<vault-repo>.git/info/refs?service=git-receive-pack" | head -n 1
  ```
  `HTTP/2 200` confirms valid write credentials; `401` / `403` means GitLab rejected the username, token scope (`write_repository`), or branch role.

---

## Step 5: Large Files (~250 MB) via Google Drive

1. Create a dedicated folder in Google Drive (e.g., `Obsidian-Large-Files/`).
2. Upload large PDFs, datasets, videos, or archives there and copy the Drive link.
3. Reference the file in your Markdown note:
   ```markdown
   - [Project Archive (250 MB)](https://drive.google.com/file/d/<FILE_ID>/view)
   ```
4. If you accidentally drop a large file into the vault on Ubuntu Desktop, the `.git/hooks/pre-commit` guard will block the commit and remind you to move it to Google Drive.

---

## Conflict Prevention & Recovery

- **Avoid editing the exact same note simultaneously offline** on Ubuntu and Android; let auto-pull finish when opening Obsidian on a device.
- **If a merge conflict happens on Desktop:** Run `git status` in the vault directory, resolve the `<<<<<<<` / `=======` / `>>>>>>>` markers in the affected `.md` file, then `git add <file> && git commit && git push`.
- **If `isomorphic-git` gets stuck on Android:** Push any unsynced edits from Desktop first, copy any unique local Android note edits aside, and re-clone the clean GitLab repo on Android.
- **Optional redundancy:** Because your vault is standard Git, you can periodically mirror it to a local external drive or a second private Git host with `git remote add backup <url> && git push backup main`.

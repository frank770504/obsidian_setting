# Vim Mode & Keybindings Guide

This guide documents the active Vim-motion configuration for Obsidian using built-in Vim key bindings, the **Vimrc Support** community plugin (`obsidian-vimrc-support`), and [`obsidian.vimrc`](../../obsidian.vimrc).

## Setup

1. Enable Obsidian's built-in Vim mode:
   - Open **Settings → Editor → Vim key bindings** and turn it **ON**.
2. Install and enable **Vimrc Support**:
   - Open **Settings → Community plugins → Browse**, search **Vimrc Support**, install, and enable it.
   - By default, **Vimrc Support** reads `.obsidian.vimrc` from the vault root.
3. Copy [`obsidian.vimrc`](../../obsidian.vimrc) to your vault root as `.obsidian.vimrc`:
   ```bash
   cp obsidian.vimrc "/path/to/Obsidian Vault/.obsidian.vimrc"
   ```
4. **Restart Obsidian** (or toggle **Vimrc Support** off and back on once) so the plugin loads `.obsidian.vimrc`.

### Multi-Device & GitLab Sync Behavior

- Because [`init-vault.sh`](../../init-vault.sh) does not exclude `.obsidian.vimrc` or `.obsidian/app.json`, `.obsidian.vimrc` syncs automatically across Ubuntu Desktop and macOS via GitLab (see [Vault Management & Multi-Device Sync Guide](vault-sync.md)).
- On mobile devices (such as Android without a hardware keyboard), Obsidian checks device-local `localStorage` rather than `.obsidian/app.json`'s `vimMode` flag, so enabling Vim mode on desktop does not disrupt touch editing on your phone.

---

## Active Configuration (`obsidian.vimrc`)

This flavor ports the plugin-free core of a lightweight Linux `vimrc`, keeps standard `<Esc>` (no `jj` insert mapping), adds Markdown wrapped-line movement, and adds minimal Obsidian note/tab navigation.

### Options & Editing Mappings

| Setting / Mapping | Mode | Action |
| --- | --- | --- |
| `set clipboard=unnamedplus` | Global | Sync yanks and system clipboard (supported by `Vimrc Support`) |
| `set tabstop=4` | Global | Set editor tab width to 4 |
| `j` / `k` → `gj` / `gk` | Normal, Visual (`nnoremap`, `vnoremap`) | Move by visual (wrapped) lines in Markdown prose |
| `<Space>sd` → `:noh<CR>` | Normal (`nnoremap`) | Clear search highlights |
| `J` → `` mzJ`z `` | Normal (`nnoremap`) | Join lines while preserving cursor position |
| `<C-d>` / `<C-u>` → `<C-d>zz` / `<C-u>zz` | Normal (`nnoremap`) | Half-page scroll and center screen |
| `n` / `N` → `nzz` / `Nzz` | Normal (`nnoremap`) | Next/previous search match and center screen |
| `<Space>o` / `<Space>O` → `o<Esc>0"_D` / `O<Esc>0"_D` | Normal (`nnoremap`) | Insert blank line below/above without leaving Normal mode |
| `<Space>d` → `"_d` | Normal, Visual (`nnoremap`, `vnoremap`) | Delete without overwriting default yank register |
| `<Space>dp` → `"_dp` | Normal, Visual (`nnoremap`, `vnoremap`) | Paste over selection without overwriting yank register |

### Obsidian Note & Tab Navigation (`exmap` + `obcommand`)

| Mapping | Ex Command | Obsidian Command ID | Action |
| --- | --- | --- | --- |
| `<C-o>` | `:back<CR>` (`exmap back`) | `app:go-back` | Navigate back in note history |
| `<C-i>` | `:forward<CR>` (`exmap forward`) | `app:go-forward` | Navigate forward in note history |
| `gt` | `:tabnext<CR>` (`exmap tabnext`) | `workspace:next-tab` | Switch to next open tab |
| `gT` | `:tabprev<CR>` (`exmap tabprev`) | `workspace:previous-tab` | Switch to previous open tab |
| `gd` | `:followlink<CR>` (`exmap followlink`) | `editor:follow-link` | Follow `[[wikilink]]` or Markdown link under cursor |

---

## Built-in Obsidian Keyboard Navigation

These default Obsidian shortcuts complement Vim motions without extra configuration:

| Action | Command ID | Ubuntu / Linux | macOS |
| --- | --- | --- | --- |
| Quick Switcher (fuzzy note jump) | `switcher:open` | `Ctrl + O` | `Cmd + O` |
| Command Palette | `command-palette:open` | `Ctrl + P` | `Cmd + P` |
| Next / Previous tab | `workspace:next-tab` / `workspace:previous-tab` | `Ctrl + Tab` / `Ctrl + Shift + Tab` | `Ctrl + Tab` / `Ctrl + Shift + Tab` |
| Jump to tab 1–8 / last tab | `workspace:goto-tab-1`..`8`, `workspace:goto-last-tab` | `Ctrl + 1` … `Ctrl + 9` | `Cmd + 1` … `Cmd + 9` |
| Close active tab | `workspace:close` | `Ctrl + W` | `Cmd + W` |
| Navigate back / forward | `app:go-back` / `app:go-forward` | `Ctrl + Alt + Left` / `Right` | `Cmd + Alt + Left` / `Right` |
| Follow link under cursor | `editor:follow-link` | `Alt + Enter` | `Alt + Enter` |
| Full-text search across vault | `global-search:open` | `Ctrl + Shift + F` | `Cmd + Shift + F` |

---

## CodeMirror Vim Compatibility Notes

Obsidian's Vim engine uses CodeMirror Vim wrapped by **Vimrc Support** (`v0.10.2`), which differs from standard Vimscript in several ways:

- **No `mapleader` / `<Leader>`:** CodeMirror Vim does not implement `let mapleader = " "`. Write `<Space>` directly (capital `S`) in mappings (e.g., `<Space>sd`, `<Space>d`).
- **No `xnoremap`:** Visual-mode mappings use `vnoremap` / `vmap` instead of `xnoremap`.
- **Ex-command mappings require `<CR>`:** Without `<CR>`, mappings like `nmap gt :tabnext` open the bottom `:` prompt and wait for Enter instead of executing immediately.
- **Full-line comments only:** **Vimrc Support** only skips lines whose trimmed text starts with `"`. Inline trailing comments on mapping or `set` lines cause errors.
- **No full Vim `set` options or Vim plugins:** Options such as `hlsearch`, `incsearch`, `number`, `relativenumber`, `list`, `undofile`, `cursorcolumn`, and `colorcolumn`, as well as external plugin commands (`:Files`, `:Rg`, `airline`, `fugitive`, `vim-plug`), are omitted from [`obsidian.vimrc`](../../obsidian.vimrc).

---

## Optional Enhancements (Not Currently Enabled)

The following third-party community plugins are **not** currently installed or tested in this setup, but may be useful later:

- **Automatic Fcitx5 switching on `<Esc>` (e.g., `Vim IM Select`):** On Ubuntu with Fcitx5, pressing `<Esc>` while Chinese input is active leaves Fcitx5 enabled in Normal mode. An IM-switcher plugin can invoke `/usr/bin/fcitx5-remote -c` when returning to Normal mode. *(If you adopt an OS-specific IM switcher across Ubuntu and macOS, ignore that plugin's local `data.json` in your vault's `.gitignore` so each OS keeps its own executable path.)*
- **Relative line numbers (e.g., `Relative Line Numbers`):** Obsidian's built-in editor only provides absolute line numbers; a community plugin is needed if you want `5j` / `8k` relative numbering.

# Importing Notes from Notion to Obsidian

This guide covers migrating a Notion workspace into a **GitLab-synced Obsidian vault** using Obsidian's official **Importer** plugin (`obsidian-importer`) and the **Notion API connection**, while staying compatible with the >10 MB pre-commit guard and Google Drive large-file workflow.

## Notion (API) vs. Notion (.zip) in Obsidian Importer

Obsidian's official **Importer** community plugin supports two Notion import modes (see [Obsidian Help: Import from Notion](https://obsidian.md/help/import/notion)):

| Mode | Best For | Key Differences |
| --- | --- | --- |
| **`Notion (API)` (Recommended for Obsidian 1.15+)** | Preserving Notion databases, properties, and formulas | Converts Notion databases directly into **Obsidian Bases** (`.base`) and YAML properties; no manual `.zip` export step; requires creating a temporary Notion internal connection (`ntn_...`) and selecting accessible top-level pages. |
| **`Notion (.zip)` (HTML export)** | Very large workspaces or keeping an offline archive | Export from Notion as **HTML** (not raw Markdown) with *Include subpages* and *Create folders for subpages* enabled. No Notion API rate limits and leaves a local `.zip` backup. |

---

## Step 1: Pre-Import Safety (Desktop)

1. Commit and push your current vault (`Ctrl + P` → `Git: Commit-and-sync`).
2. **Temporarily pause auto-sync** in **Settings → Git** (set *Auto commit-and-sync interval* to `0`) so half-imported or unorganized notes are not pushed mid-migration.

---

## Step 2: Create a Notion Internal Connection

1. Open Notion's internal integrations page: `https://www.notion.so/profile/integrations/internal`
2. Click **New connection** (or **New integration**):
   - **Name:** `Obsidian Importer`
   - **Authentication:** `Access token`
   - **Installable in / Workspace:** select your Notion workspace → **Create connection**
3. Under the **Configuration** tab, reveal and copy the **Access token** (`ntn_...`).
4. Under the **Content access** tab, select the top-level Notion pages and databases you want to import *(nested sub-pages inside them are included automatically)*.

---

## Step 3: Run the Import in Obsidian

1. Open **Settings → Community plugins → Browse** → install and enable **Importer** (official plugin by Obsidian).
2. Open **Importer** (`Ctrl + P` → `Importer: Open Importer`).
3. Configure:
   - **File format:** `Notion (API)`
   - **API token:** click **Link...** → enter an ID (e.g., `notion`) → paste your `ntn_...` token
   - **Output folder:** set a staging folder such as `Notion-Import` so existing vault notes remain untouched
4. Click **Load** to fetch your authorized pages/databases, review import options (covers, properties, Bases), and click **Import**.

---

## Step 4: Rearrange Imported Files Without Breaking Links

Notion imports often place many files at the top level of the vault or staging folder. You can reorganize them into folders **without breaking any internal links**, as long as you move them **inside Obsidian**:

1. **Enable automatic link updates while reorganizing:**
   - Open **Settings → Files and links → Automatically update internal links** and turn it **ON**.
   - **What the note *"Turn off to be prompted to update links after renaming a file"* means:**
     - **ON:** Renaming or moving a file inside Obsidian silently rewrites all `[[wikilinks]]`, Markdown links, and embeds pointing to it—no popup dialog.
     - **OFF (Obsidian's default):** Every rename/move pops up a confirmation dialog asking whether to update links. Obsidian defaults this to OFF to avoid unexpected mass edits across heavily linked vaults, to support "archive & replace" workflows (where existing links should stay pointed at a newly created replacement note), and to skip unnecessary scans on brand-new drafts.
   - Turning it **ON** during Notion cleanup saves clicking through prompts on every move, and Git lets you inspect or revert any bulk link change.
2. **Move files inside Obsidian (not with `mv` in terminal or a file manager):**
   - Create your target folders in Obsidian's File Explorer (`Projects/`, `Areas/`, `Resources/`, `attachments/`).
   - Select multiple files with `Ctrl + Click` or `Shift + Click` and drag-and-drop them into folders (or press `Ctrl + P` → **Move file to another folder**).
   - Moving files *outside* Obsidian will not rewrite relative links.
3. **Keep future attachments tidy:**
   - In **Settings → Files and links → Default location for new attachments**, select **In the folder specified below** → `attachments`.

---

## Step 5: Audit Large Attachments (> 10 MB) & Secrets

Before committing to GitLab, check for oversized attachments and ensure no Notion token landed in tracked files:

```bash
# 1. List any imported files larger than 10 MB
find "/path/to/Obsidian Vault" -path '*/.git' -prune -o -type f -size +10M -exec ls -lh {} +

# 2. Confirm no Notion API token (ntn_) appears inside tracked vault files
grep -rn "ntn_" "/path/to/Obsidian Vault" --exclude-dir=.git || echo "CLEAN"
```

- For any file **> 10 MB**: upload it to your dedicated **Google Drive** folder (`Obsidian-Large-Files/`), replace its local link/embed in the note with the Google Drive URL, and delete the local > 10 MB copy.

---

## Step 6: Revoke Token, Commit, & Sync to Mobile

1. Once the import looks good, **delete/revoke the `Obsidian Importer` connection** in Notion (and optionally disable/uninstall the **Importer** plugin in Obsidian).
2. Commit and push from Desktop (your `.git/hooks/pre-commit` guard will automatically verify no > 10 MB files are staged):
   ```bash
   cd "/path/to/Obsidian Vault"
   git status
   git add -A
   git commit -m "Import notes from Notion"
   git push
   ```
3. Re-enable **Auto commit-and-sync interval** (`5`–`10` min) in **Settings → Git** on Desktop.
4. On **Android** (and **macOS**, if configured), open Obsidian and run **`Git: Pull`** from the Command Palette (use Wi-Fi for the initial pull if the import is large).

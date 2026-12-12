" =============================================================================
" obsidian.vimrc — minimal Vim config for Obsidian (Vimrc Support plugin)
"
" Derived from vimrc.lite (core Vim motions only; plugin-free).
" Copy to <vault>/.obsidian.vimrc and reload/restart Obsidian.
" Note: CodeMirror Vim uses <Space> directly (no mapleader/<Leader>)
"       and requires <CR> on Ex-command mappings.
" =============================================================================

" 1. BASICS (supported by obsidian-vimrc-support)
set clipboard=unnamedplus
set tabstop=4

" 2. MARKDOWN WRAPPED-LINE NAVIGATION
nnoremap j gj
nnoremap k gk
vnoremap j gj
vnoremap k gk

" 3. CORE EDITING & CENTERING (from vimrc.lite, <Leader> -> <Space>)
nnoremap <Space>sd :noh<CR>
nnoremap J mzJ`z
nnoremap <C-d> <C-d>zz
nnoremap <C-u> <C-u>zz
nnoremap n nzz
nnoremap N Nzz

" Insert blank line below/above without leaving Normal mode
nnoremap <Space>o o<Esc>0"_D
nnoremap <Space>O O<Esc>0"_D

" Delete / paste without overwriting default yank register
nnoremap <Space>d "_d
vnoremap <Space>d "_d
nnoremap <Space>dp "_dp
vnoremap <Space>dp "_dp

" 4. OBSIDIAN NOTE & TAB NAVIGATION
exmap back obcommand app:go-back
exmap forward obcommand app:go-forward
nnoremap <C-o> :back<CR>
nnoremap <C-i> :forward<CR>

exmap tabnext obcommand workspace:next-tab
exmap tabprev obcommand workspace:previous-tab
nnoremap gt :tabnext<CR>
nnoremap gT :tabprev<CR>

exmap followlink obcommand editor:follow-link
nnoremap gd :followlink<CR>

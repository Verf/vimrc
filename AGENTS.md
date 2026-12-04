# AGENTS.md

Personal Neovim configuration for Neovim 0.13 nightly.

## Directory Structure

```
nvim/
├── init.lua                  # Entry point, enables vim.loader, defines _G.MyGroup augroup
├── plugin/                   # Auto-loaded config (alphanumeric order)
│   ├── 10_options.lua        # Core options, Neovide, shell (Windows/Linux: fish), UI, diagnostics, grep
│   ├── 20_keymaps.lua        # Global keymaps
│   ├── 30_autocmds.lua       # Global autocommands (auto-save, terminal, etc.)
│   ├── 40_commands.lua       # Custom commands (:Grep)
│   ├── 45_bigfile.lua        # Mark large files before enabling expensive features
│   ├── 50_lsp.lua            # LSP config (vim.lsp.config built-in API, no nvim-lspconfig)
│   ├── 80_mini/              # mini.nvim ecosystem (00–81)
│   └── 90_plugins/           # External plugins (10–62)
├── lua/plugins/              # Custom Lua modules (files/ is the buffer file manager)
├── doc/                      # Local help (:help files-manager)
├── tests/                    # Headless config and file-manager tests
├── snippets/                 # mini.snippets snippets
├── after/ftplugin/           # Filetype-specific overrides
├── stylua.toml
└── nvim-pack-lock.json
```

## Loading System

### Plugin Manager
Built-in `vim.pack` (`:help vim.pack`). Track `nvim-pack-lock.json` for reproducible plugin revisions. No lazy.nvim, no packer.

### Deferred Loading
Defined in `plugin/80_mini/00_mini.lua` via `mini.misc`:

| Helper | Trigger |
|--------|---------|
| `Config.now(f)` | Immediately at startup |
| `Config.later(f)` | After `UIEnter` |
| `Config.now_if_args(f)` | `now` if files on cmdline, else `later` |
| `Config.on_event(ev, f)` | On Neovim event |
| `Config.on_filetype(ft, f)` | On filetype match |

### Load Order
Files in `plugin/` load alphanumerically:
- `10_` Options → `20_` Keymaps → `30_` Autocommands → `40_` Commands → `45_` Large files → `50_` LSP
- `80_mini/` mini.nvim (00 must load first — defines `Config.*` and `_G.MyGroup`)
- `90_plugins/` External plugins

## Key Conventions

| Rule | Detail |
|------|--------|
| Leader | `<leader>` = `Space`, `<localleader>` = `,` |
| Indent | 4 spaces, no tabs; `stylua.toml` enforces |
| Quotes | Single quotes preferred |
| Comments | Chinese |
| Line endings | Unix (`\n`) |
| Shell | Windows/Linux: `fish`; when unavailable, keep default |
| Mouse | Enabled in all modes |
| Clipboard | Explicit `<leader>y` / `<leader>p` use the system clipboard; the default register stays separate |

### Keymaps
- **Every keymap must have `desc`** (feeds which-key)
- `remap = false` (the default)
- Plugin keymaps set alongside plugin config, not in `20_keymaps.lua`
- `g` prefix maps use physical key positions (no remap)
- `w`/`e`/`b` remapped to custom subword motion (`lua/plugins/subword.lua`)

### Autocommands
- `plugin/` files → use `_G.MyGroup` (defined in `init.lua`, `clear = true`)
- `lua/plugins/` modules → use their own augroup

### Plugin Config Pattern
```lua
Config.now(function()
    require('plugin').setup { ... }
end)
```

## Plugin Inventory

### mini.nvim (`plugin/80_mini/`)

| File | Purpose |
|------|---------|
| `00_mini.lua` | Config helpers (`Config.now`/`later`/etc.) |
| `10_mini.icons.lua` | Icon provider + mock nvim-web-devicons |
| `11_mini.misc.lua` | `setup_auto_root`, `setup_restore_cursor` |
| `12_mini.keymap.lua` | Keymap explorer |
| `20_mini.hipatterns.lua` | Highlight TODO/FIXME/hex colors |
| `21_mini.trailspace.lua` | Trailing whitespace highlight |
| `30_mini.ai.lua` | Text objects (+ treesitter class/function) |
| `31_mini.comment.lua` | Comment toggle |
| `32_mini.pairs.lua` | Auto-pairs |
| `33_mini.surround.lua` | Surround (ma/md/mc) |
| `34_mini.align.lua` | Text alignment |
| `35_mini.splitjoin.lua` | Split/join |
| `36_mini.operators.lua` | Sort/replace operators |
| `37_mini.move.lua` | Move lines (M-arrows) |
| `40_mini.jump.lua` | Jump labels (f/F/t/T) |
| `41_mini.jump2d.lua` | 2D jump (gw/gs/gl/,) |
| `50_mini.diff.lua` | Diff overlay (number column) |
| `51_mini.git.lua` | Git integration |
| `52_mini.bufremove.lua` | Buffer delete with confirmation for unsaved changes (<leader>x) |
| `53_mini.sessions.lua` | Session management |
| `54_mini.visits.lua` | Visit tracking |
| `55_mini.cmdline.lua` | Enhanced cmdline |
| `60_mini.completion.lua` | LSP completion (2-stage, fallback `<C-n>`) |
| `61_mini.snippets.lua` | Snippet engine |
| `70_mini.pick.lua` | Fuzzy picker (<leader>f/<leader>b) |
| `71_mini.extra.lua` | Extra pickers (oldfiles, LSP, git, etc.) |
| `80_mini.statusline.lua` | Statusline |
| `81_mini.tabline.lua` | Tabline |

### External Plugins (`plugin/90_plugins/`)

| File | Plugin | Purpose |
|------|--------|---------|
| `10_deepwhite.lua` | deepwhite.nvim | Colorscheme |
| `13_scope.lua` | custom → `lua/plugins/tab_scope.lua` | Tab-isolated buffer listing |
| `14_files.lua` | custom → `lua/plugins/files/` | Editable directory buffers, confirmed writes, OS trash |
| `15_flatten.lua` | flatten.nvim | Open external files in current Neovim |
| `20_treesitter.lua` | nvim-treesitter | Use installed parsers + textobjects |
| `22_spider.lua` | custom → `lua/plugins/subword.lua` | CamelCase/subword w/e/b |
| `40_whichkey.lua` | which-key.nvim | Keymap hints |
| `50_conform.lua` | conform.nvim | Formatting (ruff, stylua, prettier, etc.) |
| `51_quicker.lua` | custom → `lua/plugins/quickfix.lua` | Quickfix expand/collapse/toggle |
| `52_codediff.lua` | codediff.nvim | Code diff tools |
| `54_render_markdown.lua` | render-markdown.nvim | Markdown rendering; preserves code fences, Setext underline rows, comments, and raw math |
| `60_fold.lua` | custom → `lua/plugins/fold.lua` | Treesitter foldtext + foldcolumn icons |
| `62_path_completion.lua` | custom → `lua/plugins/path_completion.lua` | Python path completion alongside mini.completion |

### Custom Modules (`lua/plugins/`)

| Module | Replaces | Key features |
|--------|----------|--------------|
| `bigfile.lua` | legacy `faster.lua` | Buffer-local feature guards for regular files ≥ 2 MiB |
| `treesitter_parsers.lua` | — | Configured parser list, maintenance commands, and offline `PackChanged` check |
| `subword.lua` | chrisgrieser/nvim-spider | w/e/b with `vim.v.count1`; operator-pending mode |
| `tab_scope.lua` | tiagovla/scope.nvim | TabLeave unlist / TabEnter restore |
| `quickfix.lua` | stevearc/quicker.nvim | Virtual context lines without changing Quickfix items; quickfixtextfunc |
| `fold.lua` | — | TS-highlighted foldtext + foldcolumn icons; per-buffer cache |
| `path_completion.lua` | — | Async Python path completion using native `complete()`; no LSP client |
| `files/` | Oil-like local subset | `:Files`, `-`, ID-based edits, safe planning, OS trash, buffer rename sync |

### File Manager
- Startup registration via `Config.now`; takes over directory buffers and disables netrw and the built-in `dir` browser.
- `acwrite` buffers: filesystem writes only through confirmed `BufWriteCmd`, never autosave.
- Modules: `init`, `view`, `state`, `planner` (includes parsing), `executor`, `fs`, `deletion`.
- Delete from the original path: Windows Recycle Bin; on Linux `trash-put`, then `gio trash`, or permanent deletion (shown in confirmation) if neither is installed. Never fall back after a tool error.
- Preserve legacy `.nvim-files-trash/` data. `.nvim-files-stage-*` is temporary rename staging only; clean up only when empty.
- Cross-buffer paste and cross-device moves are intentionally unsupported in the first version.
- Explicit `files://` URIs can be restored from a session script. Native `:mksession` with the current options does not automatically save these `acwrite` windows or their pending edits.
- Tests: `nvim --headless -u NONE -l tests/files/run.lua`.
- Help: `doc/files-manager.txt`; regenerate `doc/tags` with `:helptags doc` after changing tags.

### Experimental UI2
- Enable once when a UI attaches; `NVIM_UI2=0` or an initialization failure keeps the classic command line. Headless runs also use the classic command line.
- Tests: `nvim --headless -u NONE -l tests/config/ui2.lua`.

### Quickfix Context
- `>` adds two context lines on each side (up to 20); `<` hides context. Context is virtual and non-selectable, so list entries, messages, selection and jump order are unchanged.
- Expansion is tracked by Quickfix history ID. Preview uses loaded buffer text or bounded disk reads, never opens source buffers. Location lists keep native formatting and mappings.
- Tests: `nvim --headless -u NONE -l tests/quickfix/run.lua`.

### Tree-sitter Parser Maintenance
- Install/synchronize explicitly with `:TSParsersSync`; use `:TSParsersCheck` for an offline check. Successful Tree-sitter package updates trigger only the offline check. Restart after syncing.
- `scripts/treesitter-parsers.lua` runs in a fresh headless process; it checks installed grammar revisions, ABI and queries against the current plugin checkout. No parser downloads on normal startup or file open.
- The `diff` parser is bundled in 0.13 and excluded from the managed set. An existing user parser is reported, not silently removed.
- Tests: `nvim --headless -u NONE -l tests/treesitter/run.lua`.

### Large Files and Structural Selection
- Files at least 2 MiB are marked before loading, including on `:edit!`. LSP, Tree-sitter highlighting, expression folds and Markdown rendering skip marked buffers. Filetype, undo and swap stay unchanged. Macros use native `@`.
- `<CR>` / `<BS>` use the public `vim.treesitter.select()` API for supported filetypes. Without a parser they fall back only to an attached LSP that supports `selectionRange`.

### Python Path Completion
- In `open()`, `io.open()`, `Path()`, and `pathlib.Path()`, the first character of a single-line quoted path triggers the menu. Other single-line strings need a directory separator in the path.
- Relative paths resolve against the effective editor working directory (`:pwd`), not the script directory. `~/` expands only for lookup; use Python `expanduser()` or an absolute path at runtime.
- Selecting a directory and accepting it with `<CR>` or `<C-y>` opens the next level. Keep `<C-x><C-f>` as the manual fallback. Set `vim.b.path_completion_disable = true` to opt out.
- Tests: `nvim --headless -u NONE -l tests/path_completion/run.lua` (with this config active for the embedded child).

### LSP Servers
Configured in `50_lsp.lua` via `vim.lsp.config()` (Neovim built-in API):
- `ruff` — Python lint + organize imports
- `ty` — Python type checker
- `nushell` — Nu IDE support
- `lua_ls` — Lua Language Server
- `vls` — Vue 2 (Vetur, Node ≤16)

## Workflow

### Windows Explorer Integration
- `scripts/windows/install.ps1` installs the per-user Rio launcher and classic Explorer verb. It registers default-app candidates but never changes `UserChoice`.
- Only the dedicated Rio instance is reused. Do not start a shared RPC listener in `init.lua` or in ordinary Neovim instances.
- Run `scripts/windows/test.ps1` for a real Rio smoke test; `-Shell` additionally tests temporary registration and uninstallation when the integration is not installed.

### Editing Behavior
- Auto-save only on `FocusLost` for ordinary named buffers. Switching buffers and forced quits do not auto-save.
- EOF centering uses native `scrolloffpad`; terminals opt out.
- Editing regression tests (using this config as the active Neovim config): `nvim --headless -u NONE -l tests/config/run.lua`.

### Making Changes
1. Edit the relevant file(s) — see inventory above for which file controls what
2. Run `stylua` on changed Lua files (or rely on conform.nvim's auto-format)
3. **After every change, auto-commit**, and then push.

Use conventional commit scopes matching the area changed. Examples:
```
git commit -m "mini.pick: use git ls-files to bypass security software I/O hooks"
git commit -m "completion: refine Python path triggers"
git commit -m "audit: remove deprecated shapeim references"
```

### Do Not
- ❌ **Do NOT** introduce `lazy.nvim`, `packer`, or any alternative plugin manager
- ❌ **Do NOT** create autocommands in `plugin/` without `group = _G.MyGroup`
- ❌ **Do NOT** add keymaps without a `desc` field
- ❌ **Do NOT** use `2>nul` in shell commands — use `2>/dev/null` (this runs under msys2 bash)
- ❌ **Do NOT** add plugins that conflict with existing mini.nvim modules
- ❌ **Do NOT** change shell config (fish) without understanding implications
- ❌ **Do NOT** forget to update this file when adding/removing plugins

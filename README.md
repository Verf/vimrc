# vimrc
My personal vimrc for neovim
```bash
git clone https://github.com/Verf/vimrc.git ~/.config/nvim
```

### Experimental UI2

The experimental messages UI is enabled when a UI attaches. Set `NVIM_UI2=0` before launching Neovim or Neovide to use the classic command line. Headless runs use the classic command line automatically.

### Tree-sitter parsers

- First setup: run `:TSParsersSync`, then restart Neovim. Parser installation does not run during normal startup or when opening a file.
- After a Tree-sitter or textobjects plugin update, `vim.pack` triggers an offline check. If revisions or artifacts are missing, run `:TSParsersSync`; `:TSParsersSync!` rebuilds the configured set. `:TSParsersCheck` checks parser revisions, ABI and queries without downloading anything.
- Sync needs `tree-sitter`, `curl`, `tar`, and a C compiler. If Windows reports a parser file is in use, close Neovim instances and run this from the config directory:

  ```sh
  nvim --headless -u NONE -i NONE -l scripts/treesitter-parsers.lua sync
  ```

- `diff` uses a parser bundled with Neovim 0.13 on new setups. If the check reports an older user copy, `:TSUninstall diff` and a restart let the bundled parser take over.

### External tools

Neovim finds tools through its own `PATH`. On Windows, install them with Scoop/winget or the upstream binaries; on Linux, use the distribution package manager or upstream install instructions. Restart the terminal or Neovide after changing `PATH`.

| Feature | Executables |
|---|---|
| Plugin management, project search, parsers | `git`, `rg`, `tree-sitter`, `curl`, `tar`, C compiler |
| Python | `ruff` (lint, imports and formatting), `ty` (type checking) |
| Lua | `lua-language-server`, `stylua` |
| Nushell | `nu`, `nufmt` |
| TOML / YAML | `tombi`, `yamlfmt` |
| JS / TS / JSON / Vue formatting | `prettier` |
| Vue 2 LSP (only if needed) | `vls` and a compatible Node environment |

Use `:checkhealth vim.lsp`, `:ConformInfo`, or `:echo exepath('tool-name')` to distinguish an unavailable executable from a configuration issue. `fish` is optional; Neovim keeps its default shell if it cannot find it.

### Python path completion

Type `open("da` or `Path("da` to complete relative to Neovim's current working directory (`:pwd`), just like Python resolves paths relative to its working directory at runtime. Accept a directory with `<CR>` or `<C-y>` to continue into it. `<C-x><C-f>` is still available for manual filename completion.

`~/` expands for lookup only; use `Path(...).expanduser()` in Python if the path begins with `~`.

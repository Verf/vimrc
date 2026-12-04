# vimrc
My personal vimrc for neovim
```bash
git clone https://github.com/Verf/vimrc.git ~/.config/nvim
```

### Tree-sitter parsers

- First setup: run `:TSParsersSync`, then restart Neovim. Parser installation does not run during normal startup or when opening a file.
- After a Tree-sitter or textobjects plugin update, `vim.pack` triggers an offline check. If revisions or artifacts are missing, run `:TSParsersSync`; `:TSParsersSync!` rebuilds the configured set. `:TSParsersCheck` checks parser revisions, ABI and queries without downloading anything.
- Sync needs `tree-sitter`, `curl`, `tar`, and a C compiler. If Windows reports a parser file is in use, close Neovim instances and run this from the config directory:

  ```sh
  nvim --headless -u NONE -i NONE -l scripts/treesitter-parsers.lua sync
  ```

- `diff` uses a parser bundled with Neovim 0.13 on new setups. If the check reports an older user copy, `:TSUninstall diff` and a restart let the bundled parser take over.

### Python path completion

Type `open("da` or `Path("da` to complete relative to Neovim's current working directory (`:pwd`), just like Python resolves paths relative to its working directory at runtime. Accept a directory with `<CR>` or `<C-y>` to continue into it. `<C-x><C-f>` is still available for manual filename completion.

`~/` expands for lookup only; use `Path(...).expanduser()` in Python if the path begins with `~`.

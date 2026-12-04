# vimrc
My personal vimrc for neovim
```bash
git clone https://github.com/Verf/vimrc.git ~/.config/nvim
```

### Python path completion

Type `open("da` or `Path("da` to complete relative to Neovim's current working directory (`:pwd`), just like Python resolves paths relative to its working directory at runtime. Accept a directory with `<CR>` or `<C-y>` to continue into it. `<C-x><C-f>` is still available for manual filename completion.

`~/` expands for lookup only; use `Path(...).expanduser()` in Python if the path begins with `~`.

vim.pack.add {
    { src = 'https://github.com/nvim-treesitter/nvim-treesitter', version = 'main' },
    { src = 'https://github.com/nvim-treesitter/nvim-treesitter-textobjects', version = 'main' },
}

Config.now(function()
    local bigfile = require 'plugins.bigfile'
    -- 确保 Neovim 内置 parser（vim、vimdoc、lua、c 等）可被发现
    -- Neovim 0.12 将内置 parser 安装在与标准 runtimepath 不同的路径下
    do
        local base = vim.fn.fnamemodify(vim.env.VIM, ':h:h')
        local parser_dir = base .. '/lib/nvim/parser'
        if vim.fn.isdirectory(parser_dir) == 1 then vim.opt.rtp:prepend(vim.fn.fnamemodify(parser_dir, ':h')) end
    end

    local languages = {
        -- config
        'xml',
        'json',
        'yaml',
        'toml',
        -- git
        'diff',
        -- text
        'regex',
        -- front & vue
        'vue',
        'html',
        'css',
        'javascript',
        'typescript',
        'tsx',
        'scss',
        'http',
        -- backend
        'java',
        'javadoc',
        'properties',
        -- python
        'python',
        'rst',
        -- shell & sql
        'nu',
        'bash',
    }

    -- 确保parser均已安装
    local isnt_installed = function(lang) return #vim.api.nvim_get_runtime_file('parser/' .. lang .. '.*', false) == 0 end
    local to_install = vim.tbl_filter(isnt_installed, languages)
    if #to_install > 0 then require('nvim-treesitter').install(to_install) end

    -- 插入Neovim自带的tree-sitter
    for _, lang in ipairs { 'c', 'lua', 'markdown', 'markdown_inline', 'query', 'vim', 'vimdoc' } do
        table.insert(languages, lang)
    end

    local filetypes = {}
    for _, lang in ipairs(languages) do
        for _, ft in ipairs(vim.treesitter.language.get_filetypes(lang)) do
            table.insert(filetypes, ft)
        end
    end

    local foldexpr = 'v:lua.vim.treesitter.foldexpr()'
    local indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    local function apply_folds(buf)
        local big = bigfile.is_big(buf)
        local use_expr = not big and vim.b[buf].config_ts_folds
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            local opts = vim.wo[win][0]
            if not opts.diff then
                if use_expr then
                    opts.foldexpr = foldexpr
                    if opts.foldmethod ~= 'expr' then opts.foldmethod = 'expr' end
                elseif opts.foldmethod == 'expr' and (big or opts.foldexpr == foldexpr) then
                    opts.foldmethod = 'manual'
                end
            end
        end
    end

    -- 为普通文件启用高亮、缩进和折叠；缺少 parser 时不报错。
    vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufNewFile' }, {
        group = _G.MyGroup,
        callback = function(ev)
            local buf = ev.buf
            vim.b[buf].config_ts_folds = nil
            if
                not bigfile.is_big(buf)
                and vim.bo[buf].buftype == ''
                and vim.tbl_contains(filetypes, vim.bo[buf].filetype)
            then
                local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
                if vim.treesitter.get_parser(buf, lang) then
                    vim.treesitter.start(buf, lang)
                    vim.b[buf].config_ts_folds = vim.treesitter.query.get(lang, 'folds') ~= nil
                    if vim.treesitter.query.get(lang, 'indents') then vim.bo[buf].indentexpr = indentexpr end
                end
            elseif bigfile.is_big(buf) and vim.bo[buf].indentexpr == indentexpr then
                -- 重新读取变大的文件时，清理本配置上次设置的 TS 缩进。
                vim.bo[buf].indentexpr = ''
            end
            apply_folds(buf)
        end,
        desc = 'Enable Tree-sitter features for supported ordinary files',
    })
    vim.api.nvim_create_autocmd('BufWinEnter', {
        group = _G.MyGroup,
        callback = function(ev) apply_folds(ev.buf) end,
        desc = 'Apply Tree-sitter folding only to windows showing supported files',
    })

    -- 增量选择优先走公开的 Tree-sitter API，缺少 parser 时才尝试 LSP。
    vim.api.nvim_create_autocmd('FileType', {
        group = _G.MyGroup,
        pattern = filetypes,
        callback = function(ev)
            local buf = ev.buf
            if vim.bo[buf].buftype ~= '' or bigfile.is_big(buf) then return end
            local function select(target, direction)
                if bigfile.is_big(buf) then return end
                local count = vim.v.count1
                if vim.treesitter.get_parser(buf) then
                    vim.treesitter.select(target, count)
                elseif #vim.lsp.get_clients { bufnr = buf, method = 'textDocument/selectionRange' } > 0 then
                    vim.lsp.buf.selection_range(direction * count)
                end
            end
            vim.keymap.set({ 'n', 'x' }, '<CR>', function() select('parent', 1) end, {
                buffer = buf,
                desc = 'Incremental expand selection',
                silent = true,
            })
            vim.keymap.set('x', '<bs>', function() select('child', -1) end, {
                buffer = buf,
                desc = 'Shrink selection',
                silent = true,
            })
        end,
        desc = 'Map incremental selection for Tree-sitter filetypes',
    })

    -- nvim-treesitter-textobjects
    vim.g.no_plugin_maps = true

    local ts_move = require 'nvim-treesitter-textobjects.move'
    vim.keymap.set({ 'n', 'x', 'o' }, ']a', function()
        if not bigfile.is_big() then ts_move.goto_next_start('@parameter.outer', 'textobjects') end
    end, { desc = 'Goto next parameter' })
    vim.keymap.set({ 'n', 'x', 'o' }, '[a', function()
        if not bigfile.is_big() then ts_move.goto_previous_start('@parameter.outer', 'textobjects') end
    end, { desc = 'Goto previous parameter' })
end)

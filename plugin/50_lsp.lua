-- [[ LSP 服务器配置 ]]
local root = require('plugins.bigfile').lsp_root

-- Python: ruff（lint + 组织 imports）
vim.lsp.config('ruff', {
    cmd = { 'ruff', 'server' },
    filetypes = { 'python' },
    root_dir = root { 'pyproject.toml', 'ruff.toml', '.ruff.toml', '.git' },
})

-- Python: ty（类型检查）
vim.lsp.config('ty', {
    cmd = { 'ty', 'server' },
    filetypes = { 'python' },
    root_dir = root { 'pyproject.toml', '.git' },
})

-- Nushell
vim.lsp.config('nushell', {
    cmd = { 'nu', '--lsp' },
    filetypes = { 'nu' },
    root_dir = root { '.git' },
})

-- Lua: lua_ls（Lua Language Server）
vim.lsp.config('lua_ls', {
    cmd = { 'lua-language-server' },
    filetypes = { 'lua' },
    root_dir = root { '.luarc.json', '.luarc.jsonc', '.git' },
    settings = {
        Lua = {
            runtime = { version = 'LuaJIT' },
            diagnostics = { globals = { 'vim' } },
            workspace = {
                library = vim.api.nvim_get_runtime_file('', true),
                checkThirdParty = false,
            },
            telemetry = { enable = false },
        },
    },
})

-- Vue2: vls（Vetur Language Server，仅兼容 Node ≤16）
vim.lsp.config('vls', {
    cmd = { 'vls' },
    filetypes = { 'vue' },
    root_dir = root { 'package.json', 'vue.config.js' },
})

-- 启用所有服务器（按文件类型自动启动）
vim.lsp.enable { 'lua_ls', 'ruff', 'ty', 'nushell', 'vls' }

local omni = 'v:lua.MiniCompletion.completefunc_lsp'
local previous_omni = {}
local mappings = {
    { 'gk', 'textDocument/hover', vim.lsp.buf.hover, 'Show Doc' },
    { 'gd', 'textDocument/definition', vim.lsp.buf.definition, 'Goto Definition' },
}

vim.api.nvim_create_autocmd('LspAttach', {
    group = _G.MyGroup,
    callback = function(ev)
        local buf, id = ev.buf, ev.data.client_id
        local client = vim.lsp.get_client_by_id(id)
        if not client then return end
        -- 只禁用这一缓冲区的语义高亮，不修改共享客户端的能力表。
        vim.lsp.semantic_tokens.enable(false, { bufnr = buf, client_id = id })
        if client:supports_method('textDocument/completion', buf) and vim.bo[buf].omnifunc ~= omni then
            previous_omni[buf] = vim.bo[buf].omnifunc
            vim.bo[buf].omnifunc = omni
        end
        for _, map in ipairs(mappings) do
            if client:supports_method(map[2], buf) then
                vim.keymap.set('n', map[1], map[3], { buffer = buf, desc = map[4] })
            end
        end
    end,
    desc = 'Configure supported LSP features per buffer',
})

vim.api.nvim_create_autocmd('LspDetach', {
    group = _G.MyGroup,
    callback = function(ev)
        local buf, id = ev.buf, ev.data.client_id
        local function has_other(method)
            return vim.iter(vim.lsp.get_clients { bufnr = buf, method = method })
                :any(function(client) return client.id ~= id end)
        end
        if previous_omni[buf] ~= nil and not has_other 'textDocument/completion' then
            local old = previous_omni[buf]
            if vim.bo[buf].omnifunc == omni then vim.bo[buf].omnifunc = old == vim.lsp.omnifunc and '' or old end
            previous_omni[buf] = nil
        end
        for _, keymap in ipairs(vim.api.nvim_buf_get_keymap(buf, 'n')) do
            for _, map in ipairs(mappings) do
                if keymap.lhs == map[1] and keymap.callback == map[3] and not has_other(map[2]) then
                    vim.keymap.del('n', map[1], { buffer = buf })
                end
            end
        end
    end,
    desc = 'Remove LSP overrides when their last provider detaches',
})

vim.api.nvim_create_autocmd('BufWipeout', {
    group = _G.MyGroup,
    callback = function(ev) previous_omni[ev.buf] = nil end,
    desc = 'Forget previous completion functions for deleted buffers',
})

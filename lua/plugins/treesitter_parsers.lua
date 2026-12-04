local M = {}

M.managed = {
    'xml',
    'json',
    'yaml',
    'toml',
    'regex',
    'vue',
    'html',
    'css',
    'javascript',
    'typescript',
    'tsx',
    'scss',
    'http',
    'java',
    'javadoc',
    'properties',
    'python',
    'rst',
    'nu',
    'bash',
}
M.bundled = { 'c', 'diff', 'lua', 'markdown', 'markdown_inline', 'query', 'vim', 'vimdoc' }

local busy, pending

function M.setup(group)
    local script = vim.fs.joinpath(vim.fn.stdpath 'config', 'scripts/treesitter-parsers.lua')
    local function run(action)
        if busy then
            vim.notify('已有 Tree-sitter parser 检查或同步正在运行。', vim.log.levels.WARN)
            return
        end
        busy = true
        vim.notify(
            action == 'check' and '正在离线检查 Tree-sitter parsers…' or '正在同步 Tree-sitter parsers…'
        )
        vim.system(
            { vim.v.progpath, '--headless', '-u', 'NONE', '-i', 'NONE', '-l', script, action },
            { text = true },
            function(result)
                vim.schedule(function()
                    busy = false
                    local msg = vim.trim((result.stdout or '') .. '\n' .. (result.stderr or ''))
                    if result.code ~= 0 then
                        msg = msg .. '\n检查/同步未完成。请根据输出修复后重试 :TSParsersSync。'
                    end
                    vim.notify(msg, result.code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR)
                end)
            end
        )
    end

    vim.api.nvim_create_user_command('TSParsersCheck', function() run 'check' end, {
        desc = 'Check configured Tree-sitter parser and query versions offline',
    })
    vim.api.nvim_create_user_command('TSParsersSync', function(args) run(args.bang and 'force' or 'sync') end, {
        bang = true,
        desc = 'Synchronize configured Tree-sitter parsers and queries',
    })
    vim.api.nvim_create_autocmd('PackChanged', {
        group = group,
        callback = function(ev)
            local name, kind = ev.data.spec.name, ev.data.kind
            if name ~= 'nvim-treesitter' and name ~= 'nvim-treesitter-textobjects' then return end
            if kind ~= 'install' and kind ~= 'update' then return end
            if pending then return end
            pending = true
            vim.schedule(function()
                pending = false
                -- 首次装包也不在启动中拉取或编译 grammars。
                if kind == 'install' then
                    vim.notify 'Tree-sitter 插件已安装。首次安装 parsers 请运行 :TSParsersSync。'
                else
                    run 'check'
                end
            end)
        end,
        desc = 'Check Tree-sitter parser consistency after package updates',
    })
end

return M

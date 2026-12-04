-- 由配置测试启动，用实际文件、窗口、按键和一个不依赖外部工具的 LSP 客户端进行测试。
local api = vim.api
local base = vim.fn.expand '%:p:h'
local project = vim.fs.joinpath(base, 'large-project')
local threshold = 2 * 1024 * 1024
vim.fn.mkdir(project, 'p')
vim.fn.writefile({ '{}' }, vim.fs.joinpath(project, '.luarc.json'))

local function file(name, contents)
    local path = vim.fs.joinpath(project, name)
    local handle = assert(io.open(path, 'wb'))
    assert(handle:write(contents))
    assert(handle:close())
    return path
end

local function edit(path)
    vim.cmd.edit(vim.fn.fnameescape(path))
    return api.nvim_get_current_buf()
end

local function keys(input) api.nvim_feedkeys(vim.keycode(input), 'xt', false) end
local function clients(buf) return vim.lsp.get_clients { bufnr = buf, name = 'lua_ls' } end

local small_source = 'local function greet()\n    return "hello"\nend\n'
local big_source = ('--' .. ('x'):rep(1021) .. '\n'):rep(threshold / 1024)
local small = file('small.lua', small_source)
local large = file('large.lua', big_source)
assert(vim.uv.fs_stat(large).size == threshold)

vim.lsp.config('lua_ls', {
    cmd = function(dispatchers)
        local closing = false
        return {
            request = function(method, _, reply)
                if method == 'initialize' then
                    reply(
                        nil,
                        {
                            capabilities = {
                                selectionRangeProvider = true,
                                hoverProvider = true,
                                semanticTokensProvider = {
                                    legend = { tokenTypes = {}, tokenModifiers = {} },
                                    full = true,
                                },
                            },
                        }
                    )
                elseif reply then
                    reply(nil, nil)
                end
                return true, 1
            end,
            notify = function(method)
                if method == 'exit' then
                    closing = true
                    dispatchers.on_exit(0, 0)
                end
                return true
            end,
            is_closing = function() return closing end,
            terminate = function()
                closing = true
                dispatchers.on_exit(0, 0)
            end,
        }
    end,
})

local small_buf = edit(small)
assert(vim.wait(2000, function() return #clients(small_buf) == 1 end))
local client = clients(small_buf)[1]
assert(client.root_dir == project)
assert(client.server_capabilities.semanticTokensProvider)
assert(not vim.lsp.semantic_tokens.is_enabled { bufnr = small_buf, client_id = client.id })
assert(vim.fn.maparg('gk', 'n', false, true).callback == vim.lsp.buf.hover)
assert(vim.fn.maparg('gd', 'n', false, true).buffer ~= 1)
assert(vim.bo.omnifunc ~= 'v:lua.MiniCompletion.completefunc_lsp')
local normal_win = api.nvim_get_current_win()
assert(vim.wo.foldmethod == 'expr')
assert(vim.treesitter.highlighter.active[small_buf])

-- 捕获所有解析器访问，包括内置 Lua ftplugin 的启动路径。
local get_parser = vim.treesitter.get_parser
local big_parses = 0
vim.treesitter.get_parser = function(buf, ...)
    if require('plugins.bigfile').is_big(buf) then big_parses = big_parses + 1 end
    return get_parser(buf, ...)
end
vim.cmd.vsplit(vim.fn.fnameescape(large))
local large_buf, large_win = api.nvim_get_current_buf(), api.nvim_get_current_win()
assert(vim.b.bigfile and vim.bo.filetype == 'lua')
assert(vim.bo.swapfile and vim.bo.undolevels ~= -1)
assert(vim.wo[large_win].foldmethod == 'manual' and vim.wo[normal_win].foldmethod == 'expr')
assert(not vim.treesitter.highlighter.active[large_buf])
assert(vim.fn.maparg('<CR>', 'n') == '')
keys '<CR>'
keys ']a'
assert(big_parses == 0, '大文件不应在打开或执行 TS 快捷键时创建解析器')
assert(#clients(large_buf) == 0 and clients(small_buf)[1] == client)
assert(vim.bo.indentexpr ~= "v:lua.require'nvim-treesitter'.indentexpr()")

-- 正常保存和撤销仍可用。
local before = api.nvim_get_current_line()
keys '0x'
assert(api.nvim_get_current_line() ~= before)
vim.cmd.undo()
assert(api.nvim_get_current_line() == before)
keys '0x'
vim.cmd.write()
assert(vim.fn.readfile(large, '', 2)[2] == api.nvim_get_current_line())

-- 同一窗口在大小文件间切换，折叠设置不串到其他窗口。
api.nvim_win_set_buf(large_win, small_buf)
assert(vim.wo[large_win].foldmethod == 'expr')
api.nvim_win_set_buf(large_win, large_buf)
assert(vim.wo[large_win].foldmethod == 'manual' and vim.wo[normal_win].foldmethod == 'expr')

-- 内置 Markdown ftplugin 和 Markdown 渲染同样不能为大文件启动解析。
local markdown = edit(file('large.md', big_source))
assert(vim.b.bigfile and vim.bo.filetype == 'markdown' and not vim.treesitter.highlighter.active[markdown])
assert(big_parses == 0)

api.nvim_set_current_win(normal_win)
api.nvim_win_set_cursor(normal_win, { 2, 13 })
local select = vim.treesitter.select
local last
vim.treesitter.select = function(target, count)
    last = { target, count }
    return select(target, count)
end
keys '2<CR>'
assert(vim.deep_equal(last, { 'parent', 2 }) and api.nvim_get_mode().mode == 'v')
keys '<BS>'
assert(vim.deep_equal(last, { 'child', 1 }))
keys '<Esc>'
vim.treesitter.select = select

-- 缺 parser 时保留计数，只向声明支持的客户端回退。
local selection_range = vim.lsp.buf.selection_range
local counts = {}
vim.treesitter.get_parser = function() return nil end
vim.lsp.buf.selection_range = function(count) counts[#counts + 1] = count end
keys '2<CR>'
vim.cmd 'normal! v'
keys '3<BS>'
keys '<Esc>'
client.server_capabilities.selectionRangeProvider = nil
keys '<CR>'
assert(vim.deep_equal(counts, { 2, -3 }))
vim.lsp.buf.selection_range = selection_range
vim.treesitter.get_parser = get_parser

-- 重读变大的文件时仅分离这个缓冲区；其他同项目客户端连接不受影响。
local growing = file('growing.lua', small_source)
local growing_buf = edit(growing)
assert(vim.wait(2000, function() return clients(growing_buf)[1] == client end))
file('growing.lua', big_source)
vim.cmd 'edit!'
assert(vim.b.bigfile and vim.bo.filetype == 'lua')
assert(vim.wo.foldmethod == 'manual' and not vim.treesitter.highlighter.active[growing_buf])
assert(#clients(growing_buf) == 0 and clients(small_buf)[1] == client)
file('growing.lua', small_source)
vim.cmd 'edit!'
assert(not vim.b.bigfile and vim.treesitter.highlighter.active[growing_buf])
assert(vim.wo.foldmethod == 'expr')
assert(vim.wait(2000, function() return clients(growing_buf)[1] == client end))
assert(vim.fn.maparg('<CR>', 'n', false, true).desc == 'Incremental expand selection')
local default_omni = vim.bo.omnifunc
client.server_capabilities.completionProvider = {}
client.server_capabilities.definitionProvider = true
vim.api.nvim_exec_autocmds('LspAttach', { buffer = growing_buf, data = { client_id = client.id } })
assert(vim.bo.omnifunc == 'v:lua.MiniCompletion.completefunc_lsp')
assert(vim.fn.maparg('gd', 'n', false, true).callback == vim.lsp.buf.definition)
vim.lsp.buf_detach_client(growing_buf, client.id)
assert(vim.bo.omnifunc == default_omni)
assert(vim.fn.maparg('gk', 'n', false, true).buffer ~= 1 and vim.fn.maparg('gd', 'n', false, true).buffer ~= 1)
assert(clients(small_buf)[1] == client)
assert(vim.api.nvim_buf_call(small_buf, function() return vim.fn.maparg('gk', 'n', false, true).buffer end) == 1)

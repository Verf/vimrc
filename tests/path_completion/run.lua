-- 纯上下文用例，以及使用完整配置的真实插入模式用例。
vim.opt.rtp:prepend(vim.fn.getcwd())
local context = require('plugins.path_completion').context
local api = vim.api
local function eq(actual, expected)
    assert(
        vim.deep_equal(actual, expected),
        ('预期 %s，得到 %s'):format(vim.inspect(expected), vim.inspect(actual))
    )
end

local function test(name, fn)
    fn()
    print('PASS ' .. name)
end

test('Python path contexts use byte offsets and ignore ordinary expressions', function()
    local before = [[中文 = open("./资料/报]]
    local ctx = assert(context(before, false))
    eq(ctx.dir, './资料/')
    eq(ctx.partial, '报')
    eq(ctx.startcol, #before - #'报' + 1)
    assert(context([[with io.open('da]], false))
    assert(context([[open(file="da]], false))
    assert(context([[pathlib.Path(r"da]], false))
    assert(context([[value = "assets/icon]], false))
    assert(not context([[obj.attr]], false))
    assert(not context([[a / b]], false))
    assert(not context([[value = "a / b]], false))
    assert(not context([[open("data.csv", "r]], false))
    assert(not context([[open(f"{root}/data]], false))
    assert(not context([[open("https://example.com/da]], false))
    assert(not context([[# open("data]], false))
end)

test('Windows drive paths handle slash and Python escaping', function()
    local forward = assert(context([[open("C:/Data/re]], true))
    local single = assert(context([[open("C:\Data\re]], true))
    local escaped = assert(context([[open("C:\\Data\\re]], true))
    local raw = assert(context([[open(r"C:\Data\re]], true))
    for _, ctx in ipairs { forward, single, escaped, raw } do
        eq(ctx.dir, 'C:/Data/')
        eq(ctx.partial, 're')
    end
    eq(single.startcol, 7)
    eq(single.insert_prefix, 'C:/Data/')
    eq(escaped.insert_prefix, '')
    eq(raw.insert_prefix, '')
    assert(not context([[open("C:data]], true))
end)

local root = vim.fn.tempname()
local scripts = vim.fs.joinpath(root, 'scripts')
local script = vim.fs.joinpath(scripts, 'input.py')
local dir = 'data files'
local file = '报告 1.csv'
vim.fn.mkdir(scripts, 'p')
vim.fn.mkdir(vim.fs.joinpath(root, dir), 'p')
vim.fn.writefile({}, script)
vim.fn.writefile({}, vim.fs.joinpath(root, dir, file))
vim.fn.writefile({}, vim.fs.joinpath(root, 'data.csv'))
vim.fn.writefile({}, vim.fs.joinpath(root, '.hidden.csv'))
vim.fn.writefile({}, vim.fs.joinpath(scripts, 'data-wrong.csv'))

local stderr = {}
local child = vim.fn.jobstart({
    vim.v.progpath,
    '--embed',
    '--headless',
    '-i',
    'NONE',
    '-n',
    '--cmd',
    'lua vim.env.NVIM = nil', -- 禁止 flatten 转发测试缓冲区。
    script,
}, {
    rpc = true,
    on_stderr = function(_, data) vim.list_extend(stderr, data) end,
})

local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function eval(expr) return rpc('nvim_eval', expr) end
local function input(keys) rpc('nvim_input', keys) end
local function wait_for(pred) assert(vim.wait(2500, pred, 20), '等待子进程完成补全超时') end
local function words()
    local info = eval "complete_info(['mode', 'items'])"
    if info.mode ~= 'eval' then return {} end
    return vim.tbl_map(function(item) return item.word end, info.items)
end
local function start_line(line)
    input '<Esc>'
    wait_for(function() return eval 'mode()' == 'n' end)
    rpc('nvim_buf_set_lines', 0, 0, -1, false, { line })
    rpc('nvim_win_set_cursor', 0, { 1, #line - 1 })
    input 'i'
    wait_for(function() return eval 'mode()' == 'i' end)
end

local ok, err = xpcall(function()
    assert(child > 0, '无法启动嵌入式 Neovim')
    rpc('nvim_set_current_dir', root)
    eq(eval('getcwd()'):gsub('\\', '/'), root:gsub('\\', '/'))

    test('open() completes from cwd and continues inside the selected directory', function()
        start_line [[中文 = open("")]]
        -- 插入点必须位于成对的引号之间。
        rpc('nvim_win_set_cursor', 0, { 1, #[[中文 = open("]] })
        input 'da'
        wait_for(function() return #words() > 0 end)
        eq(words(), { dir .. '/', 'data.csv' })
        input '<C-n><CR>'
        wait_for(function() return vim.deep_equal(words(), { file }) end)
        input '<C-n><C-y>'
        wait_for(function() return eval 'getline(".")' == ('中文 = open("%s/%s")'):format(dir, file) end)
    end)

    test('Path() accepts a typed space and a non-ASCII filename prefix', function()
        start_line [[Path(""]]
        input 'data files/报'
        wait_for(function() return #words() == 1 end)
        eq(words(), { file })
        input '<C-n><C-y>'
        wait_for(function() return eval 'getline(".")' == ('Path("%s/%s"'):format(dir, file) end)
    end)

    test('backspacing a path prefix restores broader matches', function()
        start_line [[open(""]]
        input 'data.'
        wait_for(function() return vim.deep_equal(words(), { 'data.csv' }) end)
        input '<BS>'
        wait_for(function() return vim.deep_equal(words(), { dir .. '/', 'data.csv' }) end)
    end)

    if vim.fn.has 'win32' == 1 then
        test('accepting a Windows path repairs unsafe single backslashes', function()
            start_line [[open(""]]
            local absolute = root:gsub('[/\\]', '\\') .. '\\da'
            input(absolute)
            wait_for(function() return #words() > 0 end)
            eq(words()[1], root:gsub('\\', '/') .. '/' .. dir .. '/')
            input '<C-n><C-y>'
            wait_for(function() return eval 'getline(".")' == ('open("%s/%s/"'):format(root:gsub('\\', '/'), dir) end)
        end)
    end

    test('dotfiles only appear for an explicit dot prefix', function()
        start_line [[open(""]]
        input '.'
        wait_for(function() return #words() > 0 end)
        eq(words(), { '.hidden.csv' })
    end)

    test('fast edits into an ordinary Python argument never show a stale path menu', function()
        start_line [[open(""]]
        input 'da", "r'
        wait_for(function() return eval('getline(".")'):find('da", "r', 1, true) ~= nil end)
        vim.wait(200, function() return false end)
        eq(words(), {})
    end)

    test('ordinary Python text still uses mini.completion', function()
        input '<Esc>'
        wait_for(function() return eval 'mode()' == 'n' end)
        rpc('nvim_exec_lua', "vim.lsp.enable({ 'ruff', 'ty' }, false)", {})
        rpc('nvim_buf_set_lines', 0, 0, -1, false, { 'sentinel_word = 1', '' })
        rpc('nvim_win_set_cursor', 0, { 2, 0 })
        input 'isent'
        wait_for(function()
            local info = eval "complete_info(['mode', 'items'])"
            return info.mode == 'keyword'
                and vim.iter(info.items):any(function(item) return item.word == 'sentinel_word' end)
        end)
    end)
end, debug.traceback)
if child > 0 then vim.fn.jobstop(child) end
vim.fn.delete(root, 'rf')
if not ok then error(err .. '\n' .. table.concat(stderr, '\n'), 0) end

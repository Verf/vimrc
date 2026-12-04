-- 通过真实 Quickfix 列表、窗口和映射测试上下文，无需第三方插件。
vim.opt.rtp:prepend(vim.fn.getcwd())
local api, fn = vim.api, vim.fn
local quickfix = require 'plugins.quickfix'
quickfix.setup()
local ns = api.nvim_get_namespaces().QuickfixContext
local root = fn.tempname()
fn.mkdir(root, 'p')

local function file(name)
    local path = vim.fs.joinpath(root, name)
    fn.writefile(vim.tbl_map(function(n) return 'source ' .. n end, fn.range(1, 12)), path)
    return path
end

local function eq(actual, expected)
    assert(
        vim.deep_equal(actual, expected),
        ('预期 %s，得到 %s'):format(vim.inspect(expected), vim.inspect(actual))
    )
end

local function test(name, body)
    body()
    print('PASS ' .. name)
end

local function snapshot()
    return fn.getqflist { items = 0, idx = 0, id = 0, nr = 0, title = 0, changedtick = 0, context = 0 }
end
local function context_lines()
    local buf = fn.getqflist({ qfbufnr = 0 }).qfbufnr
    local lines = {}
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
        for _, row in ipairs(mark[4].virt_lines) do
            lines[#lines + 1] = { mark[2] + 1, mark[4].virt_lines_above, row[1][1]:match '│ (.*)$' }
        end
    end
    return lines
end
local function key(key) api.nvim_feedkeys(vim.keycode(key), 'xt', false) end
local function wait_for(pred) assert(vim.wait(2000, pred, 10), '没有重绘 Quickfix 上下文') end

local a = file '中文路径.lua'
local b = file 'unopened.lua'
local main_items = {
    { filename = a, lnum = 4, col = 1, text = 'first hit', user_data = 'opaque string' },
    { filename = a, lnum = 4, col = 5, text = 'second hit', user_data = { lnum = 99 } },
    { filename = a, lnum = 7, col = 3, text = 'third hit' },
    { text = 'compiler trailer', valid = 0 },
    { filename = b, lnum = 12, col = 1, text = 'unopened hit' },
}

local ok, err = xpcall(function()
    fn.setqflist({}, ' ', { items = main_items, title = 'original', context = { owner = 'test' }, idx = 2 })
    vim.cmd.copen()
    local qfwin = api.nvim_get_current_win()
    local qfbuf = api.nvim_get_current_buf()
    local original = snapshot()
    local original_lines = api.nvim_buf_get_lines(qfbuf, 0, -1, false)
    assert(original_lines[1]:find('first hit', 1, true) and original_lines[2]:find('second hit', 1, true))
    assert(original_lines[1]:match '4%s+1%s+│' and original_lines[2]:match '4%s+5%s+│')
    assert(not original_lines[2]:find('99', 1, true))
    assert(vim.bo.buftype == 'quickfix')
    local source_buf = original.items[1].bufnr
    local other_buf = original.items[5].bufnr

    test('expanding context does not modify entries, metadata, display text, or cursor', function()
        api.nvim_win_set_cursor(qfwin, { 2, 0 })
        key '>'
        local ctx = context_lines()
        table.sort(
            ctx,
            function(left, right) return tonumber(left[3]:match '%d+$') < tonumber(right[3]:match '%d+$') end
        )
        eq(ctx, {
            { 1, true, 'source 2' },
            { 1, true, 'source 3' },
            { 2, false, 'source 5' },
            { 2, false, 'source 6' },
            { 3, false, 'source 8' },
            { 3, false, 'source 9' },
            { 5, true, 'source 10' },
            { 5, true, 'source 11' },
        })
        eq(api.nvim_win_get_cursor(qfwin), { 2, 0 })
        eq(snapshot(), original)
        eq(api.nvim_buf_get_lines(qfbuf, 0, -1, false), original_lines)
        assert(not api.nvim_buf_is_loaded(source_buf) and not api.nvim_buf_is_loaded(other_buf))
        key '>'
        assert(#context_lines() > #ctx)
        key '<lt>'
        eq(context_lines(), {})
        eq(snapshot(), original)
        eq(api.nvim_buf_get_lines(qfbuf, 0, -1, false), original_lines)
        eq(api.nvim_win_get_cursor(qfwin), { 2, 0 })
    end)

    test('native jumps preserve multiple columns on the same line and use loaded edits for preview', function()
        key '>'
        vim.cmd.cc { count = 2 }
        eq(api.nvim_win_get_cursor(0), { 4, 4 })
        vim.cmd.cprev()
        eq(api.nvim_win_get_cursor(0), { 4, 0 })
        vim.cmd.cnext()
        eq(api.nvim_win_get_cursor(0), { 4, 4 })
        vim.cmd.cnext()
        eq(api.nvim_win_get_cursor(0), { 7, 2 })
        api.nvim_buf_set_lines(source_buf, 1, 2, false, { 'unsaved context' })
        api.nvim_set_current_win(qfwin)
        key '>'
        assert(vim.iter(context_lines()):any(function(row) return row[3] == 'unsaved context' end))
        assert(not api.nvim_buf_is_loaded(other_buf))
    end)

    test('context follows the history ID while replacement also redraws it', function()
        local first_id = fn.getqflist({ id = 0 }).id
        fn.setqflist({}, ' ', { items = { { filename = b, lnum = 2, text = 'other list' } }, title = 'second' })
        local second_id = fn.getqflist({ id = 0 }).id
        wait_for(function() return #context_lines() == 0 end)
        key '>'
        assert(vim.iter(context_lines()):any(function(row) return row[3] == 'source 1' end))
        vim.cmd.colder()
        eq(fn.getqflist({ id = 0 }).id, first_id)
        wait_for(function()
            return vim.iter(context_lines()):any(function(row) return row[3] == 'unsaved context' end)
        end)
        vim.cmd.cnewer()
        eq(fn.getqflist({ id = 0 }).id, second_id)
        wait_for(function() return #context_lines() == 3 end)
        fn.setqflist({}, 'r', { items = { { filename = b, lnum = 10, text = 'replacement' } } })
        eq(fn.getqflist({ id = 0 }).id, second_id)
        wait_for(function() return #context_lines() == 4 end)
        assert(vim.iter(context_lines()):any(function(row) return row[3] == 'source 12' end))
        assert(not api.nvim_buf_is_loaded(other_buf))
    end)

    test('appending and reopening retain context without reading missing buffers', function()
        fn.setqflist({}, 'a', {
            items = { { filename = vim.fs.joinpath(root, 'missing.lua'), lnum = 1, text = 'missing' } },
        })
        local before = snapshot()
        eq(#before.items, 2)
        assert(not api.nvim_buf_is_loaded(before.items[2].bufnr))
        vim.cmd.cclose()
        vim.cmd.copen()
        wait_for(function() return #context_lines() == 4 end)
        eq(snapshot(), before)
        assert(not api.nvim_buf_is_loaded(before.items[2].bufnr))
    end)

    test('location lists remain native and do not get Quickfix context mappings', function()
        vim.cmd.cclose()
        fn.setloclist(0, {}, ' ', { items = { { filename = b, lnum = 5, col = 2, text = 'location item' } } })
        vim.cmd.lopen()
        assert(fn.getwininfo(api.nvim_get_current_win())[1].loclist == 1)
        assert(fn.maparg('>', 'n') == '' and fn.maparg('<', 'n') == '')
        assert(api.nvim_get_current_line():find('location item', 1, true))
        assert(not quickfix.toggle() and fn.getqflist({ winid = 0 }).winid ~= 0)
    end)
end, debug.traceback)
fn.delete(root, 'rf')
if not ok then error(err, 0) end

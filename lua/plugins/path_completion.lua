-- Python 字符串里的文件路径补全，不经过 LSP。
local M = {}
local uv = vim.uv
local windows = vim.fn.has 'win32' == 1
local path_calls = { open = true, ['io.open'] = true, Path = true, ['pathlib.Path'] = true }
local request, last_input = 0, nil

local function string_at_cursor(before)
    local i = 1
    while i <= #before do
        local quote = before:sub(i, i)
        if quote == '#' then return end
        if quote ~= '"' and quote ~= "'" then
            i = i + 1
        else
            local start = i
            local delimiter = before:sub(i, i + 2) == quote:rep(3) and quote:rep(3) or quote
            i = i + #delimiter
            while i <= #before and before:sub(i, i + #delimiter - 1) ~= delimiter do
                i = i + (before:sub(i, i) == '\\' and 2 or 1)
            end
            if i > #before then
                if #delimiter > 1 then return end
                local head = before:sub(1, start - 1)
                local prefix = (head:match '[%w_]+$' or ''):lower()
                if
                    prefix ~= ''
                    and prefix ~= 'r'
                    and prefix ~= 'b'
                    and prefix ~= 'rb'
                    and prefix ~= 'br'
                    and prefix ~= 'u'
                then
                    return
                end
                head = head:sub(1, #head - #prefix)
                local call = head:match '([%w_.]+)%s*%(%s*$' or head:match '([%w_.]+)%s*%(%s*file%s*=%s*$'
                return start + 1, quote, prefix:find('r', 1, true) ~= nil, path_calls[call] == true
            end
            i = i + #delimiter
        end
    end
end

local function encode(text, ctx)
    if ctx.raw then return not text:find(ctx.quote, 1, true) and text or nil end
    return (text:gsub('\\', '\\\\'):gsub(ctx.quote, '\\' .. ctx.quote))
end

-- 起点是 complete() 所需的 1 基字节列；查找使用解码后的路径。
function M.context(before, win)
    local start, quote, raw, path_arg = string_at_cursor(before)
    if not start or start > #before then return end
    local token = before:sub(start)
    if token:find '[%z\1-\31\127]' or token:match '^%a[%w+.-]*://' then return end
    local chars, last_input, last_decoded, fix_windows_prefix = {}, 0, 0, false
    local i = 1
    while i <= #token do
        local char = token:sub(i, i)
        if char == '\\' and not raw then
            local following = token:sub(i + 1, i + 1)
            if following == '\\' or following == quote then
                char, i = following, i + 1
            elseif win then
                -- 普通 Python 字符串中的单反斜杠可能变成转义，接受时改用 /。
                fix_windows_prefix = true
            else
                return
            end
        end
        if win and char == '\\' then char = '/' end
        chars[#chars + 1] = char
        if char == '/' then
            last_input, last_decoded = i, #chars
        end
        i = i + 1
    end
    local path = table.concat(chars)
    if not path_arg and (last_decoded == 0 or path:find '%s/%s') then return end
    -- C:foo 是盘符相对路径，不等于 C:/foo。
    if win and path:match '^%a:[^/]' then return end
    local dir = path:sub(1, last_decoded)
    local ctx = { dir = dir, partial = path:sub(last_decoded + 1), quote = quote, raw = raw }
    ctx.startcol = fix_windows_prefix and start or start + last_input
    ctx.insert_prefix = fix_windows_prefix and encode(dir, ctx) or ''
    return ctx
end

local function resolve_dir(dir, cwd)
    if vim.startswith(dir, '~/') then return vim.fs.joinpath(vim.fn.expand '~', dir:sub(3)) end
    if dir:match '^/' or (windows and dir:match '^%a:/') then return dir end
    return vim.fs.joinpath(cwd, dir)
end

local function candidates(scan, ctx)
    local lower = windows and vim.fn.tolower or function(s) return s end
    local prefix = lower(ctx.partial)
    local hidden = vim.startswith(prefix, '.')
    local dirs, files = {}, {}
    for _ = 1, 10000 do
        local name, kind = uv.fs_scandir_next(scan)
        if not name then break end
        if not name:find '[%z\1-\31\127]' and (hidden or not vim.startswith(name, '.')) then
            local key = lower(name)
            local text = vim.startswith(key, prefix) and encode(name, ctx)
            if text then
                local items = kind == 'directory' and dirs or files
                items[#items + 1] = { name = name, key = key, text = text }
            end
        end
    end
    local function compare(a, b) return a.key < b.key or (a.key == b.key and a.name < b.name) end
    table.sort(dirs, compare)
    table.sort(files, compare)
    local items = {}
    for index, entries in ipairs { dirs, files } do
        local directory = index == 1
        local suffix = directory and '/' or ''
        for _, entry in ipairs(entries) do
            items[#items + 1] = {
                word = ctx.insert_prefix .. entry.text .. suffix,
                abbr = entry.name .. suffix,
                kind = directory and 'Folder' or 'File',
                icase = windows and 1 or 0,
                user_data = { path_completion = true, directory = directory },
            }
            if #items >= 100 then return items end
        end
    end
    return items
end

local function buffer_enabled(buf)
    return vim.bo[buf].buftype == '' and vim.bo[buf].filetype == 'python' and not vim.b[buf].path_completion_disable
end

local function stop_lsp_completion()
    if _G.MiniCompletion then MiniCompletion.stop { 'completion' } end
end

local function invalidate()
    request = request + 1
    last_input = nil
end

local function enqueue(before, row, ctx, delay)
    request = request + 1
    local id, buf, win = request, vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
    last_input = { before = before, row = row, buf = buf, win = win }
    local function current()
        if id ~= request or vim.fn.mode() ~= 'i' or vim.api.nvim_get_current_win() ~= win then return false end
        if vim.api.nvim_get_current_buf() ~= buf or not buffer_enabled(buf) then return false end
        local pos = vim.api.nvim_win_get_cursor(win)
        if pos[1] ~= row or pos[2] ~= #before then return false end
        local line = vim.api.nvim_get_current_line()
        local next_char = line:sub(pos[2] + 1, pos[2] + 1)
        return line:sub(1, pos[2]) == before and (next_char == '' or next_char == ctx.quote)
    end
    vim.defer_fn(function()
        if not current() then return end
        local tick, cwd = vim.api.nvim_buf_get_changedtick(buf), vim.fn.getcwd()
        uv.fs_scandir(
            resolve_dir(ctx.dir, cwd),
            vim.schedule_wrap(function(err, scan)
                if err or not scan or not current() then return end
                if tick ~= vim.api.nvim_buf_get_changedtick(buf) or cwd ~= vim.fn.getcwd() then return end
                local items = candidates(scan, ctx)
                if #items == 0 then return end
                -- 无视已就绪的旧 LSP 请求，但不覆盖用户正在选择的候选。
                if vim.fn.complete_info({ 'selected' }).selected >= 0 then return end
                stop_lsp_completion()
                vim.fn.complete(ctx.startcol, items)
            end)
        )
    end, delay)
end

function M.setup()
    local group = vim.api.nvim_create_augroup('PathCompletion', { clear = true })
    -- 在 mini.completion 的 InsertCharPre 之后注册，只在路径位置取消其请求。
    vim.api.nvim_create_autocmd('InsertCharPre', {
        group = group,
        callback = function(ev)
            if not buffer_enabled(ev.buf) then return end
            local row, col = unpack(vim.api.nvim_win_get_cursor(0))
            local line = vim.api.nvim_get_current_line()
            local before = line:sub(1, col) .. vim.v.char
            local ctx = M.context(before, windows)
            local next_char = line:sub(col + 1, col + 1)
            if not ctx or (next_char ~= '' and next_char ~= ctx.quote) then
                invalidate()
                return
            end
            stop_lsp_completion()
            enqueue(before, row, ctx, 65)
        end,
        desc = 'Complete paths typed in Python strings',
    })
    vim.api.nvim_create_autocmd({ 'TextChangedI', 'TextChangedP' }, {
        group = group,
        callback = function(ev)
            -- 退格应重新查询，不能只在先前较窄的候选列表里筛选。
            local prev = last_input
            if not prev or prev.buf ~= ev.buf or prev.win ~= vim.api.nvim_get_current_win() then return end
            local row, col = unpack(vim.api.nvim_win_get_cursor(0))
            if row ~= prev.row or col >= #prev.before or vim.fn.complete_info({ 'selected' }).selected >= 0 then
                return
            end
            local before = vim.api.nvim_get_current_line():sub(1, col)
            if not vim.startswith(prev.before, before) then return end
            local ctx = M.context(before, windows)
            if ctx then
                enqueue(before, row, ctx, 65)
            else
                invalidate()
            end
        end,
        desc = 'Refresh Python path candidates after shortening the prefix',
    })
    vim.api.nvim_create_autocmd('CompleteDone', {
        group = group,
        callback = function(ev)
            if not buffer_enabled(ev.buf) or vim.v.event.complete_type ~= 'eval' then return end
            local reason, data = vim.v.event.reason, vim.v.completed_item.user_data
            if reason ~= 'discard' then invalidate() end
            if reason ~= 'accept' or type(data) ~= 'table' or not data.path_completion or not data.directory then
                return
            end
            local id = request
            vim.schedule(function()
                if id ~= request or vim.fn.mode() ~= 'i' or vim.api.nvim_get_current_buf() ~= ev.buf then return end
                local row, col = unpack(vim.api.nvim_win_get_cursor(0))
                local before = vim.api.nvim_get_current_line():sub(1, col)
                local ctx = M.context(before, windows)
                if ctx and ctx.partial == '' then enqueue(before, row, ctx, 0) end
            end)
        end,
        desc = 'Continue Python path completion after accepting a directory',
    })
    vim.api.nvim_create_autocmd({ 'InsertLeave', 'BufLeave', 'WinLeave' }, {
        group = group,
        callback = invalidate,
        desc = 'Ignore stale Python path completion requests',
    })
end

return M

-- Quickfix 上下文只用虚拟行展示，不改写列表或其缓冲区文本。
local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace 'QuickfixContext'
local expanded, attached = {}, {}
local pending = false
local max_radius, max_lines = 20, 2000
local max_disk_files, max_disk_bytes, max_file_bytes = 64, 8 * 1024 * 1024, 2 * 1024 * 1024

local function get_window() return fn.getqflist({ winid = 0 }).winid end

local function filenames(items)
    local names, width = {}, 1
    local limit = math.max(1, math.floor(vim.o.columns / 2))
    for _, item in ipairs(items) do
        local buf = item.bufnr
        if names[buf] == nil then
            local name = buf > 0 and api.nvim_buf_is_valid(buf) and api.nvim_buf_get_name(buf) or ''
            if name ~= '' then name = fn.strtrans(fn.fnamemodify(name, ':~:.')) end
            local cells = fn.strdisplaywidth(name)
            if cells > limit then
                local chars = fn.strchars(name)
                local original = name
                name, cells = '', 0
                for size = math.min(chars, limit - 1), 0, -1 do
                    local tail = '…' .. fn.strcharpart(original, chars - size)
                    local tail_width = fn.strdisplaywidth(tail)
                    if tail_width <= limit then
                        name, cells = tail, tail_width
                        break
                    end
                end
            end
            names[buf] = { name = name, width = cells }
            width = math.max(width, cells)
        end
    end
    return names, width
end

function M.quickfixtextfunc(info)
    if info.quickfix == 0 then return {} end -- 位置列表保留原生显示。
    local items = fn.getqflist({ id = info.id, items = 0 }).items
    local names, width = filenames(items)
    local lines = {}
    for i = info.start_idx, info.end_idx do
        local item = items[i]
        if item and item.valid == 1 then
            local name = names[item.bufnr]
            local lnum = item.lnum > 0 and tostring(item.lnum) or ''
            local col = item.col > 0 and tostring(item.col) or ''
            lines[#lines + 1] = ('%s%s %5s %4s │ %s'):format(
                name.name,
                (' '):rep(width - name.width),
                lnum,
                col,
                item.text
            )
        else
            lines[#lines + 1] = '' -- 原生格式保留无效条目的标题或原始输出。
        end
    end
    return lines
end

-- 按文件分组，重复命中只共享上下文；真实条目仍使用原来的行号和顺序。
local function groups_for(items)
    local by_buf, groups = {}, {}
    for i, item in ipairs(items) do
        local buf, lnum = item.bufnr, item.lnum
        if item.valid == 1 and buf > 0 and lnum > 0 and api.nvim_buf_is_valid(buf) then
            local group = by_buf[buf]
            if not group then
                group = { buf = buf, by_line = {}, anchors = {} }
                by_buf[buf] = group
                groups[#groups + 1] = group
            end
            local anchor = group.by_line[lnum]
            if not anchor then
                anchor = { lnum = lnum, first = i, last = i }
                group.by_line[lnum] = anchor
                group.anchors[#group.anchors + 1] = anchor
            elseif anchor.last == i - 1 then
                anchor.last = i
            end
        end
    end
    return groups
end

local function reader(group, after, disk)
    local buf = group.buf
    if api.nvim_buf_is_loaded(buf) then
        return function(first, last) return api.nvim_buf_get_lines(buf, first - 1, last, false) end
    end
    local path = api.nvim_buf_get_name(buf)
    if path == '' or path:match '^%a[%w+.-]*://' or disk.files >= max_disk_files then return end
    disk.files = disk.files + 1
    local stat = vim.uv.fs_stat(path)
    if not stat or stat.type ~= 'file' or stat.size > max_file_bytes or disk.bytes + stat.size > max_disk_bytes then
        return
    end
    disk.bytes = disk.bytes + stat.size
    local ok, lines = pcall(fn.readfile, path, '', group.anchors[#group.anchors].lnum + after)
    if not ok then return end
    return function(first, last) return vim.list_slice(lines, first, last) end
end

local function render(buf, items, context)
    local _, width = filenames(items)
    local margin = (' '):rep(width)
    local remaining = max_lines
    local function draw(read, first, last, row, above)
        if first > last or remaining == 0 then return end
        local lines = {}
        for i, text in ipairs(read(first, math.min(last, first + remaining - 1))) do
            -- 别把极长行完整复制进虚拟文本；不截断 UTF-8 字符。
            if #text > 400 then text = fn.strcharpart(text, 0, 400) .. '…' end
            lines[i] = { { ('%s %5d      │ %s'):format(margin, first + i - 1, text), 'Comment' } }
        end
        if #lines == 0 then return end
        remaining = remaining - #lines
        api.nvim_buf_set_extmark(buf, ns, row - 1, 0, { virt_lines = lines, virt_lines_above = above })
    end

    local disk = { files = 0, bytes = 0 }
    for _, group in ipairs(groups_for(items)) do
        table.sort(group.anchors, function(a, b) return a.lnum < b.lnum end)
        local read = reader(group, context.after, disk)
        if read then
            local prev_end = 0
            for i, anchor in ipairs(group.anchors) do
                local lnum = anchor.lnum
                local next_anchor = group.anchors[i + 1]
                local last = math.min(lnum + context.after, next_anchor and next_anchor.lnum - 1 or math.huge)
                draw(read, math.max(prev_end + 1, lnum - context.before), lnum - 1, anchor.first, true)
                draw(read, lnum + 1, last, anchor.last, false)
                prev_end = last
                if remaining == 0 then return end
            end
        end
    end
end

local function refresh()
    local qf = fn.getqflist { id = 0, qfbufnr = 0 }
    local buf = qf.qfbufnr
    if buf == 0 or not api.nvim_buf_is_loaded(buf) then return end
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    local context = expanded[qf.id]
    if context and #fn.win_findbuf(buf) > 0 then render(buf, fn.getqflist({ id = qf.id, items = 0 }).items, context) end
end

local function queue_refresh()
    if pending then return end
    pending = true
    vim.schedule(function()
        pending = false
        refresh()
    end)
end

function M.expand()
    if get_window() == 0 then return end
    local id = fn.getqflist({ id = 0 }).id
    if id == 0 then return end
    for old_id in pairs(expanded) do
        if fn.getqflist({ id = old_id }).id == 0 then expanded[old_id] = nil end
    end
    local context = expanded[id] or { before = 0, after = 0 }
    context.before = math.min(max_radius, context.before + 2)
    context.after = math.min(max_radius, context.after + 2)
    expanded[id] = context
    refresh()
end

function M.collapse()
    if get_window() == 0 then return end
    local id = fn.getqflist({ id = 0 }).id
    expanded[id] = nil
    refresh()
end

function M.toggle()
    if get_window() ~= 0 then
        vim.cmd.cclose()
        return
    end
    local size = fn.getqflist({ size = 0 }).size
    if size == 0 then
        vim.notify('quickfix 列表为空', vim.log.levels.WARN)
        return
    end
    vim.cmd.copen { count = math.min(size + 2, 16) }
end

function M.setup()
    vim.o.quickfixtextfunc = M.quickfixtextfunc
    local group = api.nvim_create_augroup('Quicker', { clear = true })
    api.nvim_create_autocmd('BufWinEnter', {
        group = group,
        callback = function(ev)
            local buf = ev.buf
            if vim.bo[buf].buftype ~= 'quickfix' or buf ~= fn.getqflist({ qfbufnr = 0 }).qfbufnr then return end
            for _, win in ipairs(fn.win_findbuf(buf)) do
                local opts = vim.wo[win][0]
                opts.number, opts.relativenumber, opts.wrap, opts.signcolumn = false, false, false, 'auto'
            end
            if not attached[buf] then
                vim.keymap.set('n', '>', M.expand, { buffer = buf, desc = 'Expand quickfix context' })
                vim.keymap.set('n', '<', M.collapse, { buffer = buf, desc = 'Collapse quickfix context' })
                attached[buf] = api.nvim_buf_attach(buf, false, {
                    -- 列表切换、追加和重填都会更新同一缓冲区；在更新完成后重绘。
                    on_lines = queue_refresh,
                    on_detach = function() attached[buf] = nil end,
                })
            end
            queue_refresh()
        end,
        desc = 'Install and refresh Quickfix context overlays',
    })
end

return M

-- fold.lua — Treesitter-based code folding with styled foldtext and foldcolumn icons

local M = {}
local is_big = require('plugins.bigfile').is_big

-- foldtext 缓存，按 buffer 分组，key 为折叠起始行号
local foldtext_cache = {}

-- 一次获取整行的捕获范围，只在边界切分，保留 UTF-8 字符。
local function get_ts_hl_segments(buf, row, line)
    if line == '' or is_big(buf) then return end
    local ok, captures = pcall(vim.treesitter.get_captures, buf, row)
    if not ok or #captures == 0 then return end
    local ranges, edges = {}, { [0] = true, [#line] = true }
    for _, capture in ipairs(captures) do
        local first = capture.row < row and 0 or capture.col
        local last = capture.end_row > row and #line or math.min(#line, capture.end_col)
        if first < last and capture.capture:sub(1, 1) ~= '_' then
            ranges[#ranges + 1] = {
                first = first,
                last = last,
                hl = '@' .. capture.capture .. '.' .. capture.lang,
                priority = tonumber(capture.metadata.priority) or vim.hl.priorities.treesitter,
            }
            edges[first], edges[last] = true, true
        end
    end
    local bounds = vim.tbl_keys(edges)
    table.sort(bounds)
    local segments = {}
    for i = 1, #bounds - 1 do
        local col = bounds[i]
        local best
        for _, range in ipairs(ranges) do
            if range.first <= col and col < range.last and (not best or range.priority >= best.priority) then
                best = range
            end
        end
        local hl = best and best.hl
        local text = line:sub(col + 1, bounds[i + 1])
        local prev = segments[#segments]
        if prev and prev[2] == hl then
            prev[1] = prev[1] .. text
        else
            segments[#segments + 1] = { text, hl }
        end
    end
    return segments
end

-- 自定义 foldtext：返回 {{text, hl?}, ...} 元组列表
function M.fold_text()
    local fold_start = vim.v.foldstart
    local fold_end = vim.v.foldend
    if fold_start == 0 then return { { '' } } end
    local fold_lines = fold_end - fold_start + 1
    local bufnr = vim.api.nvim_get_current_buf()
    local tick = vim.api.nvim_buf_get_changedtick(bufnr)

    -- 缓存命中
    local cache = foldtext_cache[bufnr]
    if not cache or cache.tick ~= tick then
        cache = { tick = tick }
        foldtext_cache[bufnr] = cache
    end
    local entry = cache[fold_start]
    if entry and entry.fold_end == fold_end then return entry.text end

    -- 后缀
    local suffix = '󰈉 ' .. fold_lines .. ' lines'

    -- 第一行
    local first_line = vim.fn.getline(fold_start):gsub('%s+$', '')
    local segments = get_ts_hl_segments(bufnr, fold_start - 1, first_line)
    local result = segments or { { first_line } }

    -- 两个空格分隔，然后后缀
    table.insert(result, { '  ' })
    table.insert(result, { suffix, 'Comment' })

    -- 写入缓存
    -- 没有捕获时不缓存纯文本，避免异步高亮就绪后仍显示旧结果。
    if segments then cache[fold_start] = { text = result, fold_end = fold_end } end

    return result
end

-- 自定义 foldcolumn 图标：判断每一行应显示折叠/展开/留白图标
function M.fold_icon()
    local lnum = vim.v.lnum
    local fold_closed = vim.fn.foldclosed(lnum)
    local fcs = vim.opt.fillchars:get()

    -- 1. 已闭合的折叠：永远显示合上的图标
    if fold_closed == lnum then return (fcs.foldclose or '') .. ' ' end
    -- 2. 若光标所在行是折叠起点时，显示展开的图标
    if lnum == vim.fn.line '.' then
        local fold_level = vim.fn.foldlevel(lnum)
        local fold_level_before = lnum == 1 and 0 or vim.fn.foldlevel(lnum - 1)
        -- 如果当前行的折叠层级大于上一行，说明这里是代码块/函数的起点
        if fold_level > fold_level_before then return (fcs.foldopen or '') .. ' ' end
    end
    -- 3. 其他所有行留白
    return '  '
end

-- 清除指定 buffer 的 foldtext 缓存
function M.clear_cache(bufnr) foldtext_cache[bufnr] = nil end

function M.setup()
    -- fillchars 折叠相关
    vim.opt.fillchars:append { foldopen = '', foldclose = '', foldsep = ' ', fold = ' ' }

    -- 折叠选项
    vim.opt.foldtext = 'v:lua._G.custom_fold_text()'
    vim.opt.foldcolumn = '1' -- 在左侧显示折叠层级指示器 (0 为隐藏)
    vim.opt.foldlevel = 99 -- 默认不折叠任何代码
    vim.opt.foldlevelstart = 99 -- 打开文件时默认全展开
    vim.opt.foldenable = true -- 启用折叠
    vim.opt.foldminlines = 2 -- 少于 3 行的区域不创建折叠
    vim.opt.foldnestmax = 4 -- 最大折叠嵌套深度

    -- 导出全局函数供 statuscolumn 和 foldtext 使用
    _G.custom_fold_icon = M.fold_icon
    _G.custom_fold_text = M.fold_text
    vim.opt.statuscolumn = '%s%=%l %#FoldColumn#%{v:lua.custom_fold_icon()}%*'

    -- 内容变化用 changedtick 失效，卸载或停用语法时回收缓存。
    vim.api.nvim_create_autocmd({ 'BufUnload', 'FileType' }, {
        group = vim.api.nvim_create_augroup('fold', { clear = true }),
        callback = function(args) M.clear_cache(args.buf) end,
    })
end

return M

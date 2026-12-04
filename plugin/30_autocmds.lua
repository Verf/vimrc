-- 在当前注释中按o插入新行后不自动添加注释符，在 FileType 时调用以自动覆盖文件类似特定的配置
vim.api.nvim_create_autocmd('FileType', {
    group = _G.MyGroup,
    callback = function(ev)
        -- Markdown 的 after/ftplugin 已经设置了续行规则，不覆盖它。
        if vim.bo[ev.buf].filetype ~= 'markdown' then vim.cmd 'setlocal formatoptions-=c formatoptions-=o' end
    end,
    desc = "Proper 'formatoptions'",
})

local save_buffer = function(bufnr)
    -- 1. 检查 Buffer 是否被修改过 (modified)
    if not vim.bo[bufnr].modified then return end
    -- 2. 检查文件名是否为空 (排除未命名的新文件)
    local bufname = vim.api.nvim_buf_get_name(bufnr)
    if bufname == '' then return end
    -- 3. 排除特定的 buftype (只保存普通文件)
    -- 排除：terminal, prompt, quickfix, nofile (如 NvimTree, Telescope 等)
    if vim.bo[bufnr].buftype ~= '' then return end
    -- 4. 排除只读文件
    if vim.bo[bufnr].readonly then return end
    -- 5. 排除特定的 filetype
    local filetype = vim.bo[bufnr].filetype
    local exclude_ft = { 'gitcommit', 'gitrebase' }
    if vim.tbl_contains(exclude_ft, filetype) then return end
    -- 静默保存成功消息，但不要吞掉写入错误。
    local ok, err = pcall(vim.api.nvim_buf_call, bufnr, function() vim.cmd 'silent update' end)
    if not ok then vim.notify(('自动保存失败：%s\n%s'):format(bufname, err), vim.log.levels.WARN) end
end

-- 仅失焦时自动保存；离开缓冲区或退出时不隐式写入。
vim.api.nvim_create_autocmd('FocusLost', {
    group = _G.MyGroup,
    callback = function(ev) save_buffer(ev.buf) end,
    desc = 'Auto save when focus lost',
})

-- 保存新文件时自动创建父目录
vim.api.nvim_create_autocmd('BufWritePre', {
    group = _G.MyGroup,
    callback = function(ev)
        -- 专用 URI（如文件管理器）不能作为普通文件路径创建目录。
        if vim.bo[ev.buf].buftype ~= '' then return end
        local dir = vim.fn.fnamemodify(ev.file, ':h')
        if vim.fn.isdirectory(dir) == 0 then vim.fn.mkdir(dir, 'p') end
    end,
    desc = 'Auto-create parent directories on save',
})

-- help / man 默认竖向分屏
vim.api.nvim_create_autocmd('FileType', {
    group = _G.MyGroup,
    pattern = { 'help', 'man' },
    command = 'wincmd L',
})

-- 启动:terminal时自动进入输入模式
vim.api.nvim_create_autocmd('TermOpen', {
    group = _G.MyGroup,
    callback = function()
        vim.cmd 'startinsert'
        -- 关闭行号等无关显示项
        vim.opt_local.number = false
        vim.opt_local.relativenumber = false
        vim.opt_local.signcolumn = 'no'
        vim.opt_local.scrolloff = 0
        vim.opt_local.scrolloffpad = 0
    end,
})

-- shell进程退出时自动关闭buffer
vim.api.nvim_create_autocmd('TermClose', {
    group = _G.MyGroup,
    callback = function()
        -- 仅在正常退出(exit_code == 0)时自动关闭
        -- 如果是报错崩溃退出则能看到错误信息
        if vim.v.event.status == 0 then vim.api.nvim_buf_delete(0, { force = true }) end
    end,
})

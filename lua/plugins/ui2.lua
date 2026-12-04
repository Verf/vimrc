local M = {}

function M.setup(group)
    -- Headless 和显式关闭时沿用普通命令行。
    vim.o.cmdheight = 1
    if vim.env.NVIM_UI2 == '0' then return end
    vim.api.nvim_create_autocmd('UIEnter', {
        group = group,
        once = true,
        callback = function()
            local loaded, ui2 = pcall(require, 'vim._core.ui2')
            local ok, err = false, loaded and 'UI2 enable() 不可用' or ui2
            if loaded and type(ui2) == 'table' and type(ui2.enable) == 'function' then
                vim.o.cmdheight = 0
                ok, err = pcall(ui2.enable, {
                    enable = true,
                    msg = {
                        targets = {
                            [''] = 'msg',
                            empty = 'cmd',
                            bufwrite = 'msg',
                            confirm = 'cmd',
                            emsg = 'pager',
                            echo = 'pager',
                        },
                    },
                })
                if not ok then pcall(ui2.enable, { enable = false }) end
            end
            if not ok then
                vim.o.cmdheight = 1
                vim.notify('UI2 启用失败，已回退到普通命令行：' .. tostring(err), vim.log.levels.WARN)
            end
        end,
        desc = 'Enable experimental UI2 once, with a native fallback',
    })
end

return M

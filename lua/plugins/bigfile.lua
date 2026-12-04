-- 大文件只降载当前缓冲区，不改变文件类型或编辑安全选项。
local M = {}
local threshold = 2 * 1024 * 1024
local start = vim.treesitter.start

function M.is_big(buf) return vim.b[buf or 0].bigfile == true end

function M.lsp_root(markers)
    return function(buf, on_dir)
        if not M.is_big(buf) then on_dir(vim.fs.root(buf, markers)) end
    end
end

function M.setup()
    -- 0.13 的内置 Lua/Markdown 等 ftplugin 也会直接启动高亮。
    -- 在统一入口跳过，既不启动解析，也不影响 ftplugin 的其他设置。
    vim.treesitter.start = function(buf, lang)
        if not M.is_big(buf) then return start(buf, lang) end
    end

    local group = vim.api.nvim_create_augroup('BigFile', { clear = true })
    vim.api.nvim_create_autocmd('BufReadPre', {
        group = group,
        callback = function(ev)
            local stat = vim.bo[ev.buf].buftype == '' and vim.uv.fs_stat(ev.match)
            local big = stat and stat.type == 'file' and stat.size >= threshold or false
            if not big and not M.is_big(ev.buf) then return end
            vim.b[ev.buf].bigfile = big or nil
            if not big then return end

            -- 重新读取变大的文件时只卸载这一份文档，其他文件继续共享客户端。
            vim.treesitter.stop(ev.buf)
            for _, client in ipairs(vim.lsp.get_clients { bufnr = ev.buf }) do
                vim.lsp.buf_detach_client(ev.buf, client.id)
            end
            for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
                local opts = vim.wo[win][0]
                if not opts.diff and opts.foldmethod == 'expr' then opts.foldmethod = 'manual' end
            end
        end,
        desc = 'Classify regular files of at least 2 MiB before loading them',
    })
end

return M

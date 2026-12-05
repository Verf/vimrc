-- 路径作为 RPC 参数传递，不拼进 Lua 或 Vimscript 表达式。
local pipe, instance = arg[1], arg[2]
local paths = vim.list_slice(arg, 3)

local function fail(code, message)
    if message then io.stderr:write(tostring(message), '\n') end
    vim.cmd.cquit { args = { tostring(code) } }
end

local connected, channel = pcall(vim.fn.sockconnect, 'pipe', pipe, { rpc = true, trust = false })
if not connected or channel == 0 then fail(10) end

local ok, status = pcall(
    vim.rpcrequest,
    channel,
    'nvim_exec_lua',
    [[
    local instance, paths = ...
    if vim.env.NVIM_RIO_INSTANCE ~= instance or vim.env.TERM_PROGRAM ~= 'rio' then return 12 end
    if vim.v.vim_did_enter == 0 or #vim.api.nvim_list_uis() == 0 then return 11 end

    for _, path in ipairs(paths) do
        local buf = vim.fn.bufadd(path)
        assert(buf ~= 0, 'Could not add buffer: ' .. path)
        vim.bo[buf].buflisted = true
        -- 保留当前缓冲区的未保存修改，不创建窗口或标签页。
        vim.cmd.buffer { count = buf, mods = { hide = true } }
    end
    return 0
]],
    { instance, paths }
)

vim.fn.chanclose(channel)
if not ok then fail(13, status) end
if status ~= 0 then fail(status) end

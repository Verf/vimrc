local M = {}

function M.cwd(path) return vim.fs.normalize(vim.fn.fnamemodify(path or vim.fn.getcwd(), ':p')) end

function M.commands(cwd)
    local commands = {}
    if vim.fn.executable 'git' == 1 and vim.fs.root(cwd, '.git') then
        commands[#commands + 1] =
            { 'git', 'ls-files', '-z', '--deduplicate', '--cached', '--others', '--exclude-standard' }
    end
    if vim.fn.executable 'rg' == 1 then
        commands[#commands + 1] = { 'rg', '--files', '-0', '-j', '1', '--color=never' }
    end
    return commands
end

function M.decode(stdout, cwd)
    local items = {}
    for name in vim.gsplit(stdout, '\0', { plain = true, trimempty = true }) do
        items[#items + 1] = { text = name, path = vim.fs.joinpath(cwd, name) }
    end
    return items
end

function M.open(path)
    local pick = require 'mini.pick'
    local cwd = M.cwd(path)
    local commands = M.commands(cwd)
    -- mini.pick 会去掉一个尾部斜杠；盘符根目录必须保留 C:/，不能变成 C:。
    local source = {
        cwd = cwd:match '^%a:/$' and (cwd .. '/') or cwd,
        show = function(buf, items, query) pick.default_show(buf, items, query, { show_icons = true }) end,
    }
    if #commands == 0 then return pick.builtin.files({}, { source = source }) end
    source.name = ('Files (%s)'):format(commands[1][1])
    source.items = vim.schedule_wrap(function()
        if not pick.is_picker_active() then return end
        local cancelled, job, stop
        local function read(index)
            local cmd = commands[index]
            job = vim.system(
                cmd,
                { cwd = cwd },
                vim.schedule_wrap(function(result)
                    job = nil
                    if cancelled or not pick.is_picker_active() then return end
                    if result.code ~= 0 and not (cmd[1] == 'rg' and result.code == 1) and commands[index + 1] then
                        pick.set_picker_opts { source = { name = ('Files (%s)'):format(commands[index + 1][1]) } }
                        return read(index + 1)
                    end
                    if stop then vim.api.nvim_del_autocmd(stop) end
                    if result.code ~= 0 and not (cmd[1] == 'rg' and result.code == 1) then
                        vim.notify(vim.trim(result.stderr or ''), vim.log.levels.WARN)
                    end
                    pick.set_picker_items(M.decode(result.stdout or '', cwd))
                end)
            )
        end
        stop = vim.api.nvim_create_autocmd('User', {
            pattern = 'MiniPickStop',
            once = true,
            callback = function()
                cancelled = true
                if job then pcall(job.kill, job, 15) end
            end,
            desc = 'Cancel file enumeration when the picker closes',
        })
        read(1)
    end)
    return pick.start { source = source }
end

return M

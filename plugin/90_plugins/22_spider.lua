-- nvim-spider 的自实现替代，见 lua/plugins/subword.lua
Config.now(function()
    local function map_motion(key, desc)
        local function motion() require('plugins.subword').motion(key) end
        local plug = '<Plug>(subword-' .. key .. ')'

        vim.keymap.set({ 'n', 'x' }, key, motion, { desc = desc })
        vim.keymap.set('o', plug, motion, { desc = desc })
        -- zq 重复执行原生动作，不接受 Lua 回调作为动作。
        vim.keymap.set(
            'o',
            key,
            function() return vim.v.operator == 'zq' and key or plug end,
            { expr = true, desc = desc }
        )
    end

    map_motion('w', 'camelCase/subword forward')
    map_motion('e', 'camelCase/subword end')
    map_motion('b', 'camelCase/subword back')
end)

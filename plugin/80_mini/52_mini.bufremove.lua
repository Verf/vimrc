-- mini.bufremove
Config.later(function() require('mini.bufremove').setup {} end)

vim.keymap.set(
    { 'n', 'x' },
    '<leader>x',
    function() require('mini.bufremove').delete(0, false) end,
    { desc = 'Close Buffer' }
)

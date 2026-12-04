-- mini.pick
Config.now(
    function()
        require('mini.pick').setup {
            options = { use_cache = true },
            mappings = {
                choose_marked = '<C-q>',
            },
        }
    end
)

vim.keymap.set('n', '<leader>f', function() require('plugins.file_picker').open() end, { desc = 'Files' })
vim.keymap.set('n', '<leader>b', function() MiniPick.builtin.buffers() end, { desc = 'Buffers' })

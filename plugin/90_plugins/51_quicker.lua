-- Quickfix 上下文只修改显示，保留原生列表和跳转语义。
Config.now(function() require('plugins.quickfix').setup() end)

vim.keymap.set('n', '<leader>c', function() require('plugins.quickfix').toggle() end, { desc = 'Toggle quickfix' })

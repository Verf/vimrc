-- faster.nvim 的替代实现，见 lua/plugins/faster.lua
-- 功能：检测大文件和长行，尝试禁用 treesitter/lsp/syntax 等重功能
Config.now(function() require('plugins.faster').setup() end)

-- 在 mini.completion 之后注册，路径补全和 LSP 共用原生菜单。
Config.now(function() require('plugins.path_completion').setup() end)

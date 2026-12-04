-- 先注册读取前的大文件检测，再启用 LSP 和 Tree-sitter。
require('plugins.bigfile').setup()

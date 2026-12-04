-- 测维护命令和安装计划，不联网、不修改真实 parser 目录。
local api, fn, fs = vim.api, vim.fn, vim.fs
local script = fn.fnamemodify('scripts/treesitter-parsers.lua', ':p')
vim.opt.rtp:prepend(fn.getcwd())
local config = require 'plugins.treesitter_parsers'
local function eq(actual, expected)
    assert(
        vim.deep_equal(actual, expected),
        ('预期 %s，得到 %s'):format(vim.inspect(expected), vim.inspect(actual))
    )
end
local function test(name, body)
    body()
    print('PASS ' .. name)
end

local system, notify = vim.system, vim.notify
local launched, notices = {}, {}
vim.system = function(argv, opts, callback)
    eq(argv[7], '-l')
    eq(argv[8], fs.joinpath(fn.stdpath 'config', 'scripts/treesitter-parsers.lua'))
    assert(opts.text)
    launched[#launched + 1] = argv[9]
    callback { code = 0, stdout = 'ok' }
end
vim.notify = function(msg) notices[#notices + 1] = msg end
config.setup(api.nvim_create_augroup('ParserTest', { clear = true }))
local function pack(name, kind)
    api.nvim_exec_autocmds('PackChanged', { data = { spec = { name = name }, kind = kind } })
end
local function drain()
    assert(vim.wait(1000, function() return #notices > 0 end))
end

test('package installation never starts the parser worker', function()
    pack('nvim-treesitter', 'install')
    drain()
    eq(launched, {})
    assert(notices[1]:find(':TSParsersSync', 1, true))
end)

test('a Tree-sitter update queues one offline check, other plugins do not', function()
    notices = {}
    pack('mini.nvim', 'update')
    pack('nvim-treesitter', 'update')
    pack('nvim-treesitter-textobjects', 'update')
    drain()
    eq(launched, { 'check' })
end)

test('manual check, sync, and force are distinct worker actions', function()
    local function command(cmd)
        notices = {}
        vim.cmd(cmd)
        assert(vim.wait(1000, function() return notices[2] == 'ok' end))
    end
    -- 先让上一个更新触发的异步检查退出。
    assert(vim.wait(1000, function() return notices[2] == 'ok' end))
    command 'TSParsersCheck'
    command 'TSParsersSync'
    command 'TSParsersSync!'
    eq(launched, { 'check', 'check', 'sync', 'force' })
end)
vim.system, vim.notify = system, notify

local root = fn.tempname()
local site = fs.joinpath(root, 'site')
for _, dir in ipairs {
    'pack/core/opt/nvim-treesitter',
    'pack/core/opt/nvim-treesitter-textobjects',
    'parser',
    'parser-info',
    'queries/testlang',
} do
    fn.mkdir(fs.joinpath(site, dir), 'p')
end
vim.opt.packpath:prepend(site)
local stdpath, executable = fn.stdpath, fn.executable
fn.stdpath = function(kind) return kind == 'data' and root or stdpath(kind) end
fn.executable = function() return 1 end
config.managed, config.bundled = { 'testlang' }, {}
package.loaded['nvim-treesitter.parsers'] =
    { testlang = { tier = 1, install_info = { revision = 'correct', queries = 'queries' } } }
local attempts = 0
package.loaded['nvim-treesitter'] = {
    install = function(languages, opts)
        eq(languages, { 'testlang' })
        assert(opts.force)
        attempts = attempts + 1
        return { wait = function() return false end }
    end,
}

local function try(action)
    arg = { action }
    return pcall(dofile, script)
end
local ok, err = xpcall(function()
    test('offline check notices an absent parser even when its queries remain', function()
        fn.writefile({ 'correct' }, fs.joinpath(site, 'parser-info/testlang.revision'))
        local success, message = try 'check'
        assert(not success and message:find('缺少 parser', 1, true))
        eq(attempts, 0)
    end)
    test('offline check catches a stale grammar revision', function()
        fn.writefile({ 'dummy' }, fs.joinpath(site, 'parser/testlang.so'))
        fn.writefile({ 'obsolete' }, fs.joinpath(site, 'parser-info/testlang.revision'))
        local success, message = try 'check'
        assert(not success and message:find('parser revision 不匹配', 1, true))
        eq(attempts, 0)
    end)
    test('an upstream build failure does not report successful synchronization', function()
        local success, message = try 'sync'
        assert(not success and message:find('上游安装未全部成功', 1, true))
        eq(attempts, 1)
    end)
end, debug.traceback)
fn.stdpath, fn.executable = stdpath, executable
fn.delete(root, 'rf')
if not ok then error(err, 0) end

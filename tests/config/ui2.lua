-- 验证 UI2 的启用时机、显式关闭和失败回退，不需要图形前端。
vim.opt.rtp:prepend(vim.fn.getcwd())
local setup = require('plugins.ui2').setup
local api = vim.api
local group = api.nvim_create_augroup('UI2Test', { clear = true })
local key = 'vim._core.ui2'
local env = vim.env.NVIM_UI2
local saved = package.loaded[key]

local function test(name, value, enable, body)
    api.nvim_clear_autocmds { group = group }
    vim.env.NVIM_UI2 = value
    package.loaded[key] = { enable = enable }
    setup(group)
    assert(vim.o.cmdheight == 1)
    body(function() api.nvim_exec_autocmds('UIEnter', { group = group }) end)
    print('PASS ' .. name)
end

local calls = 0
test('UI2 starts once on attach and reserves a command-line row', nil, function(opts)
    calls = calls + 1
    assert(vim.o.cmdheight == 1)
    assert(opts.enable and opts.msg.targets.confirm == 'cmd' and opts.msg.targets.emsg == 'pager')
end, function(attach)
    assert(calls == 0)
    attach()
    attach()
    assert(calls == 1 and vim.o.cmdheight == 1)
end)

test(
    'NVIM_UI2=0 keeps the classic command line',
    '0',
    function() error 'unexpected UI2 initialization' end,
    function(attach)
        attach()
        assert(vim.o.cmdheight == 1)
    end
)

local cleaned = false
test('UI2 setup failure cleans up and restores the classic command line', nil, function(opts)
    if opts.enable then
        vim.o.cmdheight = 0
        error 'intentional init failure'
    end
    cleaned = true
end, function(attach)
    attach()
    assert(vim.o.cmdheight == 1 and cleaned)
end)
package.loaded[key] = true -- 模拟上游移除或改名 enable()。
setup(group)
api.nvim_exec_autocmds('UIEnter', { group = group })
assert(vim.o.cmdheight == 1)
print 'PASS missing UI2 API leaves the classic command line usable'
package.loaded[key] = saved
vim.env.NVIM_UI2 = env

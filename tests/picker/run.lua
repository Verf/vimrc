vim.opt.rtp:prepend(vim.fn.getcwd())
local picker = require 'plugins.file_picker'
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
local repo, worktree = vim.fs.joinpath(root, 'repo'), vim.fs.joinpath(root, 'work tree')
local function git(cwd, args)
    local result = vim.system(vim.list_extend({ 'git', '-C', cwd }, args)):wait()
    assert(result.code == 0, result.stderr)
end
local function put(dir, name) assert(vim.fn.writefile({ 'test' }, vim.fs.joinpath(dir, name)) == 0) end
local ok, err = xpcall(function()
    vim.fn.mkdir(repo, 'p')
    git(repo, { 'init', '-q' })
    put(repo, '中文 file.txt')
    git(repo, { 'add', '.' })
    git(repo, { '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'test' })
    git(repo, { 'worktree', 'add', '--detach', worktree })
    assert(vim.uv.fs_stat(vim.fs.joinpath(worktree, '.git')).type == 'file')
    local names = { '中文 file.txt', 'other file.txt' }
    if vim.fn.has 'win32' == 0 then names[#names + 1] = 'line\nbreak.txt' end
    for i = 2, #names do
        put(worktree, names[i])
    end
    local cwd = picker.cwd(worktree .. '/')
    local cmd = picker.commands(cwd)[1]
    assert(cmd[1] == 'git')
    local result = vim.system(cmd, { cwd = cwd }):wait()
    assert(result.code == 0, result.stderr)
    local items = picker.decode(result.stdout, cwd)
    assert(#items == #names)
    for _, item in ipairs(items) do
        assert(vim.tbl_contains(names, item.text))
        assert(vim.uv.fs_stat(item.path).type == 'file')
    end
    local branch_dir = vim.fs.joinpath(worktree, 'sub')
    vim.fn.mkdir(branch_dir, 'p')
    put(branch_dir, 'nested.txt')
    local sub = vim.system(picker.commands(branch_dir)[1], { cwd = branch_dir }):wait()
    assert(sub.stdout == 'nested.txt\0')
    local drive = cwd:match '^%a:/'
    assert(picker.cwd(drive or '/') == (drive or '/'))
    print 'PASS worktree, subdirectory scope, NUL-delimited filenames and root directory'
end, debug.traceback)
vim.fn.delete(root, 'rf')
if not ok then error(err, 0) end

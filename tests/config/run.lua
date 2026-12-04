-- 用当前配置启动子进程，验证真实退出命令和编辑行为。
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')

local function eq(actual, expected)
    assert(
        vim.deep_equal(actual, expected),
        ('预期 %s，得到 %s'):format(vim.inspect(expected), vim.inspect(actual))
    )
end

local function fixture(name, lines)
    local path = vim.fs.joinpath(root, name .. '.txt')
    eq(vim.fn.writefile(lines or { 'before' }, path), 0)
    return path
end

local function run(path, code, quit, cwd)
    local script = vim.fs.joinpath(root, 'case.lua')
    local body = 'local ok, err = xpcall(function()\n' .. code .. '\nend, debug.traceback)\n'
    body = body .. "if not ok then io.stderr:write(err, '\\n'); vim.cmd('cquit') end"
    eq(vim.fn.writefile(vim.split(body, '\n', { plain = true }), script), 0)
    local result = vim.system({
        vim.v.progpath,
        '--headless',
        '-i',
        'NONE',
        '-n',
        '--cmd',
        'lua vim.env.NVIM = nil', -- 防止 flatten 把测试文件转发给父进程。
        '-c',
        'set noundofile',
        '-c',
        ('lua dofile(%q)'):format(script),
        '-c',
        quit or 'qa!',
        '--',
        path,
    }, { text = true, cwd = cwd }):wait(10000)
    assert(result.code == 0, ('子进程失败：%s'):format(vim.inspect(result)))
end

local function test(name, fn)
    fn()
    print('PASS ' .. name)
end

local ok, err = xpcall(function()
    test('q! leaves the file unchanged', function()
        local path = fixture 'quit'
        run(path, "vim.api.nvim_set_current_line('after')", 'q!')
        eq(vim.fn.readfile(path), { 'before' })
    end)

    test('q! on a split does not auto-save on BufLeave', function()
        local path = fixture 'split'
        local other = fixture 'other'
        run(
            path,
            ([=[
            vim.cmd.vsplit(vim.fn.fnameescape(%q))
            vim.api.nvim_set_current_line('after')
            vim.cmd('q!')
            assert(#vim.api.nvim_list_wins() == 1)
        ]=]):format(other)
        )
        eq(vim.fn.readfile(other), { 'before' })
    end)

    test('qa! leaves both current and hidden files unchanged', function()
        local path = fixture 'quit-all'
        local other = fixture 'hidden'
        run(
            path,
            ([=[
            local buf = vim.fn.bufadd(%q)
            vim.fn.bufload(buf)
            assert(vim.fn.bufwinid(buf) == -1)
            vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'hidden edit' })
            vim.api.nvim_set_current_line('current edit')
        ]=]):format(other)
        )
        eq(vim.fn.readfile(path), { 'before' })
        eq(vim.fn.readfile(other), { 'before' })
    end)

    test('FocusLost still saves an ordinary named buffer', function()
        local path = fixture 'focus'
        run(
            path,
            [[
            vim.api.nvim_set_current_line('after')
            vim.api.nvim_exec_autocmds('FocusLost', { buffer = 0 })
            assert(not vim.bo.modified)
        ]]
        )
        eq(vim.fn.readfile(path), { 'after' })
    end)

    test('wq still saves explicitly', function()
        local path = fixture 'write-quit'
        run(path, "vim.api.nvim_set_current_line('after')", 'wq')
        eq(vim.fn.readfile(path), { 'after' })
    end)

    test(
        '<leader>x defaults to keeping unsaved changes',
        function()
            run(
                fixture 'close',
                [[
            vim.cmd.enew()
            local buf = vim.api.nvim_get_current_buf()
            vim.api.nvim_set_current_line('unsaved')
            local confirm = vim.fn.confirm
            local prompted = false
            vim.fn.confirm = function(_, _, default)
                prompted = true
                assert(default == 1)
                return default
            end
            local close = vim.fn.maparg('<Space>x', 'n', false, true).callback
            close()
            vim.fn.confirm = confirm
            assert(prompted and vim.api.nvim_get_current_buf() == buf and vim.bo.modified)
            assert(vim.api.nvim_get_current_line() == 'unsaved')
            vim.bo.modified = false
            close()
            assert(not vim.bo[buf].buflisted)
        ]]
            )
        end
    )

    test(
        'native macro edits can be undone',
        function()
            run(
                fixture 'macro',
                [[
            assert(vim.fn.maparg('@', 'n') == '')
            vim.fn.setreg('q', '0x')
            vim.api.nvim_feedkeys('@q', 'xt', false)
            assert(vim.api.nvim_get_current_line() == 'efore')
            vim.cmd.undo()
            assert(vim.api.nvim_get_current_line() == 'before')
        ]]
            )
        end
    )

    test(
        'Markdown keeps its local formatting without changing other filetypes',
        function()
            run(
                fixture 'formatoptions',
                [[
            vim.bo.filetype = 'markdown'
            assert(vim.bo.formatoptions == 'tcqlnj', vim.bo.formatoptions)
            vim.bo.formatoptions = 'corq'
            vim.bo.filetype = 'text'
            assert(not vim.bo.formatoptions:find('[co]'), vim.bo.formatoptions)
        ]]
            )
        end
    )

    test('large-file isolation and Tree-sitter selection with LSP fallback', function()
        local script = vim.fn.fnamemodify('tests/config/bigfile.lua', ':p')
        run(fixture 'large-file', ('dofile(%q)'):format(script))
    end)

    test(
        'fold text queries a whole line once, keeps Unicode and invalidates after edits',
        function()
            run(
                fixture('fold-text', { 'local 中文 = 42', 'line two', 'line three' }),
                [[
            vim.wo.foldmethod = 'manual'
            vim.cmd('1,3fold')
            local calls = 0
            vim.treesitter.get_captures = function(_, row)
                assert(row == 0)
                calls = calls + 1
                return { { row = 0, col = 6, end_row = 0, end_col = 12, capture = 'variable', lang = 'lua', metadata = {} } }
            end
            local result
            vim.wo.foldtext = function()
                result = require('plugins.fold').fold_text()
                return result
            end
            vim.fn.foldtextresult(1)
            vim.fn.foldtextresult(1)
            assert(calls == 1 and result[2][1] == '中文' and result[2][2] == '@variable.lua')
            assert(result[#result][1]:find('3 lines', 1, true))
            vim.api.nvim_buf_set_text(0, 0, 6, 0, 12, { '文本' })
            vim.fn.foldtextresult(1)
            assert(calls == 2 and result[2][1] == '文本', vim.inspect({ calls, result }))
        ]]
            )
        end
    )

    test('Files owns directory startup, :edit, and session restoration', function()
        local folder = vim.fs.joinpath(root, 'directory with spaces')
        local other = vim.fs.joinpath(root, 'second directory')
        local session = vim.fs.joinpath(root, 'files-session.vim')
        vim.fn.mkdir(folder, 'p')
        vim.fn.mkdir(other, 'p')
        vim.fn.writefile({ 'content' }, vim.fs.joinpath(folder, 'entry.txt'))
        run(
            '.',
            ([=[
            assert(vim.g.loaded_nvim_dir_plugin == 1)
            assert(vim.bo.filetype == 'files' and vim.bo.buftype == 'acwrite')
            assert(vim.api.nvim_get_current_line():find('entry.txt', 1, true))
            local name = vim.api.nvim_buf_get_name(0)
            -- 现有 sessionoptions 不自动保存 acwrite 窗口；验证显式 URI 的恢复。
            vim.fn.writefile({ 'edit ' .. vim.fn.fnameescape(name) }, %q)
            vim.cmd.edit(vim.fn.fnameescape(%q))
            assert(vim.bo.filetype == 'files' and vim.api.nvim_buf_get_name(0) ~= name)
            vim.cmd.source(vim.fn.fnameescape(%q))
            assert(vim.bo.filetype == 'files' and vim.api.nvim_buf_get_name(0) == name)
        ]=]):format(session, other, session),
            nil,
            folder
        )
        run(
            fixture 'fresh-session',
            ('vim.cmd.source(vim.fn.fnameescape(%q)); assert(vim.bo.filetype == "files" and vim.api.nvim_get_current_line():find("entry.txt", 1, true))'):format(
                session
            )
        )
    end)

    test('native scrolloffpad centers the last line', function()
        local path = fixture('eof', vim.tbl_map(tostring, vim.fn.range(1, 100)))
        run(
            path,
            [[
            assert(vim.o.scrolloff == 999 and vim.o.scrolloffpad == 1)
            vim.cmd.normal({ 'G', bang = true })
            vim.cmd.redraw()
            assert(vim.fn.line('.') == 100)
            assert(math.abs(vim.fn.winline() - vim.fn.winheight(0) / 2) <= 1)
        ]]
        )
    end)
end, debug.traceback)
vim.fn.delete(root, 'rf')
if not ok then error(err, 0) end

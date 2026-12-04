-- 从独立 Neovim 进程同步，以免读到旧插件模块或已加载的 parser。
local fs, fn, uv = vim.fs, vim.fn, vim.uv
local source = debug.getinfo(1, 'S').source:sub(2)
vim.opt.rtp:prepend(fs.dirname(fs.dirname(fn.fnamemodify(source, ':p'))))
local config = require 'plugins.treesitter_parsers'
local action = arg[1] or 'check'
assert(vim.tbl_contains({ 'check', 'sync', 'force' }, action), '用法：treesitter-parsers.lua [check|sync|force]')

vim.cmd 'packadd! nvim-treesitter'
vim.cmd 'packadd! nvim-treesitter-textobjects'
local ts = require 'nvim-treesitter'
local manifest = require 'nvim-treesitter.parsers'
local site = fs.joinpath(fn.stdpath 'data', 'site')
local upstream = fs.joinpath(site, 'pack/core/opt/nvim-treesitter/runtime/queries')
local bundled = {}
for _, lang in ipairs(config.bundled) do
    bundled[lang] = true
end

local targets, seen = {}, {}
local function add(lang)
    if seen[lang] or bundled[lang] then return end
    seen[lang] = true
    local spec = assert(manifest[lang], 'nvim-treesitter 不再提供 ' .. lang)
    assert(spec.tier ~= 4, 'nvim-treesitter 不再支持 ' .. lang)
    targets[#targets + 1] = lang
    for _, dep in ipairs(spec.requires or {}) do
        add(dep)
    end
end
for _, lang in ipairs(config.managed) do
    add(lang)
end
table.sort(targets)

local function pending()
    local repair, messages = {}, {}
    for _, lang in ipairs(targets) do
        local info = manifest[lang].install_info
        local reason = {}
        -- 上游把 parser 和 revision 分别写入 site/parser 和 site/parser-info。
        -- 不能仅看 get_installed()：只有 queries 残留时它也会报告已安装。
        if info then
            local binary = fs.joinpath(site, 'parser', lang .. '.so')
            local stat = uv.fs_stat(binary)
            if not stat or stat.type ~= 'file' or stat.size == 0 then reason[#reason + 1] = '缺少 parser' end
            if info.revision then
                local ok, revision = pcall(fn.readfile, fs.joinpath(site, 'parser-info', lang .. '.revision'), '', 1)
                if not ok or revision[1] ~= info.revision then reason[#reason + 1] = 'parser revision 不匹配' end
            end
        end
        local query_source = fs.joinpath(upstream, lang)
        if (info and info.queries) or uv.fs_stat(query_source) then
            local dest = fs.joinpath(site, 'queries', lang)
            local stat = uv.fs_stat(dest)
            if not stat or stat.type ~= 'directory' then
                reason[#reason + 1] = '缺少 queries'
            elseif not (info and info.queries) and uv.fs_realpath(dest) ~= uv.fs_realpath(query_source) then
                reason[#reason + 1] = 'queries 没有指向当前插件'
            end
        end
        if #reason > 0 then
            repair[#repair + 1] = lang
            messages[#messages + 1] = ('%s: %s'):format(lang, table.concat(reason, '、'))
        end
    end
    return repair, messages
end

local repair, problems = pending()
if action == 'force' then repair = targets end
if action ~= 'check' and #repair > 0 then
    for _, tool in ipairs { 'tree-sitter', 'curl', 'tar' } do
        assert(fn.executable(tool) == 1, '未在 PATH 找到 ' .. tool)
    end
    print('同步：' .. table.concat(repair, ', '))
    local success = ts.install(repair, { force = true, max_jobs = 4, summary = true }):wait(300000)
    assert(
        success == true,
        '上游安装未全部成功；未完成同步。Windows 如遇 parser 正在使用，请退出 Neovim 后重试。'
    )
    _, problems = pending()
end
assert(#problems == 0, '以下 grammars 尚未同步：\n' .. table.concat(problems, '\n'))

-- 在未加载旧 parser 的进程中校验 ABI，并编译常用 queries（含 textobjects）。
local verified = 0
local check = vim.list_extend(vim.deepcopy(config.bundled), targets)
for _, lang in ipairs(check) do
    if bundled[lang] or manifest[lang].install_info then
        local ok, why = vim.treesitter.language.add(lang)
        assert(ok, ('无法加载 %s parser: %s'):format(lang, tostring(why)))
        for _, kind in ipairs { 'highlights', 'injections', 'folds', 'indents', 'textobjects' } do
            local valid, err = pcall(vim.treesitter.query.get, lang, kind)
            assert(valid, ('%s/%s query 无法编译: %s'):format(lang, kind, err))
        end
        verified = verified + 1
    end
end

if uv.fs_stat(fs.joinpath(site, 'parser/diff.so')) then
    print '检测到旧用户 diff parser。0.13 已内置 diff；可用 :TSUninstall diff 移除旧副本，再重启。'
end
print(('Tree-sitter：%d 个 parser 及对应 queries 验证通过。'):format(verified))
if action ~= 'check' and #repair > 0 then print '已同步。请重启 Neovim 以加载更新后的 parsers。' end

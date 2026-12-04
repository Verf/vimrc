-- mini.ai
Config.now(function()
    local spec_treesitter = require('mini.ai').gen_spec.treesitter
    local is_big = require('plugins.bigfile').is_big
    local function treesitter(captures)
        local spec = spec_treesitter(captures)
        return function(...)
            if not is_big() then return spec(...) end
        end
    end
    require('mini.ai').setup {
        n_lines = 200,
        custom_textobjects = {
            d = { '%f[%d]%d+' },
            s = {
                {
                    '%u[%l%d]+%f[^%l%d]',
                    '%f[%S][%l%d]+%f[^%l%d]',
                    '%f[%P][%l%d]+%f[^%l%d]',
                    '^[%l%d]+%f[^%l%d]',
                },
                '^().*()$',
            },
            c = treesitter { a = '@class.outer', i = '@class.inner' },
            f = treesitter { a = '@function.outer', i = '@function.inner' },
        },
    }
end)

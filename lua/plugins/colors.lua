--- Смешать два цвета (#rrggbb): factor 0 -> a, 1 -> b.
---@param a string
---@param b string
---@param factor number
---@return string
local function blend(a, b, factor)
    local function ch(c, i)
        return tonumber(c:sub(2 + i * 2, 3 + i * 2), 16)
    end
    local out = { "#" }
    for i = 0, 2 do
        local v = ch(a, i) + (ch(b, i) - ch(a, i)) * factor
        out[#out + 1] = string.format("%02x", math.floor(v + 0.5))
    end
    return table.concat(out)
end

return {
    {
        "webhooked/kanso.nvim",
        lazy = false,
        config = function()
            require('kanso').setup({
                italic = false,
                transparency = false,
                theme = 'zen',
                minimal = true,
                overrides = function(colors)
                    local p = colors.palette
                    -- Фон окна — то, к чему приглушаем. При transparent = true
                    -- kanso отдаёт "NONE", тогда берём самый тёмный из палитры.
                    local bg = colors.theme.ui.bg
                    if type(bg) ~= "string" or not bg:match("^#%x%x%x%x%x%x$") then
                        bg = p.inkBg0
                    end
                    -- Приглушить, подмешав фон: 0 — исходный цвет, 1 — фон.
                    local quiet = function(hex)
                        return blend(hex, bg, 0.5)
                    end
                    return {
                        DiffAdd = { bg = "#0c1612" },
                        DiffDelete = { bg = "#2f181e" },
                        DiffChange = { bg = "#0d1726" },
                        DiffText = { bg = "#1d3d52" },

                        -- Знаки в git-колонке: цвет = стадия, форма глифа = тип
                        -- изменения (см. lua/plugins/gitsigns.lua).
                        --
                        -- Неиндексированное = то, над чем ещё есть работа:
                        -- яркие цвета.
                        GitSignsAdd = { fg = p.gitGreen },
                        GitSignsChange = { fg = p.gitYellow },
                        GitSignsDelete = { fg = p.gitRed },
                        GitSignsChangedelete = { fg = p.gitRed },
                        GitSignsTopdelete = { fg = p.gitRed },
                        GitSignsUntracked = { fg = p.gray2 },

                        -- Уже в индексе = сделано: те же оттенки, но с
                        -- подмешанным фоном — тихие, не тянут взгляд.
                        -- Kanso эти группы не задаёт, и без них gitsigns выводит
                        -- их из обычных, смешивая цвет лишь на 50% с фоном —
                        -- отсюда и путаница между staged и unstaged.
                        GitSignsStagedAdd = { fg = quiet(p.gitGreen) },
                        GitSignsStagedChange = { fg = quiet(p.gitYellow) },
                        GitSignsStagedDelete = { fg = quiet(p.gitRed) },
                        GitSignsStagedChangedelete = { fg = quiet(p.gitRed) },
                        GitSignsStagedTopdelete = { fg = quiet(p.gitRed) },
                    }
                end,
            })
            vim.cmd.colorscheme("kanso")
            vim.opt.background = "dark" -- or "light"
        end
    }
}

return {
	"stevearc/conform.nvim",
	opts = {},
	config = function()
		local conform = require("conform")
		conform.setup({
			formatters = {
				deno_fmt = {
					append_args = {
						"--indent-width",
						"4",
						"--prose-wrap",
						"never",
					},
				},
				sqlfluff = {
					args = { "format", "--dialect=postgres", "-" },
				},
				-- JSON в <i18n> и др. treesitter-injections (см. queries/vue/injections.scm)
				injected = {
					options = {
						ignore_errors = true,
					},
				},
			},
			formatters_by_ft = {
				lua = { "stylua" },
				python = { "ruff_fix", "ruff_format" }, -- ruff
				go = { "goimports", "gofmt" },
				tex = { "tex-fmt" },
				javascript = { "prettier" },
				typescript = { "prettier" },
				typescriptreact = { "prettier" },
				php = { "mago_format" },
				html = { "djlint" },
				smarty = { "djlint" },
				jsx = { "prettier" },
				vue = { "prettier", "injected" },
				json = { "prettier" },
				jsonc = { "prettier" },
				markdown = { "injected", "deno_fmt" },
				scss = { "prettier" },
				css = { "prettier" },
				gdscript = { "gdformat" },
				sql = { "sqlfluff" },
				sh = { "shfmt" },
			},
		})

		---Пересекается ли range с treesitter-injection (например json в <i18n>).
		---@param bufnr integer
		---@param range { start: integer[], ["end"]: integer[] }
		---@return boolean
		local function range_overlaps_injection(bufnr, range)
			local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
			if not ok or not parser then
				return false
			end
			parser:parse()
			local root_lang = parser:lang()
			local start_row = range.start[1] - 1
			local end_row = range["end"][1] - 1
			for lang, tree in pairs(parser:children()) do
				if lang ~= root_lang then
					for _, regions in ipairs(tree:included_regions()) do
						for _, region in ipairs(regions) do
							local srow, _, _, erow = unpack(region)
							if srow <= end_row and erow >= start_row then
								return true
							end
						end
					end
				end
			end
			return false
		end

		---Для vue + range: не звать prettier (ломает JSON в <i18n>), только injected.
		---@param bufnr integer
		---@param range? { start: integer[], ["end"]: integer[] }
		---@return table
		local function vue_range_format_opts(bufnr, range)
			local opts = { range = range }
			if not range then
				return opts
			end
			if range_overlaps_injection(bufnr, range) then
				opts.formatters = { "injected" }
				opts.lsp_format = "never"
			else
				opts.formatters = { "prettier" }
			end
			return opts
		end

		---@param bufnr? integer
		---@param mode "v"|"V"
		---@return { start: integer[], ["end"]: integer[] }
		local function range_from_selection(bufnr, mode)
			bufnr = bufnr or 0
			local start = vim.fn.getpos("v")
			local end_ = vim.fn.getpos(".")
			local start_row, start_col = start[2], start[3]
			local end_row, end_col = end_[2], end_[3]
			if start_row == end_row and end_col < start_col then
				end_col, start_col = start_col, end_col
			elseif end_row < start_row then
				start_row, end_row = end_row, start_row
				start_col, end_col = end_col, start_col
			end
			if mode == "V" then
				start_col = 1
				local line = vim.api.nvim_buf_get_lines(bufnr, end_row - 1, end_row, true)[1]
				end_col = #line
			end
			return {
				start = { start_row, start_col - 1 },
				["end"] = { end_row, end_col - 1 },
			}
		end

		---gq / formatexpr: на выделении внутри injection — только injected.
		function _G.ConformFormatexpr()
			if vim.tbl_contains({ "i", "R", "ic", "ix" }, vim.fn.mode()) then
				return 1
			end

			local start_lnum = vim.v.lnum
			local end_lnum = start_lnum + vim.v.count - 1
			if start_lnum <= 0 or end_lnum <= 0 then
				return 0
			end

			local bufnr = vim.api.nvim_get_current_buf()
			local opts = { async = false, bufnr = bufnr }

			if vim.v.count == vim.fn.line("$") then
				opts.range = nil
			else
				local range = {
					start = { start_lnum, 0 },
					["end"] = { end_lnum, #vim.fn.getline(end_lnum) },
				}
				if vim.bo[bufnr].filetype == "vue" then
					opts = vim.tbl_extend("force", opts, vue_range_format_opts(bufnr, range))
				else
					opts.range = range
				end
			end

			conform.format(opts)
			return 0
		end

		vim.o.formatexpr = "v:lua.ConformFormatexpr()"

		local function leave_visual()
			local mode = vim.api.nvim_get_mode().mode
			if vim.startswith(string.lower(mode), "v") then
				vim.api.nvim_feedkeys(
					vim.api.nvim_replace_termcodes("<Esc>", true, false, true),
					"n",
					true
				)
			end
		end

		local function conform_format(opts)
			opts = opts or {}
			opts.async = true
			if opts.lsp_format == nil and opts.lsp_fallback == nil then
				opts.lsp_fallback = true
			end
			conform.format(opts, function(err)
				if not err then
					leave_visual()
				end
			end)
		end

		-- Normal: весь буфер (с подтверждением). Visual: выделение; в <i18n> — injected JSON.
		vim.keymap.set({ "n" }, "<leader>=", function()
			vim.ui.input({
				prompt = "Do you want to format the file? [y/n]\n",
			}, function(input)
				if input == "y" then
					conform_format()
				end
			end)
		end)

		vim.keymap.set({ "v" }, "<leader>=", function()
			local bufnr = vim.api.nvim_get_current_buf()
			local mode = vim.api.nvim_get_mode().mode
			local range = range_from_selection(bufnr, mode)
			local opts = { range = range }
			if vim.bo[bufnr].filetype == "vue" then
				opts = vue_range_format_opts(bufnr, range)
				opts.async = true
			end
			conform_format(opts)
		end, { desc = "Format selection (vue <i18n> via injected JSON)" })
	end,
}

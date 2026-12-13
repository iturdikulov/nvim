return {
	"mfussenegger/nvim-lint",
	enabled = not require("config.platform").is_windows,
	event = { "BufReadPre", "BufNewFile" },
	config = function()
		local lint = require("lint")

		lint.linters_by_ft = {
			javascript = { "eslint_d" },
			javascriptreact = { "eslint_d" },
			typescript = { "eslint_d" },
			typescriptreact = { "eslint_d" },
			vue = { "eslint_d" },
		}

		local eslint_root_markers = {
			"eslint.config.mjs",
			"eslint.config.js",
			"eslint.config.cjs",
			".eslintrc.cjs",
			".eslintrc.js",
			".eslintrc.json",
		}

		---@param bufnr integer
		---@return string?
		local function eslint_package_root(bufnr)
			return vim.fs.root(bufnr, eslint_root_markers)
		end

		---@param linter lint.Linter
		---@return lint.Linter
		local function wrap_eslint_for_package(linter)
			if linter.name ~= "eslint_d" then
				return linter
			end

			local bufnr = vim.api.nvim_get_current_buf()
			local package_root = eslint_package_root(bufnr)
			if not package_root then
				return linter
			end

			linter.cwd = package_root
			local local_eslint_d = vim.fs.joinpath(package_root, "node_modules", ".bin", "eslint_d")
			local local_eslint = vim.fs.joinpath(package_root, "node_modules", ".bin", "eslint")
			if vim.fn.executable(local_eslint_d) == 1 then
				linter.cmd = local_eslint_d
			elseif vim.fn.executable(local_eslint) == 1 then
				linter.cmd = local_eslint
			end
			return linter
		end

		local lint_timer = vim.uv.new_timer()
		local lint_debounce_ms = 500

		local function run_lint()
			lint.try_lint(nil, {
				wrap_linter = wrap_eslint_for_package,
				ignore_errors = true,
			})
		end

		---@param wait integer|nil
		local function schedule_lint(wait)
			lint_timer:stop()
			lint_timer:start(wait or lint_debounce_ms, 0, vim.schedule_wrap(run_lint))
		end

		vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost" }, {
			group = vim.api.nvim_create_augroup("nvim_lint", { clear = true }),
			callback = function()
				schedule_lint(0)
			end,
		})

		vim.api.nvim_create_autocmd({ "InsertLeave", "TextChanged", "TextChangedI" }, {
			group = vim.api.nvim_create_augroup("nvim_lint_change", { clear = true }),
			callback = function()
				schedule_lint(lint_debounce_ms)
			end,
		})
	end,
}

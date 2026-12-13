return {
	"nvim-treesitter/nvim-treesitter",
	lazy = false,
	build = ":TSUpdate",
	branch = "main",
	dependencies = {
		-- "nvim-treesitter/nvim-treesitter-textobjects",
	},
	opts = {
		auto_install = true,
	},
	config = function(_, opts)
		local is_windows = require("config.platform").is_windows
		-- tree-sitter CLI uses the cc crate. Leftover VS Build Tools still make
		-- it pick cl.exe even when cl is not on PATH. Prefer zig via a wrapper.
		if is_windows and (vim.env.CC == nil or vim.env.CC == "") then
			if vim.fn.executable("zig") == 1 then
				-- Zig 0.16 rejects LLVM triples like x86_64-pc-windows-msvc.
				vim.env.ZIG_CC_TARGET = jit.arch == "arm64" and "aarch64-windows-gnu"
					or "x86_64-windows-gnu"
				vim.env.CC = vim.fs.joinpath(vim.fn.stdpath("config"), "scripts", "zig-cc.cmd")
			elseif vim.fn.executable("gcc") == 1 then
				vim.env.CC = "gcc"
			elseif vim.fn.executable("clang") == 1 then
				vim.env.CC = "clang"
			end
		end

		require("nvim-treesitter").setup(opts)
		-- jsonc parser is flaky on Windows; reuse json for jsonc buffers.
		vim.treesitter.language.register("json", "jsonc")

		-- nvim-treesitter `main`: highlight/indent are NOT enabled by setup opts —
		-- must call vim.treesitter.start() (see upstream README). Without it,
		-- python.vim @Spell marks all strings → false spell in SQL migrations.
		vim.api.nvim_create_autocmd("FileType", {
			group = vim.api.nvim_create_augroup("TreesitterStart", { clear = true }),
			callback = function(ev)
				local ok = pcall(vim.treesitter.start, ev.buf)
				if ok then
					vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
				end
			end,
		})

		require("nvim-treesitter").install({
			"comment",
			"bash",
			"c",
			"cpp",
			"dockerfile",
			"git_config",
			"git_rebase",
			"gitattributes",
			"gitcommit",
			"gitignore",
			"go",
			"gdscript",
			"javascript",
			"json",
			"lua",
			"make",
			"markdown",
			"markdown_inline",
			"python",
			"query",
			"regex",
			"rust",
			"toml",
			"tsx",
			"typescript",
			"vim",
			"vue",
			"vimdoc",
			"yaml",
			"zig",
		}, is_windows and { max_jobs = 1 } or nil)
	end,
	-- config = function()
	--     -- Enable treesitter folding
	--     vim.wo.foldexpr = 'v:lua.vim.treesitter.foldexpr()'
	--     require("nvim-treesitter").setup({
	--         -- Add languages to be installed here that you want installed for treesitter
	--         ensure_installed = {
	--         },
	--         incremental_selection = {
	--             enable = true,
	--             keymaps = {
	--                 init_selection = "<c-space>",
	--                 node_incremental = "<c-space>",
	--                 scope_incremental = "<c-s>",
	--                 node_decremental = "<M-space>",
	--             },
	--         },
	--         -- Select, move, and swap code structures
	--         textobjects = {
	--             -- Selection in operator-pending or visual mode (v, d, y, etc.):
	--             select = {
	--                 enable = true,
	--                 lookahead = true, -- Automatically jump forward to textobj, similar to targets.vim
	--                 keymaps = {
	--                     -- You can use the capture groups defined in textobjects.scm
	--                     ["aa"] = "@parameter.outer", -- select a parameter (including commas, etc.)
	--                     ["ia"] = "@parameter.inner", -- select inside a parameter
	--                     ["af"] = "@function.outer", -- select entire function (definition + body)
	--                     ["if"] = "@function.inner",
	--                     ["ac"] = "@class.outer",
	--                     -- You can optionally set descriptions to the mappings (used in the desc parameter of
	--                     -- nvim_buf_set_keymap) which plugins like which-key display
	--                     ["ic"] = {
	--                         query = "@class.inner",
	--                         desc = "Select inner part of a class region",
	--                     },
	--                     -- You can also use captures from other query groups like `locals.scm`
	--                     ["as"] = {
	--                         query = "@local.scope",
	--                         query_group = "locals",
	--                         desc = "Select language scope",
	--                     },
	--                     -- Fence blocks
	--                     ["iq"] = "@code_fence.content",
	--                     ["aq"] = "@code_fence.outer",
	--                 },
	--             },
	--             move = {
	--                 enable = true,
	--                 set_jumps = true, -- whether to set jumps in the jumplist
	--                 goto_next_start = {
	--                     ["]m"] = "@function.outer",
	--                     ["]]"] = "@class.outer",
	--                 },
	--                 goto_next_end = {
	--                     ["]M"] = "@function.outer",
	--                     ["]["] = "@class.outer",
	--                 },
	--                 goto_previous_start = {
	--                     ["[m"] = "@function.outer",
	--                     ["[["] = "@class.outer",
	--                 },
	--                 goto_previous_end = {
	--                     ["[M"] = "@function.outer",
	--                     ["[]"] = "@class.outer",
	--                 },
	--             },
	--             swap = {
	--                 enable = true,
	--                 swap_next = {
	--                     ["<leader>a"] = "@parameter.inner",
	--                 },
	--                 swap_previous = {
	--                     ["<leader>A"] = "@parameter.inner",
	--                 },
	--             },
	--         },
	--     })
	-- end,
}

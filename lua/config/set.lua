-- Mason node LSPs (vtsls, vue_ls, …) use `#!/usr/bin/env node` — need node on PATH
-- when nvim is started without nvm (GUI, some launchers).
do
	if vim.fn.executable("node") ~= 1 then
		local nvm = vim.fn.expand("~/.nvm")
		local bin ---@type string|nil
		local alias = vim.fs.joinpath(nvm, "alias", "default")
		if vim.uv.fs_stat(alias) then
			local ver = vim.trim(vim.fn.readfile(alias)[1] or "")
			if ver ~= "" then
				local matches = vim.fn.glob(nvm .. "/versions/node/v" .. ver .. "*/bin", false, true)
				bin = matches[#matches]
			end
		end
		if not bin then
			local all = vim.fn.glob(nvm .. "/versions/node/*/bin", false, true)
			bin = all[#all]
		end
		if bin and vim.fn.executable(bin .. "/node") == 1 then
			vim.env.PATH = bin .. ":" .. (vim.env.PATH or "")
		end
	end
end

-- LSP log: no built-in rotation; default WARN fills with server noise (basedpyright…).
-- Keep ERROR+ only; truncate if oversized (nvim warns only at ~1GB).
do
	vim.lsp.log.set_level(vim.log.levels.ERROR)
	local path = vim.lsp.log.get_filename()
	local st = vim.uv.fs_stat(path)
	local max_bytes = 5 * 1024 * 1024 -- 5 MiB
	if st and st.size > max_bytes then
		vim.fn.writefile({}, path)
	end
end

vim.opt.colorcolumn = "80"
vim.opt.textwidth = 0
vim.opt.termguicolors = true
if require("config.platform").is_windows then
    vim.opt.guifont = "IosevkaTerm Nerd Font:h12"
end

vim.opt.nu = true
vim.opt.relativenumber = true

vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4
vim.opt.expandtab = true
vim.opt.formatoptions:remove({ "t" })

vim.opt.showmode = false
vim.opt.cmdheight = 0
vim.opt.smartindent = true

-- Wrapping
vim.opt.breakindentopt = { "shift:0" }
vim.opt.showbreak = "↳ "

vim.opt.backup = false
vim.opt.undofile = true
vim.opt.swapfile = false

-- Восстановленная terminal-панель Sidekick не может привязаться к старому UI-сеансу.
vim.opt.sessionoptions:remove("terminal")

-- Enable local configuration
vim.opt.exrc = true

-- Case-insensitive searching UNLESS \C or capital in search
vim.opt.ignorecase = true
vim.opt.smartcase = true

-- Preview substitutions live and higlight only when searching
vim.opt.inccommand = "split"
vim.opt.hlsearch = false
vim.opt.incsearch = true

vim.opt.scrolloff = 10
vim.opt.sidescrolloff = 4
vim.opt.signcolumn = "yes"
vim.opt.isfname:append("@-@")

-- Show return characters
vim.wo.list = true
vim.wo.listchars = "tab:>-,extends:>,precedes:<,nbsp:␣"

-- Configure how new splits should be opened
vim.opt.splitright = true

-- Custom highlighting in diff mode
vim.opt.diffopt:append({ "algorithm:histogram", "linematch:50" })

-- Open diff in vertical split
vim.opt.diffopt:append({ "vertical" })

-- Enable syntax highlight in code blocks
vim.g.markdown_fenced_languages = {
    "asm",
    "pascal",
    "perl",
    "lisp",
    "python",
    "cpp",
    "py=python",
    "javascript",
    "php",
    "java",
    "rust",
    "php",
    "sql",
    "rb=ruby",
    "ruby",
    "go",
    "lua",
    "bash=sh",
    "java",
    "javascript",
    "js=javascript",
    "json=javascript",
    "tsx=typescript",
    "ts=typescript",
    "vue",
    "gdscript",
    "typescript",
    "html",
    "css",
    "scss",
    "yaml",
    "toml",
    "tex",
    "nix",
    "nginx",
}

-- Use treesitter folding
vim.opt.foldmethod = "expr"
vim.opt.foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.opt.foldlevelstart = 99

-- Enable markdown folding (can be slow!)
vim.g.markdown_folding = 1

-- Set window title to the current base directory
vim.opt.title = true
vim.opt.titlestring = "%{expand('%:p:h:t')}"

-- Netrw settings
vim.g.nerw_keepdir = 0 --  avoid the move files error.
vim.g.netrw_browse_split = 0
vim.g.netrw_winsize = 25
if not require("config.platform").is_windows then
    vim.g.netrw_localcopydircmd = "cp -r" -- fix netrw recursive dir copy
end

-- osc52 Clipboard
vim.g.clipboard = {
  name = "osc52",
  copy = {
    ["+"] = require("vim.ui.clipboard.osc52").copy("+"),
    ["*"] = require("vim.ui.clipboard.osc52").copy("*"),
  },
  paste = {
    ["+"] = function() return {} end,
    ["*"] = function() return {} end,
  },
}

-- Steady cursor in :terminal / Snacks (default t-mode blinks)
vim.opt.guicursor:append("t:blinkon0")

-- Cursorline highlighting control
--  Only have it on in the active buffer
vim.opt.cursorline = true -- Highlight the current line
local group = vim.api.nvim_create_augroup("CursorLineControl", { clear = true })
local set_cursorline = function(event, value, pattern)
    vim.api.nvim_create_autocmd(event, {
        group = group,
        pattern = pattern,
        callback = function()
            vim.opt_local.cursorline = value
        end,
    })
end
set_cursorline("WinLeave", false)
set_cursorline("WinEnter", true)
set_cursorline("FileType", false, "TelescopePrompt")

-- Hide line numbers and signs for specific files
vim.api.nvim_create_autocmd("VimEnter", {
    pattern = { "QuickNote.md", "keyboard_shortcut.md", "TODO.md" },
    callback = function()
        -- Hide line numbers and signs
        vim.opt.number = false
        vim.opt.relativenumber = false
        vim.opt.statuscolumn = ""
        vim.opt.wrap = false
    end,
})

-- Enable autoread and set up checking triggers
vim.o.autoread = true
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter" }, {
    command = "if mode() != 'c' | checktime | endif",
    pattern = "*",
})

-- Remember cursor position
local lastplace = vim.api.nvim_create_augroup("LastPlace", {})
vim.api.nvim_clear_autocmds({ group = lastplace })
vim.api.nvim_create_autocmd("BufReadPost", {
    group = lastplace,
    pattern = { "*" },
    desc = "remember last cursor place",
    callback = function()
        local mark = vim.api.nvim_buf_get_mark(0, '"')
        local lcount = vim.api.nvim_buf_line_count(0)
        if mark[1] > 0 and mark[1] <= lcount then
            pcall(vim.api.nvim_win_set_cursor, 0, mark)
        end
    end,
})

-- make Neovim’s jobs use a login+interactive Zsh
local zsh = vim.fn.exepath("zsh")
if zsh ~= "" and not require("config.platform").is_windows then
    vim.opt.shell = zsh
    vim.opt.shellcmdflag = "-lic"
end

-- Fix file types
vim.filetype.add({
  extension = {
    sh = "sh",
    bash = "sh",
  },
  -- ansiblels expects yaml.ansible (must be a known filetype for :checkhealth vim.lsp)
  pattern = {
    [".*/playbooks/.*%.ya?ml"] = "yaml.ansible",
    [".*/roles/.*/tasks/.*%.ya?ml"] = "yaml.ansible",
    [".*/roles/.*/handlers/.*%.ya?ml"] = "yaml.ansible",
    [".*/roles/.*/meta/.*%.ya?ml"] = "yaml.ansible",
    [".*/roles/.*/defaults/.*%.ya?ml"] = "yaml.ansible",
    [".*/roles/.*/vars/.*%.ya?ml"] = "yaml.ansible",
    [".*/group_vars/.*"] = "yaml.ansible",
    [".*/host_vars/.*"] = "yaml.ansible",
    [".*/inventory/.*%.ya?ml"] = "yaml.ansible",
  },
})
vim.treesitter.language.register("yaml", "yaml.ansible")

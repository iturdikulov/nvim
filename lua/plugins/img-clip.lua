return {
	"HakonHarnes/img-clip.nvim",
	event = "VeryLazy",
	opts = {
		default = {
			-- Obsidian wiki convention: images live under img/
			dir_path = "img",
			relative_to_current_file = true,
			prompt_for_file_name = true,
			show_dir_path_in_prompt = true,
			file_name = "%Y-%m-%d-%H-%M-%S",
			extension = "png",
			use_absolute_path = false,
			-- Ghostty/tmux TermResponse and short file-path pastes hit vim.paste on
			-- buffer switch; img-clip treats them as images and warns every time
			-- (upstream also fails to honor util.verbose=false in that path).
			drag_and_drop = { enabled = false },
		},
		filetypes = {
			markdown = {
				url_encode_path = true,
				template = "![$CURSOR]($FILE_PATH)",
				download_images = false,
			},
		},
	},
	keys = {
		{
			"<leader>pi",
			"<cmd>PasteImage<cr>",
			desc = "Paste image from clipboard",
		},
		{
			"<C-S-i>",
			"<cmd>PasteImage<cr>",
			mode = { "n", "i" },
			desc = "Paste image from clipboard",
		},
	},
}

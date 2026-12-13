local M = {}

--- Open a file. Provided for integration purposes.
--- Helps open files from developer extensions.
---@param filename string
---@param line integer
---@param column integer
function M.open_file(filename, line, column)
	-- Open the file in the current window
  vim.cmd('edit ' .. vim.fn.fnameescape(filename))

	-- Set the cursor (line is 1-indexed, column is 0-indexed in API)
	if line and column then
		vim.api.nvim_win_set_cursor(0, { line, column - 1 })
	end
end

--- Проверяет, что в терминальном буфере запущен lazygit.
---@param buf integer
---@return boolean
local function is_lazygit_term(buf)
	if vim.bo[buf].buftype ~= "terminal" then
		return false
	end
	if (vim.b[buf].term_title or ""):lower():find("lazygit", 1, true) then
		return true
	end
	local job = vim.b[buf].terminal_job_id
	if not job then
		return false
	end
	local ok, comm = pcall(function()
		return vim.fn.readfile("/proc/" .. vim.fn.jobpid(job) .. "/comm")[1]
	end)
	return ok and type(comm) == "string" and comm:lower():find("lazygit", 1, true) ~= nil
end

--- Открыть файл из lazygit в текущей вкладке.
--- Пресет lazygit `nvim-remote` делает `--remote-tab`, то есть плодит вкладки;
--- `os.edit`/`os.editAtLine` в ~/.config/lazygit/config.yml вызывают эту функцию.
---@param path string абсолютный путь (lazygit подставляет абсолютные пути)
---@param line? integer 1-based строка; nil/0 — не переходить
function M.lazygit_open(path, line)
	-- Просим lazygit выйти самостоятельно: `q` в stdin — это код выхода 0.
	-- Убивать процесс нельзя — snacks на TermClose покажет
	-- "Terminal exited with code -1", терминальный буфер останется висеть.
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if is_lazygit_term(buf) then
			local job = vim.b[buf].terminal_job_id
			if job then
				pcall(vim.api.nvim_chan_send, job, "q")
			end
		end
	end

	-- Целимся прямо в окно, которое было активным до lazygit (иначе `:edit`
	-- уедет в терминальный буфер float-окна, который ещё не закрылся).
	local prev = vim.fn.win_getid(vim.fn.winnr("#"))
	local target = (prev ~= 0 and vim.api.nvim_win_is_valid(prev)) and prev or vim.api.nvim_get_current_win()

	vim.api.nvim_win_call(target, function()
		-- hidden: не блокировать `:edit` несохранённым буфером (в nvim 0.12 и так on)
		local hidden = vim.o.hidden
		vim.o.hidden = true
		local ok, err = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(path))
		vim.o.hidden = hidden
		if not ok then
			vim.notify("lazygit_open: " .. err, vim.log.levels.ERROR)
			return
		end
		if line and line > 0 then
			pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 })
		end
	end)

	-- фокус — в окно с файлом, а не во float, который закрывается
	if vim.api.nvim_win_is_valid(target) then
		pcall(vim.api.nvim_set_current_win, target)
	end
end

--- Real path relative to cwd. Diffview buffers use `diffview://…` names;
--- resolve via the current view's file entry instead.
---@param bufnr? integer
---@return string?
function M.buffer_relpath(bufnr)
  bufnr = bufnr or 0
  local name = vim.api.nvim_buf_get_name(bufnr)

  local function relativize(abs_or_rel)
    if not abs_or_rel or abs_or_rel == "" or abs_or_rel == "null" then
      return nil
    end
    local abs = vim.fs.abspath(abs_or_rel)
    local rel = vim.fs.relpath(vim.fn.getcwd(), abs)
    if rel and rel ~= "" and rel ~= "." then
      return rel
    end
    return abs_or_rel
  end

  local is_diffview = name:match("^diffview://")
    or vim.bo[bufnr].filetype:match("^Diffview")
  if is_diffview then
    local ok, lib = pcall(require, "diffview.lib")
    if ok then
      local view = lib.get_current_view()
      local file = view
        and (
          (view.infer_cur_file and view:infer_cur_file())
          or (view.cur_file and view:cur_file())
        )
      if file then
        return relativize(file.absolute_path or file.path)
      end
    end
    return nil
  end

  if name == "" then
    return nil
  end
  return relativize(name) or vim.fn.fnamemodify(name, ":.")
end

return M

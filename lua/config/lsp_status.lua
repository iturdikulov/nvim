--- Индикатор «LSP attach» в statusline (без поллинга inlay hints).
local M = {}

local pending = 0
---@type table<number, { started_at: integer, saw_progress: boolean, timer?: uv.uv_timer_t }>
local watches = {}
---@type table<number, integer>
local progress_tokens = {}
local setup_done = false
local redraw_scheduled = false

--- Keep status visible briefly after attach if the server never sends progress.
local IDLE_READY_MS = 800
local HARD_TIMEOUT_MS = 15000

local function schedule_redraw()
	if redraw_scheduled then
		return
	end
	redraw_scheduled = true
	vim.schedule(function()
		redraw_scheduled = false
		pcall(vim.cmd.redrawstatus)
	end)
end

local function sync_global()
	vim.g.lsp_attach_status = pending > 0 or nil
	schedule_redraw()
end

function M.inc()
	pending = pending + 1
	sync_global()
end

function M.dec()
	if pending > 0 then
		pending = pending - 1
	end
	sync_global()
end

---@param client vim.lsp.Client
local function should_track(client)
	return client.name ~= "null-ls" and client.name ~= "copilot"
end

---@param watch { timer?: uv.uv_timer_t }
local function stop_timer(watch)
	if not watch.timer then
		return
	end
	pcall(function()
		watch.timer:stop()
		watch.timer:close()
	end)
	watch.timer = nil
end

---@param client_id integer
local function finish_watch(client_id)
	local watch = watches[client_id]
	if not watch then
		return
	end
	stop_timer(watch)
	watches[client_id] = nil
	progress_tokens[client_id] = nil
	M.dec()
end

---@param client_id integer
local function try_finish(client_id)
	local watch = watches[client_id]
	if not watch then
		return
	end
	if (progress_tokens[client_id] or 0) > 0 then
		return
	end
	local elapsed = vim.uv.now() - watch.started_at
	-- After progress completed, or idle grace if server sent none.
	if watch.saw_progress or elapsed >= IDLE_READY_MS or elapsed >= HARD_TIMEOUT_MS then
		finish_watch(client_id)
	end
end

---@param client vim.lsp.Client
local function watch_client_ready(client)
	local client_id = client.id
	if watches[client_id] then
		return
	end
	M.inc()
	local watch = {
		started_at = vim.uv.now(),
		saw_progress = false,
	}
	watches[client_id] = watch

	local timer = vim.uv.new_timer()
	watch.timer = timer
	-- Light tick: no LSP requests, only timeouts.
	timer:start(IDLE_READY_MS, 500, function()
		vim.schedule(function()
			if not watches[client_id] then
				return
			end
			local elapsed = vim.uv.now() - watch.started_at
			if elapsed >= HARD_TIMEOUT_MS then
				finish_watch(client_id)
				return
			end
			try_finish(client_id)
		end)
	end)
end

function M.setup()
	if setup_done then
		return
	end
	setup_done = true

	local group = vim.api.nvim_create_augroup("LspAttachStatus", { clear = true })

	vim.api.nvim_create_autocmd("LspAttach", {
		group = group,
		callback = function(ev)
			local client = vim.lsp.get_client_by_id(ev.data.client_id)
			if not client or not should_track(client) then
				return
			end
			watch_client_ready(client)
		end,
	})

	vim.api.nvim_create_autocmd("LspProgress", {
		group = group,
		callback = function(ev)
			local client = vim.lsp.get_client_by_id(ev.data.client_id)
			if not client or not should_track(client) then
				return
			end

			local client_id = ev.data.client_id
			local kind = ev.match

			if kind == "begin" then
				progress_tokens[client_id] = (progress_tokens[client_id] or 0) + 1
				local watch = watches[client_id]
				if watch then
					watch.saw_progress = true
				elseif should_track(client) then
					-- Progress before our LspAttach watch (rare) — start tracking.
					watch_client_ready(client)
					local w = watches[client_id]
					if w then
						w.saw_progress = true
					end
				end
			elseif kind == "end" then
				progress_tokens[client_id] = math.max(0, (progress_tokens[client_id] or 0) - 1)
				try_finish(client_id)
			end
		end,
	})

	vim.api.nvim_create_autocmd("LspDetach", {
		group = group,
		callback = function(ev)
			if watches[ev.data.client_id] then
				finish_watch(ev.data.client_id)
			end
		end,
	})
end

return M

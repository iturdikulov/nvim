--- One-shot per nvim session: if cwd is packages/<name>, sync that package's
--- stale env (only if .venv / node_modules already exist).
--- Auto-sync at most once per 2 days per package/kind.
--- Notifies when Dockerfile is missing or runtime version cannot be resolved.
local M = {}

local ran = false
local PY_INIT = vim.fn.expand("~/az/scripts/agent-sandbox/host/py-init")
local NODE_INIT = vim.fn.expand("~/az/scripts/agent-sandbox/host/node-init")
local RUNTIME_VER = vim.fn.expand("~/az/scripts/agent-sandbox/host/package-runtime-ver")
local CACHE_DIR = vim.fs.joinpath(vim.fn.stdpath("cache"), "az-env")
local MIN_SYNC_SEC = 2 * 24 * 60 * 60

---@param path string
---@return number
local function mtime(path)
	local st = vim.uv.fs_stat(path)
	return st and st.mtime.sec or 0
end

---@param paths string[]
---@return number
local function max_mtime(paths)
	local best = 0
	for _, p in ipairs(paths) do
		local t = mtime(p)
		if t > best then
			best = t
		end
	end
	return best
end

---@param path string
---@return string
local function read_first_line(path)
	if not vim.uv.fs_stat(path) then
		return ""
	end
	local lines = vim.fn.readfile(path)
	return vim.trim(lines[1] or "")
end

--- desired "3.9" matches pin "3.9" or "3.9.21"
---@param pin string
---@param desired string
---@return boolean
local function version_matches(pin, desired)
	if pin == "" or desired == "" then
		return true
	end
	if pin == desired then
		return true
	end
	return vim.startswith(pin, desired .. ".")
end

---@param kind "python"|"node"
---@param pkg_dir string
---@param on_done fun(r: { ver: string|nil, code: integer, err: string })
local function resolve_runtime_async(kind, pkg_dir, on_done)
	if vim.fn.executable(RUNTIME_VER) ~= 1 then
		on_done({ ver = nil, code = 1, err = "package-runtime-ver missing" })
		return
	end
	vim.system({ RUNTIME_VER, kind, pkg_dir }, { text = true }, function(obj)
		vim.schedule(function()
			local ver = vim.trim(obj.stdout or "")
			on_done({
				ver = ver ~= "" and ver or nil,
				code = obj.code or 1,
				err = vim.trim(obj.stderr or ""),
			})
		end)
	end)
end

---@param name string
---@param kind "python"|"node"
---@param r { ver: string|nil, code: integer, err: string }
---@return boolean ok — true if version resolved
local function notify_resolve_failure(name, kind, r)
	if r.code == 0 and r.ver then
		return true
	end
	local msg
	if r.code == 2 then
		msg = ("az-env: %s — no Dockerfile/compose image (cannot resolve %s)"):format(name, kind)
	elseif r.code == 3 then
		msg = ("az-env: %s — cannot parse %s version from Dockerfile/compose"):format(name, kind)
	else
		msg = ("az-env: %s — %s version unresolved"):format(name, kind)
		if r.err ~= "" then
			msg = msg .. "\n" .. r.err
		end
	end
	vim.notify(msg, vim.log.levels.WARN, { title = "az-env" })
	return false
end

---@param pkg_dir string
---@param workspace string
---@param desired_ver string
---@return boolean
local function python_env_stale(pkg_dir, workspace, desired_ver)
	if vim.fn.isdirectory(vim.fs.joinpath(pkg_dir, ".venv")) ~= 1 then
		return false
	end
	local pin = read_first_line(vim.fs.joinpath(pkg_dir, ".python-version"))
	if not version_matches(pin, desired_ver) then
		return true
	end
	local env_t = max_mtime({
		vim.fs.joinpath(pkg_dir, ".venv", "pyvenv.cfg"),
		vim.fs.joinpath(pkg_dir, ".venv", "CACHEDIR.TAG"),
		vim.fs.joinpath(pkg_dir, ".venv"),
	})
	local lock_t = max_mtime({
		vim.fs.joinpath(pkg_dir, "requirements.txt"),
		vim.fs.joinpath(pkg_dir, "uv.lock"),
		vim.fs.joinpath(pkg_dir, "pyproject.toml"),
		vim.fs.joinpath(pkg_dir, "Dockerfile"),
		vim.fs.joinpath(workspace, ".agents", ".az-runtime-versions"),
	})
	return lock_t > 0 and lock_t > env_t
end

---@param pkg_dir string
---@param workspace string
---@param _desired_ver string
---@return boolean
local function node_env_stale(pkg_dir, workspace, _desired_ver)
	if vim.fn.isdirectory(vim.fs.joinpath(pkg_dir, "node_modules")) ~= 1 then
		return false
	end
	-- No .nvmrc pin — stale only when lock/Dockerfile newer than node_modules.
	local env_t = mtime(vim.fs.joinpath(pkg_dir, "node_modules"))
	local lock_t = max_mtime({
		vim.fs.joinpath(pkg_dir, "yarn.lock"),
		vim.fs.joinpath(pkg_dir, "package-lock.json"),
		vim.fs.joinpath(pkg_dir, "pnpm-lock.yaml"),
		vim.fs.joinpath(pkg_dir, "package.json"),
		vim.fs.joinpath(pkg_dir, "Dockerfile"),
		vim.fs.joinpath(workspace, ".agents", ".az-runtime-versions"),
	})
	return lock_t > 0 and lock_t > env_t
end

---@param name string
---@param kind "python"|"node"
---@return string
local function stamp_path(name, kind)
	return vim.fs.joinpath(CACHE_DIR, name .. "." .. kind)
end

---@param name string
---@param kind "python"|"node"
---@return boolean
local function recently_synced(name, kind)
	local t = mtime(stamp_path(name, kind))
	if t == 0 then
		return false
	end
	return (os.time() - t) < MIN_SYNC_SEC
end

---@param name string
---@param kind "python"|"node"
local function mark_synced(name, kind)
	vim.fn.mkdir(CACHE_DIR, "p")
	vim.fn.writefile({ tostring(os.time()) }, stamp_path(name, kind))
end

---@type { cmd: string[], label: string, name: string, kind: "python"|"node" }[]
local queue = {}
local busy = false

local function pump()
	if busy or #queue == 0 then
		return
	end
	busy = true
	local job = table.remove(queue, 1)
	-- Quiet on success — notify only on failure.
	vim.system(job.cmd, { text = true }, function(obj)
		vim.schedule(function()
			if obj.code == 0 then
				mark_synced(job.name, job.kind)
			else
				local err = vim.trim((obj.stderr or "") .. "\n" .. (obj.stdout or ""))
				if #err > 300 then
					err = err:sub(1, 297) .. "..."
				end
				vim.notify(
					("az-env: %s failed\n%s"):format(job.label, err),
					vim.log.levels.ERROR,
					{ title = "az-env" }
				)
			end
			busy = false
			pump()
		end)
	end)
end

---@param cmd string[]
---@param label string
---@param name string
---@param kind "python"|"node"
local function enqueue(cmd, label, name, kind)
	queue[#queue + 1] = { cmd = cmd, label = label, name = name, kind = kind }
	pump()
end

function M.sync_stale_once()
	if ran or vim.g.az_env_disable then
		return
	end
	ran = true

	local az = require("config.az_workspace")
	local cwd = vim.fs.normalize(vim.fn.getcwd())
	local workspace = az.find_workspace_from_dir(cwd)
	if not workspace then
		return
	end

	if vim.fn.executable(PY_INIT) ~= 1 or vim.fn.executable(NODE_INIT) ~= 1 then
		return
	end

	local name = az.package_name(cwd)
	if not name then
		return
	end

	local pkg_dir = vim.fs.joinpath(workspace, "packages", name)
	if vim.fn.isdirectory(pkg_dir) ~= 1 then
		return
	end

	local has_py = vim.fn.isdirectory(vim.fs.joinpath(pkg_dir, ".venv")) == 1
	local has_node = vim.fn.isdirectory(vim.fs.joinpath(pkg_dir, "node_modules")) == 1

	if has_py then
		resolve_runtime_async("python", pkg_dir, function(r)
			if
				notify_resolve_failure(name, "python", r)
				and not recently_synced(name, "python")
				and python_env_stale(pkg_dir, workspace, r.ver)
			then
				enqueue({ PY_INIT, r.ver, name }, name .. " (py)", name, "python")
			end
		end)
	end

	if has_node then
		resolve_runtime_async("node", pkg_dir, function(r)
			if
				notify_resolve_failure(name, "node", r)
				and not recently_synced(name, "node")
				and node_env_stale(pkg_dir, workspace, r.ver)
			then
				enqueue({ "bash", NODE_INIT, r.ver, name }, name .. " (node)", name, "node")
			end
		end)
	end
end

function M.setup()
	vim.api.nvim_create_autocmd("VimEnter", {
		group = vim.api.nvim_create_augroup("AzEnvSyncOnce", { clear = true }),
		once = true,
		callback = function()
			-- after UI / cwd settled
			vim.defer_fn(M.sync_stale_once, 500)
		end,
	})
end

return M

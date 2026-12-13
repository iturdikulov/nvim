-- Тонкая обёртка над публичным API sidekick.cli (toggle / send).
-- В ~/az: кто первый открыл (pi/claude/codex/cursor) — тот шарится между nvim-вкладками.
-- Дефолт без запомненного/живого агента — pi (cursor provider).
local M = {}

local DEFAULT_AGENT = "pi"

local AGENTS = {
  { name = "pi", label = "Pi" },
  { name = "claude", label = "Claude Code" },
  { name = "codex", label = "Codex" },
  { name = "cursor", label = "Cursor Agent" },
}

local function agent_by_name(name)
  for _, a in ipairs(AGENTS) do
    if a.name == name then
      return a
    end
  end
end

local function state_file()
  return vim.fn.stdpath("state") .. "/sidekick-agent"
end

local function slot_name(agent_name, n)
  return ("%s_%d"):format(agent_name, n)
end

--- cwd для sid: в monorepo — корень (как share_agent_across_az_tabs в plugins/sidekick).
local function agent_cwd()
  local cwd = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.getcwd(), ":p"))
  local ok, az = pcall(require, "config.az_workspace")
  if ok then
    local root = az.find_workspace_from_dir(cwd)
    if root then
      return vim.fs.normalize(root)
    end
  end
  return cwd
end

--- Уже запущенный *_1 в tmux для этого cwd (sidekick sid = "tool " .. sha256(cwd):sub(1, 16-#tool)).
local function live_shared_agent()
  if vim.fn.executable("tmux") ~= 1 then
    return nil
  end
  local full = vim.fn.sha256(agent_cwd())
  local lines = vim.fn.systemlist({ "tmux", "list-sessions", "-F", "#{session_name}" })
  if vim.v.shell_error ~= 0 then
    return nil
  end
  for _, line in ipairs(lines) do
    local tool, hash = line:match("^(.-) (%w+)$")
    local base = tool and tool:match("^(.-)_1$")
    local agent = base and agent_by_name(base)
    if agent and hash then
      local n = 16 - #tool
      if n > 0 and #hash == n and full:sub(1, n) == hash then
        return agent
      end
    end
  end
  return nil
end

local function ensure_slot(agent_name, n)
  local name = slot_name(agent_name, n)
  local tools = require("sidekick.config").cli.tools
  if tools[name] then
    return name
  end
  local base = tools[slot_name(agent_name, 1)]
  if base then
    tools[name] = vim.deepcopy(base)
  end
  return name
end

function M.remember(name)
  if not agent_by_name(name) then
    return
  end
  vim.g.sidekick_agent = name
  pcall(vim.fn.writefile, { name }, state_file())
end

--- Приоритет: живая tmux-сессия → vim.g / state-файл.
function M.recall()
  local live = live_shared_agent()
  if live then
    M.remember(live.name)
    return live
  end

  local from_g = agent_by_name(vim.g.sidekick_agent or "")
  if from_g then
    return from_g
  end
  local path = state_file()
  if vim.fn.filereadable(path) == 1 then
    local from_file = agent_by_name(vim.trim(vim.fn.readfile(path)[1] or ""))
    if from_file then
      vim.g.sidekick_agent = from_file.name
      return from_file
    end
  end
  return agent_by_name(DEFAULT_AGENT)
end

local function in_az()
  local cwd = vim.fn.resolve(vim.fn.getcwd())
  local az = vim.fn.resolve(vim.fn.expand("~/az"))
  return cwd == az or vim.startswith(cwd, az .. "/")
end

function M.open(agent, n)
  n = math.max(n or 1, 1)
  M.remember(agent.name)
  local name = ensure_slot(agent.name, n)
  require("sidekick.cli").toggle({ name = name, focus = true })
end

function M.pick(n)
  n = math.max(n or 1, 1)
  -- Если уже кто-то жив в az — не предлагать другой, сразу к нему.
  local live = live_shared_agent()
  if live then
    M.open(live, n)
    return
  end
  vim.ui.select(AGENTS, {
    prompt = "Агент" .. (in_az() and " [песочница az-agent]" or ""),
    format_item = function(a)
      return a.label .. (a.name == vim.g.sidekick_agent and "  (текущий)" or "")
    end,
  }, function(agent)
    if agent then
      M.open(agent, n)
    end
  end)
end

--- Alt-x: живой / запомненный агент → toggle; иначе picker (только если ещё никого нет).
function M.toggle()
  local n = math.max(vim.v.count, 1)
  local agent = M.recall()
  if agent then
    M.open(agent, n)
  else
    M.pick(n)
  end
end

--- Alt-X: смена агента вручную (даже если уже кто-то выбран).
function M.pick_only()
  local n = math.max(vim.v.count, 1)
  vim.ui.select(AGENTS, {
    prompt = "Агент" .. (in_az() and " [песочница az-agent]" or ""),
    format_item = function(a)
      return a.label .. (a.name == vim.g.sidekick_agent and "  (текущий)" or "")
    end,
  }, function(agent)
    if agent then
      M.open(agent, n)
    end
  end)
end

function M.send_location()
  local path = vim.fs.normalize(vim.fn.expand("%:p"))
  if not path or path == "" then
    vim.notify("No file path", vim.log.levels.WARN)
    return
  end

  local text
  local mode = vim.fn.mode()
  if mode == "v" or mode == "V" or mode == "\22" then
    local srow, erow = vim.fn.line("v"), vim.fn.line(".")
    if srow > erow then
      srow, erow = erow, srow
    end
    text = srow == erow and ("@%s:%d"):format(path, srow)
      or ("@%s:%d-%d"):format(path, srow, erow)
  else
    text = ("@%s:%d"):format(path, vim.fn.line("."))
  end

  local opts = { msg = text, focus = true }
  local agent = M.recall()
  if agent then
    opts.name = slot_name(agent.name, 1)
  end
  require("sidekick.cli").send(opts)
end

return M

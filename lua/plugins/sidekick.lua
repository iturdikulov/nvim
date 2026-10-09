-- Агенты для <M-x>: name — префикс tool/tmux-сессии (cursor_1 — как раньше), base — sk/cli/<base>.lua
local AGENTS = {
  { name = "claude", bin = "claude", label = "Claude Code" },
  { name = "codex", bin = "codex", label = "Codex" },
  { name = "cursor", bin = "cursor-agent", label = "Cursor Agent" },
}
local MAX_SLOTS = 10
-- Диспетчер из ~/az: в ~/az — песочница az-agent, иначе обычный запуск (как zsh-обёртки)
local DISPATCHER = vim.fn.expand("~/az/scripts/agent-sandbox/az-agent")

local function agent_by_name(name)
  for _, a in ipairs(AGENTS) do
    if a.name == name then
      return a
    end
  end
end

local function base_config(name)
  local f = vim.api.nvim_get_runtime_file("sk/cli/" .. name .. ".lua", false)[1]
  local ok, ret = pcall(dofile, f or "")
  return ok and type(ret) == "table" and ret or {}
end

local function make_tool(agent)
  -- Берём дефолты sidekick (format, resume, continue), но без is_proc: иначе tmux discovery
  -- схлопывает несколько сессий одного агента в один tool.
  local tool = vim.deepcopy(base_config(agent.name))
  tool.is_proc = nil
  if vim.fn.executable(DISPATCHER) == 1 then
    tool.cmd = { DISPATCHER, agent.bin }
  else
    tool.cmd = { agent.bin }
  end
  return tool
end

---@param agent table
---@param n integer
local function ensure_slot(agent, n)
  local name = ("%s_%d"):format(agent.name, n)
  local tools = require("sidekick.config").cli.tools
  if not tools[name] then
    tools[name] = make_tool(agent)
  end
  return name
end

--- Re-register <agent>_N tools for tmux sessions that survived a Neovim restart
--- (sid = "<tool> <sha256(cwd)[:16-#tool]>"). Windows are not opened here.
local function reconnect_sessions()
  if vim.fn.executable("tmux") ~= 1 then
    return
  end
  local ok_session, Session = pcall(require, "sidekick.cli.session")
  local ok_config, Config = pcall(require, "sidekick.config")
  if not (ok_session and ok_config) then
    return
  end

  local lines = vim.fn.systemlist({ "tmux", "list-sessions", "-F", "#{session_name}" })
  if vim.v.shell_error ~= 0 then
    return
  end

  local full_hash = vim.fn.sha256(Session.cwd())
  Config.cli.tools = Config.cli.tools or {}
  for _, line in ipairs(lines) do
    local tool_name, hash = line:match("^(.-) (%w+)$")
    local agent = tool_name and agent_by_name(tool_name:match("^(.-)_%d+$") or "")
    if agent and hash and not Config.cli.tools[tool_name] then
      local expected_len = 16 - #tool_name
      if expected_len > 0 and #hash == expected_len and full_hash:sub(1, expected_len) == hash then
        Config.cli.tools[tool_name] = make_tool(agent)
      end
    end
  end
end

local function in_az()
  local cwd = vim.fn.resolve(vim.fn.getcwd())
  local az = vim.fn.resolve(vim.fn.expand("~/az"))
  return cwd == az or vim.startswith(cwd, az .. "/")
end

local function open_slot(agent, n)
  if n > MAX_SLOTS then
    vim.notify(("Sidekick: max %d sessions"):format(MAX_SLOTS), vim.log.levels.WARN)
    return
  end
  vim.g.sidekick_agent = agent.name
  require("sidekick.cli").toggle({ name = ensure_slot(agent, n), focus = true })
end

--- Выбор агента; count сохраняется для слота.
local function pick_agent(n)
  local where = in_az() and " [песочница az-agent]" or ""
  vim.ui.select(AGENTS, {
    prompt = "Агент" .. where,
    format_item = function(a)
      return a.label .. (a.name == vim.g.sidekick_agent and "  (текущий)" or "")
    end,
  }, function(agent)
    if agent then
      open_slot(agent, n)
    end
  end)
end

local function toggle_slot()
  local n = math.max(vim.v.count, 1)
  local agent = agent_by_name(vim.g.sidekick_agent or "")
  if agent then
    open_slot(agent, n)
  else
    pick_agent(n)
  end
end

return {
  "folke/sidekick.nvim",
  opts = {
    cli = {
      watch = true,
      win = {
        layout = "right",
        split = { width = 80 },
        keys = {
          -- q в normal mode закрывает панель и мешает в tmux/Codex scrollback.
          hide_n = false,
          -- <C-.> — глобальный Focus Sidekick; дефолтный hide конфликтует.
          hide_ctrl_dot = false,
          -- <C-h> = Ctrl-Backspace в терминале; не уводить в соседнее окно.
          nav_left = false,
          -- Ctrl-Backspace → Ctrl-W в cursor CLI (удалить слово назад).
          -- <C-w> в terminal mode уже занят window-командами Neovim.
          ctrl_backspace = {
            "<C-BS>",
            function(t)
              if t.job then
                vim.api.nvim_chan_send(t.job, "\x17")
              end
            end,
            mode = "t",
            desc = "Delete word backward (send C-w to CLI)",
          },
          ctrl_h_word = {
            "<C-h>",
            function(t)
              if t.job then
                vim.api.nvim_chan_send(t.job, "\x17")
              end
            end,
            mode = "t",
            desc = "Delete word backward (send C-w to CLI)",
          },
        },
      },
      mux = {
        backend = "tmux",
        enabled = true,
        create = "terminal",
      },
    },
  },
  config = function(_, opts)
    require("sidekick").setup(opts)

    -- Дефолты Sidekick объединяются с opts, поэтому ограничиваем список после setup.
    local tools = {}
    for _, agent in ipairs(AGENTS) do
      tools[agent.name .. "_1"] = make_tool(agent)
    end
    require("sidekick.config").cli.tools = tools

    reconnect_sessions()
    vim.api.nvim_create_autocmd("DirChanged", {
      group = vim.api.nvim_create_augroup("sidekick_cursor_reconnect", { clear = true }),
      callback = reconnect_sessions,
    })
  end,
  keys = {
    {
      "<tab>",
      function()
        -- if there is a next edit, jump to it, otherwise apply it if any
        if require("sidekick").nes_jump_or_apply() then
          return -- jumped or applied
        end

        -- if you are using Neovim's native inline completions
        if vim.lsp.inline_completion.get() then
          return
        end

        -- fall back to normal tab
        return "<tab>"
      end,
      mode = { "i", "n" },
      expr = true,
      desc = "Goto/Apply Next Edit Suggestion",
    },
    {
      "<leader>as",
      function()
        require("sidekick.cli").select({ filter = { installed = true } })
      end,
      desc = "Select Sidekick CLI",
    },
    {
      "<leader>ad",
      function()
        require("sidekick.cli").close()
      end,
      desc = "Detach Sidekick CLI",
    },
    {
      "<leader>at",
      function()
        require("sidekick.cli").send({ msg = "{this}" })
      end,
      mode = { "n", "x" },
      desc = "Send current context to Sidekick",
    },
    {
      "<leader>af",
      function()
        require("sidekick.cli").send({ msg = "{file}" })
      end,
      desc = "Send file to Sidekick",
    },
    {
      "<leader>av",
      function()
        require("sidekick.cli").send({ msg = "{selection}" })
      end,
      mode = "x",
      desc = "Send selection to Sidekick",
    },
    {
      "<leader>ap",
      function()
        require("sidekick.cli").prompt()
      end,
      mode = { "n", "x" },
      desc = "Select Sidekick prompt",
    },
    {
      "<C-.>",
      function()
        require("sidekick.cli").focus()
      end,
      mode = { "n", "t", "i", "x" },
      desc = "Focus Sidekick CLI",
    },
    {
      -- langmapper (ru): <C-.> → <C-/>; Ghostty ctrl+KeyPeriod шлёт CSI-u в обеих раскладках.
      "<C-/>",
      function()
        require("sidekick.cli").focus()
      end,
      mode = { "n", "t", "i", "x" },
      desc = "Focus Sidekick CLI",
    },
    {
      "<M-x>",
      toggle_slot,
      mode = { "n", "t" },
      desc = "Toggle Sidekick agent (count = slot 1..10; first time — pick agent)",
    },
    {
      "<M-X>",
      function()
        pick_agent(math.max(vim.v.count, 1))
      end,
      mode = { "n", "t" },
      desc = "Pick Sidekick agent (claude/codex/cursor) and open slot",
    },
  },
}

-- Sidekick: публичный API + свои tools (az-agent dispatcher, слоты _1).
local AGENTS = {
  { name = "pi", bin = "pi" },
  { name = "claude", bin = "claude" },
  { name = "codex", bin = "codex" },
  { name = "cursor", bin = "cursor-agent" },
}
local DISPATCHER = vim.fn.expand("~/az/scripts/agent-sandbox/az-agent")

local function base_config(name)
  local f = vim.api.nvim_get_runtime_file("sk/cli/" .. name .. ".lua", false)[1]
  local ok, ret = pcall(dofile, f or "")
  return ok and type(ret) == "table" and ret or {}
end

local function make_tool(agent)
  -- Дефолты sk/cli/<name>.lua, без is_proc (иначе несколько сессий схлопываются).
  local tool = vim.deepcopy(base_config(agent.name))
  tool.is_proc = nil
  -- pi (fullscreen/alt-screen): tmux history пустой → sidekick dump бесполезен.
  if agent.name == "pi" then
    tool.native_scroll = true
    -- M-o не перехватывать (см. jump_last=false): Ghostty esc:o → Pi previousPrompt.
    tool.keys = { jump_last = false }
  end
  if vim.fn.executable(DISPATCHER) == 1 then
    tool.cmd = { DISPATCHER, agent.bin }
  else
    tool.cmd = { agent.bin }
  end
  return tool
end

local function build_tools()
  local tools = {}
  for _, agent in ipairs(AGENTS) do
    tools[agent.name .. "_1"] = make_tool(agent)
  end
  return tools
end

--- Один agent-процесс на весь ~/az: sid = hash(cwd), а у вкладок разный :tcd пакета.
--- Без этого backend/frontend поднимают разных cursor_1. Единственный monkey-patch.
local function share_agent_across_az_tabs()
  local ok, Session = pcall(require, "sidekick.cli.session")
  if not ok or Session._az_cwd_shared then
    return
  end
  local orig = Session.cwd
  Session.cwd = function(opts)
    local cwd = orig(opts)
    local root = require("config.az_workspace").find_workspace_from_dir(cwd)
    return root and vim.fs.normalize(root) or cwd
  end
  Session._az_cwd_shared = true
end

--- sidekick.ctx() берёт winid из nvim_list_wins() (все tab'ы), а vim.fn.getcwd(winid)
--- без tabnr даёт E5002 на чужой вкладке → send/<leader>fp падает до show=true.
local function fix_context_getcwd_across_tabs()
  local ok, Context = pcall(require, "sidekick.cli.context")
  if not ok or Context._getcwd_fixed then
    return
  end
  Context.ctx = function()
    local wins = vim.tbl_filter(function(w)
      local buf = vim.api.nvim_win_get_buf(w)
      return vim.bo[buf].filetype ~= "sidekick_terminal"
    end, vim.api.nvim_list_wins())
    table.sort(wins, function(a, b)
      return (vim.w[a].sidekick_visit or 0) > (vim.w[b].sidekick_visit or 0)
    end)
    local win = wins[1] or vim.api.nvim_get_current_win()
    local buf = vim.api.nvim_win_get_buf(win)
    local cursor = vim.api.nvim_win_get_cursor(win)
    local cwd = vim.api.nvim_win_call(win, function()
      return vim.fn.getcwd()
    end)
    return {
      win = win,
      buf = buf,
      cwd = vim.fs.normalize(cwd),
      row = cursor[1],
      col = cursor[2] + 1,
      range = Context.selection(buf),
    }
  end
  Context._getcwd_fixed = true
end

return {
  "folke/sidekick.nvim",
  opts = {
    cli = {
      watch = true,
      tools = build_tools(),
      win = {
        layout = "right",
        split = { width = 80 },
        keys = {
          hide_n = false,
          hide_ctrl_dot = false,
          nav_left = false,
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
          -- Якорь на submit + прыжок к началу последнего обмена.
          mark_enter = {
            "<CR>",
            function(t)
              require("config.sidekick_scroll").mark(t)
              if t.job then
                vim.api.nvim_chan_send(t.job, "\r")
              end
            end,
            mode = "t",
            desc = "Mark scroll anchor and send Enter",
          },
          jump_last = {
            "<M-o>",
            function(t)
              require("config.sidekick_scroll").jump(t)
            end,
            mode = "nt",
            desc = "Jump to last send in scrollback",
          },
          -- nvim :terminal (libvterm) перекодирует ввод, до pi доходит не тот байт —
          -- шлём CSI-u для S-CR напрямую в pty (только pi, другие CLIs его не ждут).
          pi_shift_enter = {
            "<S-CR>",
            function(t)
              if t.tool and t.tool.native_scroll and t.job then
                vim.api.nvim_chan_send(t.job, "\x1b[13;2u")
              end
            end,
            mode = "t",
            desc = "Pi: insert newline (S-CR passthrough)",
          },
          pi_next_prompt = {
            "<M-S-o>",
            function(t)
              if not (t.tool and t.tool.native_scroll) then
                return
              end
              if t.job then
                vim.api.nvim_chan_send(t.job, "\27[111;4u")
              end
            end,
            mode = "t",
            desc = "Pi: next prompt",
          },
          -- Pi nextPrompt: Ghostty CSI-u для M-S-o nvim не форвардит в pty — шлём сами.
          pi_next_prompt_O = {
            "<M-O>",
            function(t)
              if not (t.tool and t.tool.native_scroll) then
                return
              end
              if t.job then
                vim.api.nvim_chan_send(t.job, "\27[111;4u")
              end
            end,
            mode = "t",
            desc = "Pi: next prompt",
          },
        },
      },
      mux = {
        backend = "tmux",
        enabled = true,
        create = "terminal",
        -- cursor-agent раздувает history reprint'ами; запас для якоря.
        dump = 8000,
      },
    },
  },
  config = function(_, opts)
    require("sidekick").setup(opts)
    -- setup мержит дефолтные tools — оставляем только наши слоты.
    require("sidekick.config").cli.tools = build_tools()
    share_agent_across_az_tabs()
    fix_context_getcwd_across_tabs()
    require("config.sidekick_scroll").install_send_hook()
    require("config.sidekick_agent").recall()
  end,
  keys = {
    {
      "<tab>",
      function()
        if require("sidekick").nes_jump_or_apply() then
          return
        end
        if vim.lsp.inline_completion.get() then
          return
        end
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
      "<leader>fp",
      function()
        require("config.sidekick_agent").send_location()
      end,
      mode = { "n", "x" },
      desc = "Send @fullpath:line to Sidekick agent (focus)",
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
      "<C-/>",
      function()
        require("sidekick.cli").focus()
      end,
      mode = { "n", "t", "i", "x" },
      desc = "Focus Sidekick CLI",
    },
    {
      "<M-x>",
      function()
        require("config.sidekick_agent").toggle()
      end,
      mode = { "n", "t" },
      desc = "Toggle Sidekick agent sidebar",
    },
    {
      "<M-X>",
      function()
        require("config.sidekick_agent").pick_only()
      end,
      mode = { "n", "t" },
      desc = "Pick Sidekick agent",
    },
  },
}

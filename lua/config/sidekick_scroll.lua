-- Якорь на send/Enter → прыжок к началу последнего обмена в sidekick scrollback.
-- native_scroll (pi): dump не нужен; M-o не биндим (см. tool.keys.jump_last = false).
local M = {}

---@type table<string, { hist: integer, pane: string }>
local anchors = {}

---@param t sidekick.cli.Terminal
local function pane_id(t)
  local parent = t.parent
  if not parent then
    return nil
  end
  if parent.pane_id then
    return parent:pane_id()
  end
  return parent.tmux_pane_id
end

---@param pane string
local function history_size(pane)
  local out = vim.fn.system({ "tmux", "display-message", "-p", "-t", pane, "#{history_size}" })
  if vim.v.shell_error ~= 0 then
    return nil
  end
  return tonumber((out:gsub("%s+$", "")))
end

--- TUI сам владеет скроллом (alt-screen / native_scroll) — dump tmux бесполезен.
---@param t sidekick.cli.Terminal
local function uses_native_scroll(t)
  if t.tool and t.tool.native_scroll then
    return true
  end
  local pane = pane_id(t)
  if not pane then
    return false
  end
  local out = vim.fn.system({
    "tmux",
    "display-message",
    "-p",
    "-t",
    pane,
    "#{alternate_on}:#{history_size}",
  })
  if vim.v.shell_error ~= 0 then
    return false
  end
  local alt, hist = (out:gsub("%s+$", "")):match("^(%d+):(%d+)$")
  return alt == "1" and tonumber(hist) == 0
end

---@param t sidekick.cli.Terminal
function M.mark(t)
  if uses_native_scroll(t) then
    return
  end
  local pane = pane_id(t)
  if not pane then
    return
  end
  local hist = history_size(pane)
  if not hist then
    return
  end
  anchors[t.id] = { hist = hist, pane = pane }
end

---@param t sidekick.cli.Terminal
---@param sb sidekick.cli.Scrollback
local function position(t, sb)
  local anchor = anchors[t.id]
  if not (anchor and sb:is_open() and sb.buf and vim.api.nvim_buf_is_valid(sb.buf) and t:win_valid()) then
    return false
  end

  local pane = pane_id(t) or anchor.pane
  local cur = history_size(pane)
  if not cur then
    return false
  end

  local n = vim.api.nvim_buf_line_count(sb.buf)
  if n < 1 then
    return false
  end

  -- dump = хвост истории; строка якоря в буфере:
  local lnum = n - (cur - anchor.hist)
  local truncated = lnum < 1
  lnum = math.max(1, math.min(n, lnum))

  local height = vim.api.nvim_win_get_height(t.win)
  local topline = math.max(1, math.min(lnum, math.max(1, n - height + 1)))
  vim.api.nvim_win_call(t.win, function()
    vim.fn.winrestview({
      topline = topline,
      lnum = lnum,
      col = 0,
      curswant = 0,
    })
  end)

  if truncated then
    vim.notify("Sidekick: якорь вне dump (увеличь cli.mux.dump)", vim.log.levels.WARN)
  end
  return true
end

---@param t sidekick.cli.Terminal
function M.jump(t)
  -- pi: jump_last отключён в tool.keys — M-o идёт в TUI напрямую.
  if uses_native_scroll(t) then
    return
  end

  if not anchors[t.id] then
    vim.notify("Sidekick: нет якоря — сначала Enter/send", vim.log.levels.WARN)
    return
  end

  local sb = t.scrollback
  if not sb then
    vim.notify("Sidekick: scrollback недоступен (нужен tmux mux)", vim.log.levels.WARN)
    return
  end

  local function run()
    -- свежий dump, если уже открыт
    if sb:is_open() then
      sb:close()
    end
    sb:open()

    local tries = 0
    local function try()
      tries = tries + 1
      if sb:is_open() and vim.api.nvim_buf_line_count(sb.buf) > 1 and position(t, sb) then
        return
      end
      if tries < 40 then
        vim.defer_fn(try, 25)
      else
        vim.notify("Sidekick: не удалось открыть scrollback", vim.log.levels.WARN)
      end
    end
    vim.defer_fn(try, 40)
  end

  t.normal_mode = true
  if vim.fn.mode(true):find("t") then
    vim.cmd.stopinsert()
    vim.schedule(run)
  else
    run()
  end
end

--- Патч Terminal:send — якорь при программной отправке с переводом строки.
function M.install_send_hook()
  local Terminal = require("sidekick.cli.terminal")
  if Terminal._sidekick_scroll_mark then
    return
  end
  local orig = Terminal.send
  function Terminal:send(input)
    if type(input) == "string" and (input:find("\n", 1, true) or input:find("\r", 1, true)) then
      M.mark(self)
    end
    return orig(self, input)
  end
  Terminal._sidekick_scroll_mark = true
end

return M

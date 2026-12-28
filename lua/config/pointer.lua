-- The shape of the mouse pointer: a hand on buttons and lists, a text beam on text, arrows
-- on the lines that resize. Neovim leaves it to the terminal, which shows one shape
-- everywhere, so ask for another with OSC 22. Terminals without it ignore the request.
-- shortcut: tmux swallows it, wrap it in tmux's passthrough if someone needs that.
local M = {}

-- iTerm2 only knows some of X11's names, the others (kitty, Ghostty, foot) use those of CSS.
local iterm_names = {
  default = "arrow",
  pointer = "hand2",
  text = "xterm",
  ["ew-resize"] = "sb_h_double_arrow",
  ["ns-resize"] = "sb_v_double_arrow",
}

--- The pointer for what is at `mouse`.
---@param mouse table from getmousepos()
---@return string CSS cursor name
function M.shape(mouse)
  local function on_label()
    -- Labels have single spaces inside, so look beside a blank too.
    local text = ""
    for column = math.max(1, mouse.screencol - 1), mouse.screencol + 1 do
      text = text .. vim.fn.screenstring(mouse.screenrow, column)
    end
    return text:find("%S") and "pointer" or "default"
  end

  local info = mouse.winid ~= 0 and vim.fn.getwininfo(mouse.winid)[1]
  if not info then
    return on_label() -- the tab bar and the status bar
  end
  if vim.api.nvim_win_get_config(mouse.winid).relative == "" then
    if mouse.wincol > info.width then
      return "ew-resize"
    elseif mouse.winrow > info.height + info.winbar then
      return mouse.screenrow > vim.o.lines - vim.o.cmdheight - 1 and on_label() or "ns-resize"
    end
  end
  if mouse.line == 0 then
    return info.winbar == 1 and on_label() or "default" -- the buttons above a window, or a border
  end
  local buftype = vim.bo[info.bufnr].buftype
  if buftype == "" or buftype == "terminal" or buftype == "prompt" then
    return mouse.wincol <= info.textoff and "pointer" or "text" -- the gutter sets breakpoints
  end
  return on_label() -- lists
end

function M.setup()
  local iterm = vim.env.TERM_PROGRAM == "iTerm.app" or vim.env.LC_TERMINAL == "iTerm2"
  local current

  local function set(shape)
    if shape ~= current then
      current = shape
      vim.api.nvim_ui_send("\27]22;" .. (iterm and iterm_names[shape] or shape or "") .. "\27\\")
    end
  end

  vim.o.mousemoveevent = true
  local move = vim.keycode("<MouseMove>")
  vim.on_key(function(key)
    if key == move then
      vim.schedule(function() set(M.shape(vim.fn.getmousepos())) end)
      return "" -- dropped, or moving the mouse halfway through a shortcut would cancel it
    end
  end, vim.api.nvim_create_namespace("pointer"))

  -- Give the shell its own pointer back.
  vim.api.nvim_create_autocmd({ "VimLeavePre", "VimSuspend" }, {
    group = vim.api.nvim_create_augroup("pointer", { clear = true }),
    callback = function() set(nil) end,
  })
end

return M

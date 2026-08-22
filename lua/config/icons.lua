local M = {}

local function initial_state()
  local override = vim.env.NVIM_ICONS and vim.env.NVIM_ICONS:lower() or ""

  if override == "nerd" then
    return true
  end
  if override == "plain" then
    return false
  end

  return not (vim.env.SSH_CONNECTION or vim.env.SSH_TTY)
end

local nerd = initial_state()

vim.g.have_nerd_font = nerd

function M.enabled() return nerd end

function M.get(nerd_icon, plain_icon) return nerd and nerd_icon or (plain_icon or "") end

function M.mode() return nerd and "nerd" or "plain" end

function M.set(mode, notify)
  local enabled

  if type(mode) == "boolean" then
    enabled = mode
  elseif mode == "nerd" then
    enabled = true
  elseif mode == "plain" then
    enabled = false
  else
    error("Icon mode must be 'nerd' or 'plain'")
  end

  local changed = nerd ~= enabled
  nerd = enabled
  vim.g.have_nerd_font = nerd

  if changed then
    vim.api.nvim_exec_autocmds("User", {
      pattern = "IconsChanged",
      data = { mode = M.mode() },
    })
    vim.cmd.redrawstatus()
    vim.cmd.redrawtabline()
  end

  if notify then
    vim.notify("Icons: " .. (nerd and "Nerd Font" or "plain"))
  end
end

function M.toggle() M.set(not nerd, true) end

function M.setup()
  vim.api.nvim_create_user_command("Icons", function(command)
    if command.args == "" then
      M.toggle()
    else
      M.set(command.args, true)
    end
  end, {
    nargs = "?",
    complete = function() return { "nerd", "plain" } end,
    desc = "Toggle Nerd Font icons or select nerd/plain mode",
  })
end

return M

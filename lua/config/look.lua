-- The parts of the look that no color scheme covers: the see-through background,
-- the pill shapes and their colours, and the switch for animations. Everything is
-- derived from whichever scheme is loaded, so all of them get the same treatment.
local icons = require("config.icons")

local M = {}

if vim.g.transparent == nil then
  vim.g.transparent = vim.env.NVIM_TRANSPARENT ~= "0"
end

-- Every frame crosses the network over SSH, where motion turns into lag.
local ssh = vim.env.SSH_CONNECTION ~= nil or vim.env.SSH_TTY ~= nil
M.animate = not ssh
vim.g.snacks_animate = M.animate

local function get(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end

--- Mix two colours; `amount` is how much of `top` shows.
---@param top integer
---@param bottom integer
---@param amount number 0 to 1
---@return integer
function M.blend(top, bottom, amount)
  local result = 0
  for _, unit in ipairs({ 0x10000, 0x100, 1 }) do
    local a, b = math.floor(top / unit) % 256, math.floor(bottom / unit) % 256
    result = result + math.floor(a * amount + b * (1 - amount) + 0.5) * unit
  end
  return result
end

local function paint()
  local normal = get("Normal")
  local bg = normal.bg or (vim.o.background == "light" and 0xffffff or 0x1e1f22)
  local fg = normal.fg or 0xbcbec4
  local see_through = vim.g.transparent
  local function set(name, value) vim.api.nvim_set_hl(0, name, value) end
  local function color(name) return get(name).fg or fg end

  if see_through then
    -- Only the flat surfaces. Anything with a shade of its own, like the cursor
    -- line, a diff or a selection, means something and stays.
    local flat = { [bg] = true }
    for _, name in ipairs({ "NormalFloat", "NormalSB", "Pmenu", "StatusLine", "TabLineFill", "SignColumn" }) do
      flat[get(name).bg or bg] = true
    end
    for name, value in pairs(vim.api.nvim_get_hl(0, {})) do
      if not value.link and value.bg and flat[value.bg] then
        value.bg = nil
        set(name, value)
      end
    end
  end

  -- Notes beside the code read better without a box around them.
  for _, name in ipairs({ "LspInlayHint", "Error", "Warn", "Info", "Hint" }) do
    name = name == "LspInlayHint" and name or "DiagnosticVirtualText" .. name
    set(name, { fg = get(name).fg })
  end

  local accent, base = color("Directory"), not see_through and bg or nil
  local surface = M.blend(fg, bg, 0.12)
  local muted = M.blend(fg, bg, 0.55)

  -- One selection colour for every list, filled across the whole row.
  local selected = { bg = M.blend(accent, bg, 0.3) }
  for _, name in ipairs({ "PmenuSel", "BlinkCmpMenuSelection", "SnacksPickerListCursorLine" }) do
    set(name, selected)
  end

  local border = { fg = M.blend(fg, bg, 0.3) }
  for _, name in ipairs({
    "FloatBorder",
    "WinSeparator",
    "BlinkCmpMenuBorder",
    "BlinkCmpDocBorder",
    "BlinkCmpSignatureHelpBorder",
    "SnacksPickerBorder",
    "SnacksPickerInputBorder",
    "SnacksInputBorder",
    "WhichKeyBorder",
  }) do
    set(name, border)
  end
  local title = { fg = accent, bold = true }
  for _, name in ipairs({
    "FloatTitle",
    "SnacksPickerTitle",
    "SnacksPickerInputTitle",
    "SnacksInputTitle",
    "WhichKeyTitle",
  }) do
    set(name, title)
  end
  for _, name in ipairs({ "FloatFooter", "SnacksPickerFooter", "SnacksFooter", "SnacksInputFooter" }) do
    set(name, { fg = muted })
  end
  set("SnacksPickerPrompt", { fg = accent })
  set("SnacksInputIcon", { fg = accent })
  set("LookMuted", { fg = muted })
  set("LookAccent", { fg = accent, bold = true })
  set("LookGood", { fg = color("DiagnosticOk") })
  set("LookBad", { fg = color("DiagnosticError") })

  local function pill(name, text, fill, bold)
    set("Pill" .. name, { fg = text, bg = fill, bold = bold })
    set("Pill" .. name .. "Cap", { fg = fill, bg = base })
    set("Pill" .. name .. "Bad", { fg = color("DiagnosticError"), bg = fill })
    set("Pill" .. name .. "Good", { fg = color("DiagnosticOk"), bg = fill })
  end
  pill("Soft", M.blend(fg, bg, 0.8), surface)
  pill("Active", fg, selected.bg, true)
  -- Buttons that do something with a meaning: commit, discard, keep one side.
  pill("Green", fg, M.blend(color("DiagnosticOk"), bg, 0.3))
  pill("Red", fg, M.blend(color("DiagnosticError"), bg, 0.3))
  pill("Blue", fg, M.blend(color("DiagnosticInfo"), bg, 0.3))
  for name, source in pairs({
    Normal = "Directory",
    Insert = "String",
    Visual = "Constant",
    Replace = "DiagnosticError",
    Command = "DiagnosticWarn",
    Terminal = "DiagnosticInfo",
  }) do
    pill(name, bg, color(source), true)
  end
end

--- The half circles that end a pill are Nerd Font glyphs; plain mode uses spaces.
---@return string left, string right
function M.caps() return icons.get("\u{e0b6}", " "), icons.get("\u{e0b4}", " ") end

--- Text in a rounded pill. A pill made of several clickable pieces rounds only its
--- ends: `side` is "left", "right", "middle", or nil for both.
---@param text string statusline text; the caller escapes "%"
---@param name string a pill group from paint()
---@param side? "left"|"right"|"middle"
function M.pill(text, name, side)
  local left, right = M.caps()
  -- A plain pill is a block, so its end spaces take the fill colour.
  local cap = ("%%#Pill%s%s#"):format(name, icons.enabled() and "Cap" or "")
  left = (side == nil or side == "left") and cap .. left or ""
  right = (side == nil or side == "right") and cap .. right or ""
  return ("%s%%#Pill%s#%s%s%%*"):format(left, name, text, right)
end

function M.toggle_transparency()
  vim.g.transparent = not vim.g.transparent
  vim.cmd.colorscheme(vim.g.colors_name)
end

function M.toggle_animations()
  M.animate = not M.animate
  vim.g.snacks_animate = M.animate
  require("smear_cursor").enabled = M.animate
  vim.notify("Animations " .. (M.animate and "on" or "off"))
end

function M.setup()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("look", { clear = true }),
    callback = paint,
  })

  -- Neovim's new message area: no "Press ENTER" stops, and the command line is a
  -- window that tiny-cmdline (plugins/ui.lua) can move. Experimental upstream, so
  -- a Neovim that renames it falls back to the ordinary command line.
  local ok, ui = pcall(require, "vim._core.ui2")
  if ok then
    vim.o.cmdheight = 0
    -- 0.12 reads the default from `target`, 0.13 from `targets.default`.
    ui.enable({ msg = { target = "msg", targets = { default = "msg", confirm = "cmd", list_cmd = "pager" } } })
  end
end

return M

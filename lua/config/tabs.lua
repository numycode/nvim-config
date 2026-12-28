-- The tab bar: the project button, one pill per open file, and the run widget.
-- Neovim draws it again on every change, so nothing here may start a process.
local actions = require("config.actions")
local icons = require("config.icons")
local look = require("config.look")

local M = {}

---@type integer[] open files, in the order shown
local order = {}
local pinned = {}
local current

local function is_file(buf)
  return vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == ""
end

--- Open files in tab order, pinned ones first.
function M.list()
  local seen, kept = {}, {}
  local function add(buf)
    -- An empty buffer nobody is looking at is a leftover, not a tab.
    local empty = vim.api.nvim_buf_get_name(buf) == "" and not vim.bo[buf].modified and buf ~= current
    if not seen[buf] and is_file(buf) and not empty then
      seen[buf] = true
      kept[#kept + 1] = buf
    end
  end
  vim.tbl_map(add, order)
  vim.tbl_map(add, vim.api.nvim_list_bufs())
  order = kept
  local first = vim.tbl_filter(function(buf) return pinned[buf] end, kept)
  return vim.list_extend(first, vim.tbl_filter(function(buf) return not pinned[buf] end, kept))
end

function M.cycle(step)
  local list = M.list()
  local at = vim.fn.index(list, vim.api.nvim_get_current_buf())
  if #list > 0 then
    vim.api.nvim_set_current_buf(list[at == -1 and 1 or (at + step) % #list + 1])
  end
end

function M.pin()
  local buf = vim.api.nvim_get_current_buf()
  pinned[buf] = not pinned[buf] or nil
  vim.cmd.redrawtabline()
end

--- Which tabs fit in `room`, always including `at`. Grows to both sides in turn.
---@param widths integer[]
---@param at integer
---@param room integer
---@return integer first, integer last
function M.fit(widths, at, room)
  local first, last = at, at
  local used = widths[at] or 0
  local grew = true
  while grew do
    grew = false
    for _, side in ipairs({ first - 1, last + 1 }) do
      if widths[side] and used + widths[side] <= room then
        used = used + widths[side]
        first, last = math.min(first, side), math.max(last, side)
        grew = true
      end
    end
  end
  return first, last
end

local function width(text) return vim.api.nvim_eval_statusline(text, { use_tabline = true, maxwidth = 9999 }).width end

local function escape(text) return (text:gsub("%%", "%%%%")) end

-- Width of the explorer sidebar, or nil when it is closed.
local function sidebar_width()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if
      vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "snacks_layout_box"
      and vim.api.nvim_win_get_config(win).relative == ""
      and vim.api.nvim_win_get_position(win)[2] == 0
    then
      return vim.api.nvim_win_get_width(win)
    end
  end
end

local function tab(buf, active, names)
  local path = vim.api.nvim_buf_get_name(buf)
  local name = path == "" and "Untitled" or vim.fs.basename(path)
  if names[name] > 1 then
    name = vim.fs.basename(vim.fs.dirname(path)) .. "/" .. name
  end
  local group = active and "PillActive" or "LookMuted"
  local icon = pinned[buf] and icons.get("󰐃 ", "^ ") or ""
  if icon == "" and icons.enabled() then
    icon = (require("nvim-web-devicons").get_icon(name, vim.fn.fnamemodify(name, ":e"), { default = true }) or "")
      .. " "
  end
  local errors = vim.diagnostic.count(buf)[vim.diagnostic.severity.ERROR]
  local text = ("%%%d@v:lua.NvimTabs.open@%s%s"):format(buf, icon, escape(name))
  if errors then
    text = text .. ("%%#%s# %d%%#%s#"):format(active and "PillActiveBad" or "LookBad", errors, group)
  end
  text = text .. ("%%%d@v:lua.NvimTabs.close@ %s%%X"):format(buf, vim.bo[buf].modified and "●" or "×")
  return active and look.pill(text, "Active") .. " " or ("%%#LookMuted# %s  %%*"):format(text)
end

function M.render()
  local project = icons.get("󰉋 ", "") .. escape(vim.fs.basename(vim.fn.getcwd()))
  local left = " " .. look.pill(actions.button("Window: Project", project), "Normal") .. " "
  local sidebar = sidebar_width()
  if sidebar then
    left = left .. (" "):rep(sidebar - width(left)) .. "%#WinSeparator#│%* "
  end

  local pages = ""
  if vim.fn.tabpagenr("$") > 1 then
    for page = 1, vim.fn.tabpagenr("$") do
      pages = pages
        .. ("%%#%s#%%%dT %d %%T"):format(page == vim.fn.tabpagenr() and "LookAccent" or "LookMuted", page, page)
    end
    pages = pages .. "%* "
  end
  local run = require("config.run").selected
  local right = pages
    .. look.pill(actions.button("Run: Choose configuration", escape(run) .. " ▾ "), "Soft", "left")
    .. look.pill("%#PillSoftGood#" .. actions.button("Run: Run", " ▶ "), "Soft", "middle")
    .. look.pill("%#PillSoftGood#" .. actions.button("Run: Debug", icons.get(" 󰃤 ", " Debug ")), "Soft", "middle")
    .. look.pill("%#PillSoftBad#" .. actions.button("Run: Stop", " ■"), "Soft", "right")
    .. " "

  local here = vim.api.nvim_get_current_buf()
  if is_file(here) then
    current = here -- a tool window keeps the file it was opened from marked
  end
  local list = M.list()
  local names, tabs, widths, at = {}, {}, {}, 1
  for _, buf in ipairs(list) do
    local name = vim.fs.basename(vim.api.nvim_buf_get_name(buf))
    name = name == "" and "Untitled" or name
    names[name] = (names[name] or 0) + 1
  end
  for i, buf in ipairs(list) do
    tabs[i] = tab(buf, buf == current, names)
    widths[i] = width(tabs[i])
    at = buf == current and i or at
  end

  local room = vim.o.columns - width(left) - width(right) - 8 -- the two counters
  local first, last = M.fit(widths, at, room)
  local before = first > 1 and ("%%#LookMuted#‹%d %%*"):format(first - 1) or ""
  local after = last < #tabs and ("%%#LookMuted#%d›%%*"):format(#tabs - last) or ""
  return left .. before .. table.concat(tabs, "", first, math.max(last, 0)) .. after .. "%=" .. right
end

-- Click labels can only call global functions.
_G.NvimTabs = {
  render = M.render,
  close = function(buf) Snacks.bufdelete(buf) end,
  open = function(buf, _, button)
    if button == "m" then
      Snacks.bufdelete(buf)
      return
    end
    -- From a tool window, open the file where files go.
    if vim.bo.buftype ~= "" then
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if is_file(vim.api.nvim_win_get_buf(win)) then
          vim.api.nvim_set_current_win(win)
          break
        end
      end
    end
    vim.api.nvim_set_current_buf(buf)
  end,
}

function M.setup()
  vim.o.tabline = "%!v:lua.NvimTabs.render()"
  local group = vim.api.nvim_create_augroup("tabs", { clear = true })
  -- No tab bar over the start screen.
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "snacks_dashboard",
    callback = function() vim.o.showtabline = 0 end,
  })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    callback = function()
      if vim.bo.filetype ~= "snacks_dashboard" then
        vim.o.showtabline = 2
      end
    end,
  })
  vim.api.nvim_create_autocmd("DiagnosticChanged", { group = group, callback = function() vim.cmd.redrawtabline() end })
end

return M

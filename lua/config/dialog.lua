-- Yes/no questions as a panel with buttons: arrows or Tab to move, Enter or a click
-- to choose, Escape to back out, or the underlined letter. It waits for the answer
-- just like `confirm()`, whose place it takes for every plugin.
local M = {}

local look = require("config.look")

local ns = vim.api.nvim_create_namespace("dialog")

--- Split confirm()'s "&Push\n&Cancel" into buttons and lay them out on one line.
---@param choices string
---@return table[] buttons, string line
function M.buttons(choices)
  local result, line = {}, " "
  local left, right = look.caps()
  for _, choice in ipairs(vim.split(choices, "\n", { trimempty = true })) do
    local at = choice:find("&", 1, true) or 1
    local label = choice:gsub("&", "", 1)
    local from = #line
    line = line .. left .. " " .. label .. " " .. right
    result[#result + 1] = {
      label = label,
      key = label:sub(at, at):lower(),
      mark = from + #left + at, -- the letter to underline
      from = from,
      to = #line,
      inner = { from + #left, #line - #right },
    }
    line = line .. "  "
  end
  return result, line
end

---@param message string
---@param choices? string
---@param default? integer
---@param kind? string "Error" or "Warning" colours the border
---@return integer the chosen button, 0 when cancelled
function M.confirm(message, choices, default, kind)
  local buttons, line = M.buttons((choices == nil or choices == "") and "&OK" or choices)
  local selected = default or 1
  local text = vim.tbl_map(function(row) return " " .. row .. " " end, vim.split(message, "\n"))
  vim.list_extend(text, { "", line })

  local width = 40
  for _, row in ipairs(text) do
    width = math.max(width, vim.api.nvim_strwidth(row))
  end
  width = math.min(width, vim.o.columns - 4)
  local height = 0
  for _, row in ipairs(text) do
    height = height + math.max(1, math.ceil(vim.api.nvim_strwidth(row) / width))
  end
  height = math.min(height, vim.o.lines - 4)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, text)
  local border = (kind or ""):sub(1, 1):upper() == "E" and "DiagnosticError" or "FloatBorder"
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    row = math.max(0, math.floor((vim.o.lines - height) / 4)),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    footer = { { " ←→ move   Enter choose   Esc cancel ", "LookMuted" } },
    footer_pos = "right",
    zindex = 300,
    noautocmd = true,
  })
  vim.wo[win].wrap = true
  vim.wo[win].winhighlight = "FloatBorder:" .. border
  -- A question longer than the screen must still show its buttons.
  vim.api.nvim_win_set_cursor(win, { #text, 0 })

  local answer
  while not answer do
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_col = #text[1], hl_group = "LookAccent" })
    for i, button in ipairs(buttons) do
      local name = i == selected and "PillNormal" or "PillSoft"
      local cap = name .. (require("config.icons").enabled() and "Cap" or "")
      vim.api.nvim_buf_set_extmark(buf, ns, #text - 1, button.from, { end_col = button.to, hl_group = cap })
      vim.api.nvim_buf_set_extmark(buf, ns, #text - 1, button.inner[1], {
        end_col = button.inner[2],
        hl_group = name,
        priority = 4097,
      })
      vim.api.nvim_buf_set_extmark(buf, ns, #text - 1, button.mark, {
        end_col = button.mark + 1,
        hl_group = "Underlined",
        hl_mode = "combine",
        priority = 5000,
      })
    end
    vim.cmd.redraw()

    local ok, key = pcall(vim.fn.getcharstr, -1, { cursor = "hide" })
    key = ok and vim.fn.keytrans(key) or "<Esc>" -- Ctrl+C raises
    if key == "<Esc>" or key == "<C-C>" then
      answer = 0
    elseif key == "<CR>" or key == "<Space>" then
      answer = selected
    elseif key == "<Right>" or key == "<Tab>" or key == "<Down>" then
      selected = selected % #buttons + 1
    elseif key == "<Left>" or key == "<S-Tab>" or key == "<Up>" then
      selected = (selected - 2) % #buttons + 1
    elseif key == "<LeftMouse>" then
      local mouse = vim.fn.getmousepos()
      for i, button in ipairs(buttons) do
        if mouse.winid == win and mouse.line == #text and mouse.column > button.from and mouse.column <= button.to then
          answer = i
        end
      end
    else
      for i, button in ipairs(buttons) do
        if key:lower() == button.key then
          answer = i
        end
      end
    end
  end
  vim.api.nvim_win_close(win, true)
  vim.cmd.redraw()
  return answer
end

function M.setup()
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.confirm = M.confirm
end

return M

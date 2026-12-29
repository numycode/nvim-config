-- One box with the few keys worth knowing, for someone new to Vim. The shortcuts come
-- from the action table, so they are always the ones that work on this system.
local actions = require("config.actions")

local M = {}

local key = actions.shortcut

--- The rows of the box.
---@return { [1]: string, [2]?: string }[] key and meaning, or only a heading
function M.rows()
  return {
    { "Typing" },
    { "i", "Start typing" },
    { "Escape", "Stop typing" },
    { "v, then arrows", "Select (or drag with the mouse)" },
    { key("Edit: Copy"), "Copy" },
    { key("Edit: Cut"), "Cut" },
    { "p", "Paste (while typing: " .. key("Edit: Paste") .. ")" },
    { key("Edit: Undo"), "Undo" },
    { key("File: Save"), "Save" },
    { "" },
    { "Getting around" },
    { key("Search: Everywhere"), "Find files and commands" },
    { key("Go to: File"), "Open a file by name" },
    { key("Search: Find in files"), "Find text in all files" },
    { key("Search: Find in file"), "Find text in this file" },
    { key("File: Close tab"), "Close this tab" },
    { "" },
    { "Windows" },
    { key("Window: Terminal"), "Terminal, and hide it again" },
    { key("Window: Project"), "Files, and hide them again" },
    { key("Git: Commit"), "Commit, and close it again" },
    { key("Git: Branches"), "Branches, pull and push" },
    { "" },
    { "Code" },
    { key("Run: Run"), "Run" },
    { key("Code: Show actions"), "Suggested fixes" },
    { key("Go to: Declaration"), "Go to where this is defined" },
    { key("Refactor: Rename"), "Rename this everywhere" },
  }
end

function M.open()
  local lines, marks = {}, {}
  for _, row in ipairs(M.rows()) do
    if row[2] then
      local gap = (" "):rep(math.max(1, 19 - vim.fn.strdisplaywidth(row[1])))
      lines[#lines + 1] = "   " .. row[1] .. gap .. row[2]
      marks[#marks + 1] = { #lines - 1, 3, 3 + #row[1], "LookAccent" }
    else
      lines[#lines + 1] = " " .. row[1]
      marks[#marks + 1] = { #lines - 1, 0, #lines[#lines], "LookMuted" }
    end
  end
  Snacks.win({
    text = lines,
    title = " Shortcuts ",
    title_pos = "left",
    footer = " Esc close ",
    footer_pos = "right",
    border = "rounded",
    backdrop = false,
    width = 60,
    height = math.min(#lines, vim.o.lines - 6),
    wo = { wrap = false, cursorline = false },
    keys = { ["<Esc>"] = "close", ["?"] = "close", q = "close" },
    on_buf = function(self)
      for _, mark in ipairs(marks) do
        vim.api.nvim_buf_set_extmark(self.buf, vim.api.nvim_create_namespace("help"), mark[1], mark[2], {
          end_col = mark[3],
          hl_group = mark[4],
        })
      end
    end,
  })
end

return M

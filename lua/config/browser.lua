-- Web pages in iTerm2's built-in browser or the default one, asked each time. Everything
-- here that opens a page (live preview, `gx`, GitHub) goes through vim.ui.open.
local M = {}

--- Only on a Mac, and in iTerm2 itself: no other terminal has a browser.
local function in_iterm() return vim.fn.has("mac") == 1 and vim.env.TERM_PROGRAM == "iTerm.app" end

function M.setup()
  local open = vim.ui.open
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.open = function(path, opts)
    if (opts and opts.cmd) or not path:match("^https?://") or not in_iterm() then
      return open(path, opts)
    end
    -- In capitals, so that shada keeps the last choice for the next session.
    local choice = vim.fn.confirm("Open in\n" .. path, "&iTerm2\n&Default browser", vim.g.LAST_BROWSER or 1)
    if choice == 0 then
      return vim.system({ "true" }) -- cancelled, which is no error for the caller
    end
    vim.g.LAST_BROWSER = choice
    -- iTerm2 3.7 and later show a page handed to them in the built-in browser.
    return open(path, choice == 1 and { cmd = { "open", "-b", "com.googlecode.iterm2" } } or opts)
  end
end

return M

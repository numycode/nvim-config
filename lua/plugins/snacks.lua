-- snacks.nvim provides the bulk of the IDE surface: picker, file explorer,
-- terminal, notifier, indent guides and the fold/git status column.
local icons = require("config.icons")

local picker_nerd

local function is_pua(codepoint)
  return (codepoint >= 0xE000 and codepoint <= 0xF8FF)
    or (codepoint >= 0xF0000 and codepoint <= 0xFFFFD)
    or (codepoint >= 0x100000 and codepoint <= 0x10FFFD)
end

local function without_pua(value)
  if type(value) == "string" then
    local result = {}

    for index = 0, vim.fn.strchars(value) - 1 do
      local codepoint = vim.fn.strgetchar(value, index)

      if not is_pua(codepoint) then
        result[#result + 1] = vim.fn.nr2char(codepoint)
      end
    end

    return table.concat(result)
  end

  if type(value) ~= "table" then
    return value
  end

  local result = {}

  for key, child in pairs(value) do
    result[key] = without_pua(child)
  end

  return result
end

local function picker_mode()
  local nerd = icons.enabled()
  local config = Snacks.config.picker
  local picker_icons = nerd and vim.deepcopy(picker_nerd.icons) or without_pua(picker_nerd.icons)
  local severity = vim.deepcopy(picker_nerd.severity)

  if not nerd then
    picker_icons.files.enabled = false
    severity.icons = false
    severity.level = true
  end

  config.prompt = nerd and picker_nerd.prompt or "> "
  config.icons = picker_icons
  config.formatters = config.formatters or {}
  config.formatters.severity = severity

  for _, picker in ipairs(Snacks.picker.get()) do
    picker.opts.prompt = config.prompt
    picker.opts.icons = vim.deepcopy(picker_icons)
    picker.opts.formatters.severity.icons = severity.icons
    picker.opts.formatters.severity.level = severity.level
    picker:refresh()
  end
end

return {
  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    ---@type snacks.Config
    opts = {
      bigfile = { enabled = true },
      quickfile = { enabled = true },
      indent = { enabled = true },
      input = { enabled = true },
      scope = { enabled = true },
      scroll = { enabled = true },
      statuscolumn = { enabled = true },
      words = { enabled = true },
      gh = { enabled = true },
      terminal = { enabled = true },
      notifier = {
        enabled = true,
        timeout = 3000,
        margin = { top = 1, right = 2, bottom = 0 },
      },
      explorer = {
        enabled = true,
        replace_netrw = true,
      },
      picker = {
        enabled = true,
        layouts = {
          -- Menus and Find Action: one narrow panel a quarter of the way down, in
          -- the same place as the command line, so the eye never has to hunt.
          select = {
            layout = {
              row = 0.25,
              width = 0.6,
              min_width = 40,
              max_width = 88,
              height = 0.5,
              title_pos = "left",
              footer = " ↑↓ move   Enter choose   Esc close ",
              footer_pos = "right",
            },
          },
        },
        sources = {
          -- Keep the explorer docked on the left like a project tool window
          -- instead of opening as a floating picker.
          explorer = {
            layout = { preset = "sidebar", preview = false },
            hidden = true,
            ignored = true,
            on_show = function(picker) require("config.files").add_bar(picker) end,
            auto_close = false,
            jump = { close = false },
            actions = {
              -- The same steps as the buttons, which refuse to overwrite a file.
              file_new = function() require("config.files").new_file() end,
              file_rename = function() require("config.files").rename() end,
              file_copy = function() require("config.files").duplicate() end,
              file_delete = function() require("config.files").delete() end,
              file_menu = function(picker) require("config.files").right_click(picker) end,
            },
            win = {
              list = {
                keys = {
                  a = "file_new",
                  r = "file_rename",
                  ["<F18>"] = "file_rename", -- Shift+F6
                  c = "file_copy",
                  d = "file_delete",
                  ["<Del>"] = "file_delete",
                  ["<RightMouse>"] = "file_menu",
                  ["<C-c>"] = "explorer_yank", -- was: change the working folder
                  -- Ours, not the picker's: help, Commit and Pull.
                  ["?"] = false,
                  ["<C-k>"] = false,
                  ["<C-t>"] = false,
                },
              },
              input = {
                keys = { ["?"] = false, ["<C-k>"] = false, ["<C-t>"] = false },
              },
            },
          },
        },
      },
      styles = {
        notification = {
          wo = { wrap = true },
        },
        terminal = {
          wo = { winbar = " %#LookAccent#Terminal%*  %#LookMuted#Ctrl+` hides it, exit ends it" },
        },
      },
    },
    init = function()
      local icon_group = vim.api.nvim_create_augroup("icon-mode-snacks", { clear = true })

      vim.api.nvim_create_autocmd("User", {
        group = icon_group,
        pattern = "IconsChanged",
        callback = picker_mode,
      })

      vim.api.nvim_create_autocmd("User", {
        pattern = "VeryLazy",
        callback = function()
          -- Expose debug helpers globally; handy when hacking on this config.
          _G.dd = function(...) Snacks.debug.inspect(...) end
          _G.bt = function() Snacks.debug.backtrace() end
          vim.print = _G.dd
        end,
      })
    end,
    config = function(_, opts)
      require("snacks").setup(opts)

      local resolved = Snacks.picker.config.get()

      picker_nerd = {
        prompt = resolved.prompt,
        icons = vim.deepcopy(resolved.icons),
        severity = vim.deepcopy(resolved.formatters.severity),
      }
      picker_mode()

      -- Click in the gutter for a breakpoint, or on a fold's first line to fold.
      -- Upstream folds whichever block the clicked line happens to be inside.
      require("snacks.statuscolumn").click_fold = function()
        local pos = vim.fn.getmousepos()
        vim.api.nvim_set_current_win(pos.winid)
        vim.api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
        -- The level does not rise where one fold directly follows another, so ask 'foldexpr'.
        vim.v.lnum = pos.line
        local starts = vim.wo.foldmethod == "expr" and tostring(vim.api.nvim_eval(vim.wo.foldexpr)):sub(1, 1) == ">"
        if starts or vim.fn.foldlevel(pos.line) > vim.fn.foldlevel(pos.line - 1) then
          vim.cmd("normal! za")
        elseif vim.bo.buftype == "" then
          require("dap").toggle_breakpoint()
        end
      end
    end,
  },
}

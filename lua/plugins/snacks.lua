-- snacks.nvim provides the bulk of the IDE surface: picker, file explorer,
-- terminal, dashboard, notifier, indent guides and the fold/git status column.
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

local function toggle_dashboard_icons(dashboard)
  -- Snacks closes a floating dashboard before invoking its action and clears
  -- `win`; the startup dashboard stays open and only needs an in-place update.
  local reopen = dashboard and dashboard.win == nil

  vim.schedule(function()
    icons.toggle()
    if reopen then
      Snacks.dashboard()
    end
  end)
end

local function dashboard_item(nerd_icon, plain_icon, item)
  item.icon = ""
  item.nerd_icon = nerd_icon
  item.plain_icon = plain_icon
  return item
end

local function dashboard_keys()
  return {
    dashboard_item(" ", "? ", {
      key = "f",
      desc = "Find file",
      action = ":lua Snacks.dashboard.pick('files')",
    }),
    dashboard_item(" ", "+ ", { key = "n", desc = "New file", action = ":ene | startinsert" }),
    dashboard_item(" ", "/ ", {
      key = "g",
      desc = "Find text",
      action = ":lua Snacks.dashboard.pick('live_grep')",
    }),
    dashboard_item(" ", "~ ", {
      key = "r",
      desc = "Recent files",
      action = ":lua Snacks.dashboard.pick('oldfiles')",
    }),
    dashboard_item(" ", "* ", {
      key = "c",
      desc = "Config",
      action = ":lua Snacks.dashboard.pick('files', { cwd = vim.fn.stdpath('config') })",
    }),
    dashboard_item("󰉋 ", "> ", {
      key = "o",
      desc = "Open folder",
      action = ":lua require('config.folder').open()",
    }),
    dashboard_item(" ", "@ ", { key = "s", desc = "Restore session", section = "session" }),
    dashboard_item("󰒲 ", ": ", {
      key = "l",
      desc = "Lazy",
      action = ":Lazy",
      enabled = package.loaded.lazy ~= nil,
    }),
    dashboard_item("󰍹 ", "I ", {
      key = "i",
      desc = "Toggle icons",
      action = toggle_dashboard_icons,
    }),
    dashboard_item(" ", "x ", { key = "q", desc = "Quit", action = ":qa" }),
  }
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
            auto_close = false,
            jump = { close = false },
          },
        },
      },
      dashboard = {
        enabled = true,
        formats = {
          icon = function(item)
            if item.nerd_icon then
              return { icons.get(item.nerd_icon, item.plain_icon), width = 2, hl = "icon" }
            end
            if item.file and (item.icon == "file" or item.icon == "directory") then
              return Snacks.dashboard.icon(item.file, item.icon)
            end
            return { item.icon, width = 2, hl = "icon" }
          end,
        },
        preset = {
          keys = dashboard_keys(),
        },
        sections = {
          { section = "header" },
          { section = "keys", gap = 1, padding = 1 },
          { section = "startup" },
        },
      },
      styles = {
        notification = {
          wo = { wrap = true },
        },
      },
    },
    init = function()
      local icon_group = vim.api.nvim_create_augroup("icon-mode-snacks", { clear = true })

      vim.api.nvim_create_autocmd("User", {
        group = icon_group,
        pattern = "IconsChanged",
        callback = function()
          picker_mode()
          Snacks.dashboard.update()
        end,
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
        if vim.fn.foldlevel(pos.line) > vim.fn.foldlevel(pos.line - 1) then
          vim.cmd("normal! za")
        elseif vim.bo.buftype == "" then
          require("dap").toggle_breakpoint()
        end
      end
    end,
  },
}

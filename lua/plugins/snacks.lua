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
      lazygit = { enabled = true },
      terminal = { enabled = true },
      notifier = {
        enabled = true,
        timeout = 3000,
      },
      explorer = {
        enabled = true,
        replace_netrw = true,
      },
      picker = {
        enabled = true,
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
    keys = {
      -- Top level
      {
        "<leader><space>",
        function() Snacks.picker.smart() end,
        desc = "Smart find files",
      },
      {
        "<leader>/",
        function() Snacks.picker.grep() end,
        desc = "Grep project",
      },
      {
        "<leader>,",
        function() Snacks.picker.buffers() end,
        desc = "Buffers",
      },
      {
        "<leader>:",
        function() Snacks.picker.command_history() end,
        desc = "Command history",
      },
      {
        "<leader>e",
        -- Same handler as the tabline's project button, so mouse and keyboard agree.
        function() _G.NvimTabline.toggle_explorer() end,
        desc = "Toggle file explorer",
      },
      {
        "<leader>n",
        function() Snacks.notifier.show_history() end,
        desc = "Notification history",
      },

      -- Find
      {
        "<leader>ff",
        function() Snacks.picker.files() end,
        desc = "Files",
      },
      {
        "<leader>fr",
        function() Snacks.picker.recent() end,
        desc = "Recent files",
      },
      {
        "<leader>fb",
        function() Snacks.picker.buffers() end,
        desc = "Buffers",
      },
      {
        "<leader>fp",
        function() Snacks.picker.projects() end,
        desc = "Projects",
      },
      {
        "<leader>fg",
        function() Snacks.picker.git_files() end,
        desc = "Git files",
      },
      {
        "<leader>fc",
        function() Snacks.picker.files({ cwd = vim.fn.stdpath("config") }) end,
        desc = "Neovim config",
      },
      {
        "<leader>fn",
        function() vim.cmd("enew") end,
        desc = "New file",
      },

      -- Search
      {
        "<leader>sg",
        function() Snacks.picker.grep() end,
        desc = "Grep project",
      },
      {
        "<leader>sw",
        function() Snacks.picker.grep_word() end,
        desc = "Word or selection",
        mode = { "n", "x" },
      },
      {
        "<leader>sB",
        function() Snacks.picker.grep_buffers() end,
        desc = "Grep open buffers",
      },
      {
        "<leader>sl",
        function() Snacks.picker.lines() end,
        desc = "Buffer lines",
      },
      {
        "<leader>sd",
        function() Snacks.picker.diagnostics() end,
        desc = "Diagnostics (workspace)",
      },
      {
        "<leader>sD",
        function() Snacks.picker.diagnostics_buffer() end,
        desc = "Diagnostics (buffer)",
      },
      {
        "<leader>sk",
        function() Snacks.picker.keymaps() end,
        desc = "Keymaps",
      },
      {
        "<leader>sh",
        function() Snacks.picker.help() end,
        desc = "Help pages",
      },
      {
        "<leader>sm",
        function() Snacks.picker.marks() end,
        desc = "Marks",
      },
      {
        "<leader>sj",
        function() Snacks.picker.jumps() end,
        desc = "Jumps",
      },
      {
        "<leader>sq",
        function() Snacks.picker.qflist() end,
        desc = "Quickfix list",
      },
      {
        "<leader>sR",
        function() Snacks.picker.resume() end,
        desc = "Resume last picker",
      },
      {
        "<leader>su",
        function() Snacks.picker.undo() end,
        desc = "Undo history",
      },
      {
        "<leader>sC",
        function() Snacks.picker.commands() end,
        desc = "Commands",
      },
      {
        '<leader>s"',
        function() Snacks.picker.registers() end,
        desc = "Registers",
      },
      {
        "<leader>s/",
        function() Snacks.picker.search_history() end,
        desc = "Search history",
      },

      -- Git. <leader>gg is Neogit's status buffer and <leader>gl its commit
      -- graph (lua/plugins/git.lua); these are the fuzzy-search counterparts,
      -- so lazygit sits on gz and the commit picker on gC.
      {
        "<leader>gz",
        function() Snacks.lazygit() end,
        desc = "LazyGit",
      },
      {
        "<leader>gs",
        function() Snacks.picker.git_status() end,
        desc = "Jump to a changed file",
      },
      {
        "<leader>gb",
        function() Snacks.picker.git_branches() end,
        desc = "Switch branch",
      },
      {
        "<leader>gC",
        function() Snacks.picker.git_log() end,
        desc = "Search past commits",
      },
      {
        "<leader>gL",
        function() Snacks.picker.git_log_line() end,
        desc = "Commits that touched this line",
      },
      {
        "<leader>gS",
        function() Snacks.picker.git_stash() end,
        desc = "Stashes (changes set aside)",
      },
      {
        "<leader>gB",
        function() Snacks.gitbrowse() end,
        desc = "Open this file on GitHub",
        mode = { "n", "x" },
      },

      -- Terminal
      {
        "<leader>tt",
        function() Snacks.terminal() end,
        desc = "Terminal (float)",
      },
      {
        "<C-/>",
        function() Snacks.terminal() end,
        desc = "Toggle terminal",
        mode = { "n", "t" },
      },
      {
        "<C-_>",
        function() Snacks.terminal() end,
        desc = "Toggle terminal (iTerm2)",
        mode = { "n", "t" },
      },

      -- UI toggles
      {
        "<leader>uC",
        function() Snacks.picker.colorschemes() end,
        desc = "Colorschemes",
      },

      -- Buffers / files
      {
        "<leader>bd",
        function() Snacks.bufdelete() end,
        desc = "Delete buffer",
      },
      {
        "<leader>bo",
        function() Snacks.bufdelete.other() end,
        desc = "Delete other buffers",
      },

      -- Reference navigation (snacks.words)
      {
        "]]",
        function() Snacks.words.jump(vim.v.count1) end,
        desc = "Next reference",
        mode = { "n", "t" },
      },
      {
        "[[",
        function() Snacks.words.jump(-vim.v.count1) end,
        desc = "Prev reference",
        mode = { "n", "t" },
      },
    },
    init = function()
      local icon_group = vim.api.nvim_create_augroup("icon-mode-snacks", { clear = true })

      vim.api.nvim_create_autocmd("FileType", {
        group = icon_group,
        pattern = "snacks_dashboard",
        callback = function(event)
          vim.keymap.set("n", "<leader>ui", toggle_dashboard_icons, {
            buffer = event.buf,
            silent = true,
            desc = "Toggle UI icons",
          })
        end,
      })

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

          Snacks.toggle.option("wrap", { name = "Wrap" }):map("<leader>uw")
          Snacks.toggle.option("relativenumber", { name = "Relative Number" }):map("<leader>ul")
          Snacks.toggle.diagnostics():map("<leader>ud")
          Snacks.toggle.treesitter():map("<leader>uT")
          Snacks.toggle.inlay_hints():map("<leader>uh")
          Snacks.toggle.indent():map("<leader>ug")
          Snacks.toggle.dim():map("<leader>uD")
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
    end,
  },
}

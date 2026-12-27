return {
  -- Problems panel.
  {
    "folke/trouble.nvim",
    cmd = { "Trouble" },
    opts = {
      focus = true,
    },
  },

  -- TODO / FIXME / HACK tool window.
  {
    "folke/todo-comments.nvim",
    event = { "BufReadPost", "BufNewFile" },
    dependencies = { "nvim-lua/plenary.nvim" },
    opts = {
      signs = true,
    },
    config = function(_, opts)
      local todo = require("todo-comments")
      todo.setup(opts)
      vim.keymap.set("n", "]t", function() todo.jump_next() end, { desc = "Next TODO" })
      vim.keymap.set("n", "[t", function() todo.jump_prev() end, { desc = "Previous TODO" })
    end,
  },

  -- Persistent Structure view, kept open alongside the buffer.
  {
    "stevearc/aerial.nvim",
    cmd = { "AerialToggle", "AerialOpen", "AerialNavToggle" },
    dependencies = {
      "nvim-treesitter/nvim-treesitter",
      "nvim-tree/nvim-web-devicons",
    },
    opts = {
      layout = {
        default_direction = "right",
        min_width = 30,
      },
      attach_mode = "global",
      show_guides = true,
      filter_kind = false,
    },
  },

  -- AceJump-style motions.
  {
    "folke/flash.nvim",
    event = "VeryLazy",
    opts = {},
    keys = {
      { "s", mode = { "n", "x", "o" }, function() require("flash").jump() end, desc = "Flash jump" },
      -- Not mapped in visual mode: nvim-surround owns `S` there.
      { "S", mode = { "n", "o" }, function() require("flash").treesitter() end, desc = "Flash treesitter" },
      { "<C-s>", mode = "c", function() require("flash").toggle() end, desc = "Toggle flash search" },
    },
  },

  -- Surround With (JetBrains Ctrl+Alt+T).
  {
    "kylechui/nvim-surround",
    event = "VeryLazy",
    version = "*",
    opts = {},
  },

  -- Multiple cursors (JetBrains Alt+J / Ctrl+Alt+Shift+J).
  {
    "jake-stewart/multicursor.nvim",
    branch = "1.0",
    event = "VeryLazy",
    config = function()
      local mc = require("multicursor-nvim")
      mc.setup()

      local function map(mode, lhs, rhs, desc) vim.keymap.set(mode, lhs, rhs, { silent = true, desc = desc }) end

      map("x", "I", mc.insertVisual, "Insert at start of each line")
      map("x", "A", mc.appendVisual, "Append at end of each line")

      -- <Esc> clears the extra cursors only while they exist, so it keeps its
      -- normal nohlsearch behaviour the rest of the time.
      mc.addKeymapLayer(function(layer)
        layer({ "n", "x" }, "<left>", mc.prevCursor)
        layer({ "n", "x" }, "<right>", mc.nextCursor)
        layer("n", "<esc>", function()
          if not mc.cursorsEnabled() then
            mc.enableCursors()
          else
            mc.clearCursors()
          end
        end)
      end)
    end,
  },

  -- Extract method / extract variable (JetBrains Refactor menu).
  {
    "ThePrimeagen/refactoring.nvim",
    lazy = true,
    dependencies = {
      -- Required since upstream's rewrite; without it require("refactoring") fails.
      "lewis6991/async.nvim",
      "nvim-lua/plenary.nvim",
      "nvim-treesitter/nvim-treesitter",
    },
    opts = {},
  },

  -- Replace in Files, with a live preview.
  {
    "MagicDuck/grug-far.nvim",
    cmd = "GrugFar",
    opts = {},
  },

  -- Reopen a project where you left it.
  {
    "folke/persistence.nvim",
    event = "BufReadPre",
    opts = {},
    config = function(_, opts)
      require("persistence").setup(opts)

      -- Neogit tabs and octo:// buffers cannot be restored: their contents come
      -- from a running process or the GitHub API, and octo's octo:// handler is
      -- a BufReadCmd that does not exist until octo loads. `sessionoptions`
      -- keeps both `buffers` and `tabpages` (config/options.lua), so without
      -- this a restored session reopens them broken.
      --
      -- This has to be the autocmd, not a `pre_save` option: persistence's
      -- config takes only `dir`, `need` and `branch` (persistence/config.lua),
      -- so an unknown key is stored and never called -- it fails silently and
      -- looks like it worked. `PersistenceSavePre` fires from VimLeavePre just
      -- before `mks!` (persistence/init.lua:43).
      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("persistence-git-buffers", { clear = true }),
        pattern = "PersistenceSavePre",
        callback = function()
          for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            local ft = vim.bo[buf].filetype

            if ft == "octo" or ft:match("^Neogit") then
              pcall(vim.api.nvim_buf_delete, buf, { force = true })
            end
          end
        end,
      })
    end,
  },
}

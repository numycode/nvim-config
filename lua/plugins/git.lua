return {
  -- The gutter: hunk signs, staging, blame. Every git action and shortcut is in
  -- lua/config/actions.lua; only the motions are mapped here.
  {
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      signs = {
        add = { text = "▎" },
        change = { text = "▎" },
        delete = { text = "" },
        topdelete = { text = "" },
        changedelete = { text = "▎" },
        untracked = { text = "▎" },
      },
      current_line_blame_opts = {
        delay = 300,
        virt_text_pos = "eol",
      },
      on_attach = function(bufnr)
        local gs = require("gitsigns")

        local function map(mode, lhs, rhs, desc)
          vim.keymap.set(mode, lhs, rhs, {
            buffer = bufnr,
            silent = true,
            desc = desc,
          })
        end

        map("n", "]h", function()
          if vim.wo.diff then
            vim.cmd.normal({ "]c", bang = true })
          else
            gs.nav_hunk("next")
          end
        end, "Next change in this file")

        map("n", "[h", function()
          if vim.wo.diff then
            vim.cmd.normal({ "[c", bang = true })
          else
            gs.nav_hunk("prev")
          end
        end, "Previous change in this file")

        map({ "o", "x" }, "ih", gs.select_hunk, "Change (hunk)")
      end,
    },
  },

  -- Full-file diff review and 3-way merge conflict resolution, which is what
  -- lazygit is weakest at.
  {
    "sindrets/diffview.nvim",
    cmd = {
      "DiffviewOpen",
      "DiffviewClose",
      "DiffviewFileHistory",
      "DiffviewToggleFiles",
    },
    opts = {
      enhanced_diff_hl = true,
      view = {
        merge_tool = {
          layout = "diff3_mixed",
          disable_diagnostics = true,
        },
      },
    },
  },

  -- The commit tool window. Neogit is a magit port: one status buffer where
  -- staging, committing, branching, rebasing and pushing all happen without
  -- leaving the editor. This is the JetBrains Git panel the config was missing;
  -- lazygit stays as the terminal-shaped alternative.
  {
    "NeogitOrg/neogit",
    cmd = "Neogit",
    dependencies = {
      "nvim-lua/plenary.nvim",
      -- Both are optional to Neogit and both are already installed, but they
      -- have to be declared: an unloaded lazy plugin is not on the runtimepath,
      -- so `require("diffview")` from inside Neogit would fail. Declaring them
      -- does not make them eager -- a dependency loads with its parent.
      "sindrets/diffview.nvim",
      "folke/snacks.nvim",
    },
    opts = {
      -- Its own tab page, so the editor's window layout survives being
      -- interrupted and closing it puts everything back exactly as it was.
      kind = "tab",
      -- "kitty" needs the kitty graphics protocol and this is an iTerm2 config
      -- so unicode box-drawing is the best that
      -- renders here. "ascii" is the fallback if the Nerd Font is missing.
      graph_style = "unicode",
      -- snacks.notifier already reports what Neogit is doing; the spinner
      -- repaints the status buffer on a timer to say the same thing.
      process_spinner = false,
      commit_editor = {
        -- A tab, not a split: with `show_staged_diff` the editor is a message
        -- buffer *plus* a diff buffer, and `staged_diff_split_kind` splits them
        -- inside this window. Making the window itself a split leaves both
        -- panes a few lines tall. A tab is the roomy JetBrains commit dialog:
        -- message on top, exactly what you are about to commit underneath.
        kind = "tab",
        show_staged_diff = true,
        staged_diff_split_kind = "split",
      },
      -- <C-s> as a *second* Submit key, in both modes. Neogit binds a mapping
      -- table's key through util.tbl_wrap (lib/buffer.lua:794), so a list of
      -- keys per action is supported and <c-c><c-c> survives untouched.
      --
      -- <C-s> rather than VSCode's <C-Enter>: iTerm2 without the kitty keyboard
      -- protocol cannot tell <C-CR> from <CR>, and this is an iTerm2 config.
      --
      -- The injected "# Commands:" block will not necessarily mention it --
      -- editor/init.lua:110-113 prints mapping[name][1], and that list's order
      -- is pairs() order over the merged config table. Which is why the winbar
      -- in config/autocmds.lua carries the hint that anyone actually reads.
      mappings = {
        commit_editor = { ["<c-s>"] = "Submit" },
        commit_editor_I = { ["<c-s>"] = "Submit" },
      },
      integrations = {
        -- `d` on a file reuses the diffview configured above, with
        -- enhanced_diff_hl and the diff3_mixed merge layout.
        diffview = true,
        snacks = true,
        telescope = false,
        fzf_lua = false,
        mini_pick = false,
      },
    },
  },

  -- Inline conflict resolution: the markers are highlighted as current/incoming
  -- blocks so a two-sided conflict never needs the 3-way diffview.
  --
  -- `default_mappings = false` because co/ct/cb would shadow the `c` operator's
  -- prefix in a conflicted buffer, adding a timeoutlen stall to `cw`.
  --
  -- The actions target `<Plug>(git-conflict-*)` rather than the plugin's own
  -- `:GitConflictChooseOurs` / `:GitConflict{Next,Prev}Conflict` commands, which
  -- are **broken upstream**: `set_commands()` builds them with a `<Plug>` *string*
  -- as the body (git-conflict.lua:503-511), and Vim runs a string body as an Ex
  -- command line, so every one of them fails with
  --   E492: Not an editor command: <80><fd>S(git-conflict-ours)
  -- Measured on this machine, not inferred. `:GitConflictListQf` and
  -- `:GitConflictRefresh` take function bodies and do work.
  {
    "akinsho/git-conflict.nvim",
    -- Detection reads the buffer's contents, so it must be loaded before the
    -- file is; a `keys` loader would mean no highlights until you pressed ]x.
    -- Same loader gitsigns and todo-comments already use, and a bare `nvim`
    -- fires neither event.
    event = { "BufReadPost", "BufNewFile" },
    opts = {
      default_mappings = false,
      default_commands = true,
      -- MUST stay false on Neovim 0.12: the plugin implements this by calling
      -- `vim.diagnostic.disable()` (git-conflict.lua:655), which 0.12 removed --
      -- it is nil here, so enabling this throws inside the plugin's own
      -- GitConflictDetected handler. The behaviour is worth having, so the
      -- autocmd below does it with the supported API instead.
      disable_diagnostics = false,
      list_opener = "copen",
      highlights = {
        current = "DiffText",
        incoming = "DiffAdd",
      },
    },
    config = function(_, opts)
      require("git-conflict").setup(opts)

      vim.keymap.set("n", "]x", "<Plug>(git-conflict-next-conflict)", { desc = "Next conflict" })
      vim.keymap.set("n", "[x", "<Plug>(git-conflict-prev-conflict)", { desc = "Previous conflict" })

      local group = vim.api.nvim_create_augroup("git-conflict-diagnostics", { clear = true })
      local diagnostics_before_conflict = {}

      -- The plugin fires these with no payload -- `nvim_exec_autocmds("User",
      -- { pattern = ... })` and nothing else (git-conflict.lua:408) -- so the
      -- buffer has to come from the current window, which is what the plugin's
      -- own handler does too.
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "GitConflictDetected",
        callback = function()
          local buf = vim.api.nvim_get_current_buf()

          -- A file full of <<<<<<< markers does not parse; every LSP and linter
          -- attached to it reports nonsense until the conflict is resolved.
          if diagnostics_before_conflict[buf] == nil then
            diagnostics_before_conflict[buf] = vim.diagnostic.is_enabled({ bufnr = buf })
          end
          vim.diagnostic.enable(false, { bufnr = buf })
        end,
      })

      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "GitConflictResolved",
        callback = function()
          local buf = vim.api.nvim_get_current_buf()

          local was_enabled = diagnostics_before_conflict[buf]
          diagnostics_before_conflict[buf] = nil
          if was_enabled ~= nil then
            vim.diagnostic.enable(was_enabled, { bufnr = buf })
          end
        end,
      })

      vim.api.nvim_create_autocmd("BufWipeout", {
        group = group,
        callback = function(event) diagnostics_before_conflict[event.buf] = nil end,
      })
    end,
  },
}

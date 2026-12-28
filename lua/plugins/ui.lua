-- Backs the statusline's live-preview button. Kept in its own module because the
-- preview actions drive the same toggle. Required in
-- lualine's `config` rather than here, for the reason gitbar_watch() is: this file
-- is read during startup, and a bare `nvim` should pay for neither.
local icons = require("config.icons")
local actions = require("config.actions")
local look = require("config.look")
local preview

local function filetype_label()
  local filetype = vim.bo.filetype

  if vim.bo.buftype ~= "" then
    return "" -- a tool window, whose filetype is a plugin's private name
  end
  if filetype == "" or not icons.enabled() then
    return filetype
  end

  local name = vim.api.nvim_buf_get_name(0)
  local icon = require("nvim-web-devicons").get_icon(vim.fs.basename(name), vim.fn.fnamemodify(name, ":e"), {
    default = true,
  })

  return icon and (icon .. " " .. filetype) or filetype
end

local function which_key_label(key)
  if icons.enabled() then
    return require("which-key.view").format(key)
  end

  return key
    :gsub("<[cC][rR]>", "Enter")
    :gsub("<[eE][sS][cC]>", "Escape")
    :gsub("<[bB][sS]>", "Backspace")
    :gsub("<[sS]pace>", "Space")
    :gsub("<[tT]ab>", "Tab")
    :gsub("<[cC]%-(.-)>", "Ctrl-%1")
    :gsub("<[mM]%-(.-)>", "Alt-%1")
    :gsub("<[dD]%-(.-)>", "Cmd-%1")
    :gsub("<[sS]%-(.-)>", "Shift-%1")
end

-- State behind the statusline's git widgets: the Commit button and the JetBrains
-- ↑2 ↓1 divergence counter.
--
-- lualine renders on every redraw, many times a second while scrolling, so the
-- component functions must do no work at all: they read these two cached fields
-- and nothing else. A synchronous `vim.fn.system("git rev-list ...")` in that
-- position costs ~11ms of blocked UI per keystroke, measured -- against 7.3us to
-- render the whole bar 1000 times from cache.
local gitbar = {
  text = "",
  ahead = 0,
  behind = 0,
  in_repo = false,
  pending = false,
  queued = false,
  generation = 0,
  checked = 0,
}

local GITBAR_THROTTLE_MS = 5000

local function gitbar_refresh(force)
  local now = vim.uv.now()

  if gitbar.pending then
    gitbar.queued = gitbar.queued or force
    return
  end
  if not force and now - gitbar.checked < GITBAR_THROTTLE_MS then
    return
  end

  gitbar.pending, gitbar.checked = true, now
  gitbar.generation = gitbar.generation + 1

  local cwd = vim.uv.cwd()
  local generation = gitbar.generation

  local function publish(field, value)
    if generation ~= gitbar.generation or gitbar.queued then
      return
    end
    -- These callbacks run in a fast event context: assigning to a Lua table is
    -- legal, calling into the API is not, so the redraw is scheduled.
    if gitbar[field] ~= value then
      gitbar[field] = value
      vim.schedule(function() vim.cmd.redrawstatus() end)
    end
  end

  -- Gates the button. `rev-list` below cannot stand in for this: it also fails
  -- inside a perfectly good repo whose branch has no upstream, so a repo you
  -- have not pushed yet would lose its button.
  vim.system(
    { "git", "rev-parse", "--is-inside-work-tree" },
    { cwd = cwd, text = true },
    function(out) publish("in_repo", out.code == 0 and vim.trim(tostring(out.stdout or "")) == "true") end
  )

  -- Left of the `...` is upstream-only (behind), right is HEAD-only (ahead).
  -- Exits non-zero outside a repo and on a branch with no upstream; both mean
  -- "nothing to show", which is what an empty string renders as.
  vim.system(
    { "git", "rev-list", "--left-right", "--count", "@{upstream}...HEAD" },
    { cwd = cwd, text = true },
    function(out)
      if generation ~= gitbar.generation then
        return
      end
      if gitbar.queued then
        gitbar.pending = false
        gitbar.queued = false
        gitbar.generation = gitbar.generation + 1
        vim.schedule(function() gitbar_refresh(true) end)
        return
      end

      local behind, ahead = tostring(out.stdout or ""):match("(%d+)%s+(%d+)")
      local parts = {}

      if out.code ~= 0 or not ahead then
        behind, ahead = "0", "0"
      end

      if ahead ~= "0" then
        parts[#parts + 1] = "↑" .. ahead
      end
      if behind ~= "0" then
        parts[#parts + 1] = "↓" .. behind
      end

      gitbar.pending = false
      -- Kept as numbers too: the click handler needs to know which way the
      -- branch has moved, not just how it reads.
      gitbar.ahead, gitbar.behind = tonumber(ahead), tonumber(behind)
      publish("text", table.concat(parts, " "))

      if gitbar.queued then
        gitbar.queued = false
        vim.schedule(function() gitbar_refresh(true) end)
      end
    end
  )
end

-- No polling timer: nothing moves this state without one of these firing, and a
-- timer would keep waking a backgrounded editor to shell out to git.
local function gitbar_watch()
  local group = vim.api.nvim_create_augroup("lualine-gitbar", { clear = true })

  vim.api.nvim_create_autocmd({ "FocusGained", "BufWritePost" }, {
    group = group,
    callback = function() gitbar_refresh(false) end,
  })

  -- Forced: a new cwd is a different repository (or none), so the button has to
  -- appear or disappear now rather than up to a throttle window later.
  vim.api.nvim_create_autocmd("DirChanged", {
    group = group,
    callback = function() gitbar_refresh(true) end,
  })

  -- Fired by config/git.lua after every git command it runs.
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "GitChanged",
    callback = function() gitbar_refresh(true) end,
  })

  gitbar_refresh(true)
end

-- The tool window bar, JetBrains style: names along the bottom, click to toggle.
-- All of them share one pill.
local tool_windows = { "Run", "Debug", "Tests", "Problems", "Terminal" }
local function tool_window_button(name)
  local side = name == tool_windows[1] and "left" or name == tool_windows[#tool_windows] and "right" or "middle"
  return {
    function()
      local before, after = side == "left" and "" or " ", side == "right" and "" or " "
      return look.pill(before .. name .. after, "Soft", side)
    end,
    on_click = function() actions.run("Window: " .. name) end,
    -- A narrow terminal needs the room for the file name.
    cond = function() return vim.o.columns >= 130 end,
  }
end

local mode_pills = {
  i = "Insert",
  v = "Visual",
  V = "Visual",
  ["\22"] = "Visual",
  s = "Visual",
  R = "Replace",
  c = "Command",
  t = "Terminal",
}

local function mode_pill(text) return look.pill(text, mode_pills[vim.fn.mode()] or "Normal") end

return {
  {
    "nvim-tree/nvim-web-devicons",
    lazy = true,
  },

  -- Statusline. Also restores the mode indicator hidden by `showmode = false`.
  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      options = {
        -- The bar itself is empty space; the pills bring their own colours.
        theme = function()
          local plain =
            { fg = ("#%06x"):format(vim.api.nvim_get_hl(0, { name = "LookMuted" }).fg or 0x7a7e85), bg = "NONE" }
          return { normal = { a = plain, b = plain, c = plain } }
        end,
        globalstatus = true,
        component_separators = "",
        section_separators = "",
        disabled_filetypes = {
          statusline = { "snacks_dashboard" },
        },
      },
      sections = {
        lualine_a = { { "mode", fmt = mode_pill } },
        lualine_b = {
          -- Opens the Commit window. Hidden outside a git repo, where clicking it
          -- could only ever fail. `cond` is a plain read of the cache; see `gitbar`.
          {
            function() return look.pill(icons.get("󰊢 ", "") .. "Commit", "Soft") end,
            cond = function() return gitbar.in_repo end,
            on_click = function() require("config.git").commit() end,
          },
          {
            "branch",
            icon = "\u{e0a0}",
            -- Clickable, like the branch widget in the JetBrains status bar.
            -- lualine wraps the component in a `%<n>@...@` click label, which
            -- only resolves because `mouse = "a"` is set in options.lua.
            on_click = function() require("config.git").branches() end,
          },
          -- Divergence from upstream. Both `cond` and the body are pure reads of
          -- the cache above; the git call happens on the autocmds in
          -- gitbar_watch(), never here. See the comment on `gitbar`.
          --
          -- Clicking does what the arrow is telling you: ↑ pushes, ↓ pulls. With
          -- both, pulling comes first, because the push would be rejected.
          {
            function() return gitbar.text end,
            cond = function() return gitbar.text ~= "" end,
            on_click = function()
              local git = require("config.git")
              if gitbar.behind > 0 then
                git.pull()
              else
                git.push()
              end
            end,
          },
          {
            "diff",
            symbols = { added = "+", modified = "~", removed = "-" },
          },
        },
        lualine_c = {
          {
            "filename",
            path = 1,
            symbols = { modified = "●", readonly = "read-only" },
            cond = function() return vim.bo.buftype == "" end,
          },
          {
            "diagnostics",
            symbols = { error = "● ", warn = "▲ ", info = "■ ", hint = "◆ " },
          },
        },
        lualine_x = {
          -- Run-in-browser button, on the buffers the preview server can serve.
          -- 󰖟 starts it, 󰓛 stops it; both glyphs come from the same U+F0000
          -- material-design block as the 󰊢 and 󰉋 buttons. The port is shown while
          -- it is up so the URL is guessable without opening the browser again.
          --
          -- `cond` and the body are cheap reads -- see the comments in
          -- config.preview on why neither may require("livepreview") itself.
          {
            function()
              local label = preview.running() and ("Live :" .. preview.port) or "Live"

              return icons.get(preview.running() and "󰓛 " or "󰖟 ", "") .. label
            end,
            cond = function() return preview.previewable() end,
            color = function() return preview.running() and "DiagnosticOk" or nil end,
            on_click = function() preview.toggle() end,
          },
          -- Today's Hackatime total, refreshed from wakatime-cli at most once a
          -- minute. The __wakatime_statusline tag is what the plugin looks for
          -- before injecting its own copy of this component -- finding ours, it
          -- leaves the section alone instead of calling lualine.setup() again at
          -- runtime. `cond` reads package.loaded rather than requiring the module,
          -- so the statusline never drags it in ahead of VeryLazy. A failed refresh
          -- writes only to stderr, so the component simply empties.
          {
            function()
              local status = require("wakatime").statusline()

              return status ~= "" and (icons.get("󱑆 ", "") .. status) or ""
            end,
            cond = function() return package.loaded.wakatime ~= nil end,
            __wakatime_statusline = true,
          },
          -- Active LSP clients for the current buffer.
          {
            function()
              local clients = vim.lsp.get_clients({ bufnr = 0 })
              if #clients == 0 then
                return ""
              end

              local names = vim.tbl_map(function(client) return client.name end, clients)

              table.sort(names)
              return " " .. table.concat(names, ", ")
            end,
            cond = function() return vim.bo.buftype == "" end,
          },
          filetype_label,
        },
        lualine_y = vim.tbl_map(tool_window_button, tool_windows),
        lualine_z = { { "location", fmt = function(text) return look.pill(vim.trim(text), "Active") end } },
      },
      extensions = { "lazy", "man", "quickfix" },
    },
    config = function(_, opts)
      -- Byte-for-byte what lazy's implicit config does, so the vim-wakatime
      -- component interplay is unaffected -- the watchers are the only addition,
      -- and they are registered here rather than in `init` so a bare `nvim`
      -- pays nothing for them: lualine is VeryLazy, and so is this.
      preview = require("config.preview")

      require("lualine").setup(opts)
      gitbar_watch()
    end,
  },

  -- The command line, search and yes/no questions, in a box in the middle.
  {
    "rachartier/tiny-cmdline.nvim",
    lazy = false,
    opts = {
      width = { value = "60%", min = 40, max = 88 },
      position = { x = "50%", y = "25%" },
      native_types = {},
      native_dialogs = false,
      stack_dialog = true,
      title = {
        enabled = true,
        pos = "left",
        formats = {
          { type = "/", title = " Find in file " },
          { type = "?", title = " Find in file " },
          { type = ":", pattern = "^%%s/", title = " Replace in file " },
          { type = ":", title = " Command " },
          { title = " Input " },
        },
      },
    },
  },

  -- The cursor glides instead of jumping.
  {
    "sphamba/smear-cursor.nvim",
    event = "VeryLazy",
    opts = function()
      return {
        enabled = look.animate,
        stiffness = 0.8,
        trailing_stiffness = 0.6,
        damping = 0.95,
        distance_stop_animating = 0.5,
        time_interval = 10,
        -- Typing should feel instant.
        smear_insert_mode = false,
        -- The command line is a floating box, which the plugin looks for at the bottom.
        smear_to_cmd = false,
        -- What to fade into when the background has no colour to read.
        transparent_bg_fallback_color = "#1e1f22",
      }
    end,
  },

  -- Breadcrumbs in the winbar: path > Class > method, clickable and navigable.
  {
    "Bekaboo/dropbar.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      -- Dropbar's icon-disable path replaces its providers with blank tables,
      -- and upstream has no supported way to restore them at runtime. Keep the
      -- breadcrumbs font-safe in both modes rather than maintain plugin internals.
      icons = { enable = false, ui = { bar = { separator = " › ", extends = "…" } } },
      bar = {
        -- Keep the winbar out of special buffers, and off windows whose winbar
        -- already holds buttons (config/git.lua).
        enable = function(buf, win, _)
          if
            not vim.api.nvim_buf_is_valid(buf)
            or not vim.api.nvim_win_is_valid(win)
            or vim.fn.win_gettype(win) ~= ""
            or vim.wo[win].winbar ~= ""
            or vim.bo[buf].ft == "help"
            or vim.bo[buf].ft == "gitcommit"
          then
            return false
          end

          return vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= ""
        end,
      },
    },
  },

  -- Sticky scroll: pin the enclosing function/class signature to the top.
  {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPost", "BufNewFile" },
    opts = {
      max_lines = 3,
      multiline_threshold = 1,
      trim_scope = "outer",
    },
  },

  -- Shows what can follow g, z, [, ] and Ctrl+W. IDE actions are found by name
  -- instead, with Find Action.
  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts = {
      preset = "modern",
      delay = function(ctx) return ctx.plugin and 0 or 300 end,
      -- Automatic mapping icons are setup-time state. Keep them font-safe and
      -- resolve only special-key labels dynamically when the popup is rendered.
      icons = { mappings = false },
      replace = { key = { which_key_label } },
      spec = {
        { "[", group = "previous" },
        { "]", group = "next" },
        { "g", group = "go to" },
      },
    },
  },
}

local icons = require("config.icons")

return {
  {
    "saghen/blink.cmp",
    event = { "InsertEnter", "CmdlineEnter" },
    -- Read by blink's own snippet source; Neovim expands them natively.
    dependencies = { "rafamadriz/friendly-snippets" },
    -- Tagged releases ship a prebuilt Rust fuzzy matcher, downloaded on first
    -- run, so no build step and no Rust toolchain are required. If the download
    -- is unavailable on some platform, set `fuzzy.implementation = "lua"` below.
    version = "*",
    ---@module 'blink.cmp'
    ---@type blink.cmp.Config
    opts = {
      -- super-tab preset: <Tab> accepts, <Tab>/<S-Tab> cycle and jump snippet
      -- placeholders, <C-space> menu/docs, <C-e> hide, <C-k> signature help.
      -- Matches what JetBrains does, unlike the vim-native <C-y>.
      keymap = { preset = "super-tab" },
      appearance = {
        nerd_font_variant = "mono",
      },
      -- Parameter hints, equivalent to JetBrains Ctrl+P.
      signature = {
        enabled = true,
        window = { border = "rounded" },
      },
      completion = {
        -- JetBrains shows documentation alongside the completion list by default.
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
          window = { border = "rounded" },
        },
        menu = {
          border = "rounded",
          draw = {
            columns = { { "label", "label_description", gap = 1 }, { "kind_icon" } },
            components = {
              kind_icon = {
                text = function(ctx)
                  local value = icons.enabled() and ctx.kind_icon or ctx.kind

                  return value .. ctx.icon_gap
                end,
              },
            },
            treesitter = { "lsp" },
          },
        },
        ghost_text = { enabled = true },
      },
      sources = {
        default = { "lsp", "path", "snippets", "buffer" },
      },
      -- Finally wires up cmdline completion, which cmp-cmdline was installed
      -- for but never configured.
      cmdline = {
        enabled = true,
        keymap = { preset = "cmdline" },
        completion = {
          menu = { auto_show = true },
          list = { selection = { preselect = false, auto_insert = true } },
        },
      },
      fuzzy = { implementation = "rust" },
    },
    opts_extend = { "sources.default" },
  },

  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    opts = {
      check_ts = true,
    },
  },
}

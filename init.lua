-- Shortcuts are JetBrains-style (lua/config/actions.lua), so there are no leader
-- menus. Some plugins still read these.
vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

require("config.icons").setup()
require("config.options")
require("config.look").setup()
require("config.dialog").setup()
require("config.keymaps")
require("config.actions").setup()
require("config.tabs").setup()
require("config.folder").setup()
require("config.autocmds")
require("config.git").setup()
require("config.files").setup()
require("config.pointer").setup()
require("config.browser").setup()
require("config.python")

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
local uv = vim.uv or vim.loop

if not uv.fs_stat(lazypath) then
  local output = vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "--branch=stable",
    "https://github.com/folke/lazy.nvim.git",
    lazypath,
  })

  if vim.v.shell_error ~= 0 then
    error("Failed to install lazy.nvim:\n" .. output)
  end
end

vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
  spec = {
    { import = "plugins" },
  },
  install = { colorscheme = { "jetbrains-dark", "habamax" } },
  -- No plugin here uses luarocks; skip the hererocks bootstrap.
  rocks = { enabled = false },
  checker = {
    enabled = true,
    notify = false,
  },
  change_detection = {
    notify = false,
  },
  performance = {
    rtp = {
      -- netrw, and `dir` from Neovim 0.13, are replaced by the snacks explorer; the rest are archive and
      -- tutorial helpers this config never uses.
      disabled_plugins = {
        "dir",
        "gzip",
        "netrwPlugin",
        "rplugin",
        "tarPlugin",
        "tohtml",
        "tutor",
        "zipPlugin",
      },
    },
  },
})

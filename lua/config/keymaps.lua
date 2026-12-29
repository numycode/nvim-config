-- Vim-style motions and small fixes. IDE commands and their shortcuts are in
-- lua/config/actions.lua.
local keymap = vim.keymap.set

local function opts(desc) return { desc = desc, silent = true } end

local function diagnostic_jump(count)
  return function() vim.diagnostic.jump({ count = count, float = true }) end
end

keymap("n", "<Esc>", "<cmd>nohlsearch<CR>", opts("Clear search highlight"))

keymap("n", "]d", diagnostic_jump(1), opts("Next diagnostic"))
keymap("n", "[d", diagnostic_jump(-1), opts("Previous diagnostic"))
keymap(
  "n",
  "]e",
  function() vim.diagnostic.jump({ count = 1, severity = vim.diagnostic.severity.ERROR, float = true }) end,
  opts("Next error")
)
keymap(
  "n",
  "[e",
  function() vim.diagnostic.jump({ count = -1, severity = vim.diagnostic.severity.ERROR, float = true }) end,
  opts("Previous error")
)

keymap("n", "]]", function() Snacks.words.jump(vim.v.count1) end, opts("Next reference"))
keymap("n", "[[", function() Snacks.words.jump(-vim.v.count1) end, opts("Previous reference"))

-- Keep the cursor centred while searching.
keymap("n", "n", "nzzzv", opts("Next search result"))
keymap("n", "N", "Nzzzv", opts("Previous search result"))

keymap("v", "<", "<gv", opts("Indent left"))
keymap("v", ">", ">gv", opts("Indent right"))
keymap("v", "J", ":m '>+1<CR>gv=gv", opts("Move selection down"))
keymap("v", "K", ":m '<-2<CR>gv=gv", opts("Move selection up"))

-- Paste over a selection without clobbering the unnamed register.
keymap("v", "p", '"_dP', opts("Paste without yanking"))

-- Use "x" as delete in Visual
keymap("x", "<BS>", '"_d', opts("Delete selection"))

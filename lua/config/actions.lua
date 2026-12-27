-- Every IDE command, in one table. It drives four things, so they cannot drift
-- apart: the JetBrains shortcuts, Find Action / Search Everywhere, the clickable
-- buttons in the bars, and the right-click menu.
--
-- A shortcut is optional. A terminal cannot always send one, and an action
-- without one is still reachable by name.
local M = {}

local override = (vim.env.NVIM_KEYMAP or ""):lower()

M.mac = override == "mac" or (override ~= "linux" and vim.fn.has("mac") == 1)

local function mode() return vim.api.nvim_get_mode().mode end

local function is_visual(value) return value:match("^[vV\22]") ~= nil end

--- Type `keys` as the user would, from normal mode if we are inserting.
local function feed(keys)
  local prefix = mode():match("^i") and "<Esc>" or ""
  vim.api.nvim_feedkeys(vim.keycode(prefix .. keys), "m", false)
end

local function keys(value)
  return function() feed(value) end
end

local function cmd(value)
  return function() vim.cmd(value) end
end

--- Call `require(module)[path](...)` when the action runs, so that building the
--- table loads no plugin.
local function call(module, path, ...)
  local args = { ... }
  return function()
    local target = require(module)
    for part in path:gmatch("[^.]+") do
      target = target[part]
    end
    return target(unpack(args))
  end
end

local function pick(source, opts)
  return function() Snacks.picker[source](opts) end
end

local function toggle(name, ...)
  local args = { ... }
  return function() Snacks.toggle[name](unpack(args)):toggle() end
end

local function octo(args) return cmd("Octo " .. args) end

--- refactoring.nvim returns the operator keys to type rather than acting itself.
local function refactor(name)
  return function()
    if name:match("^extract") and not is_visual(mode()) then
      vim.notify("Select the code to extract first", vim.log.levels.WARN, { title = "Refactor" })
      return
    end
    vim.api.nvim_feedkeys(require("refactoring")[name](), "n", false)
  end
end

local function optimize_imports()
  if vim.bo.filetype == "python" then
    require("conform").format({ async = true, formatters = { "ruff_organize_imports" } })
    return
  end
  vim.lsp.buf.code_action({ context = { only = { "source.organizeImports" }, diagnostics = {} }, apply = true })
end

local function duplicate()
  if is_visual(mode()) then
    vim.cmd.normal({ vim.keycode("<Esc>"), bang = true })
    vim.cmd("'<,'>copy '>")
  else
    vim.cmd("copy .")
  end
end

local function move_lines(down)
  return function()
    if is_visual(mode()) then
      feed(down and ":m '>+1<CR>gv=gv" or ":m '<-2<CR>gv=gv")
    else
      vim.cmd("silent! move " .. (down and ".+1" or ".-2"))
    end
  end
end

local function comment()
  -- No bang: `gc` is itself a mapping.
  vim.cmd.normal(is_visual(mode()) and "gc" or "gcc")
end

local function find_in_files()
  if is_visual(mode()) then
    Snacks.picker.grep_word()
  else
    Snacks.picker.grep()
  end
end

local function replace_in_files()
  local far = require("grug-far")
  if is_visual(mode()) then
    far.with_visual_selection()
  else
    far.open()
  end
end

local function conditional_breakpoint()
  vim.ui.input({ prompt = "Break when: " }, function(condition)
    if condition and condition ~= "" then
      require("dap").set_breakpoint(condition)
    end
  end)
end

local function log_breakpoint()
  vim.ui.input({ prompt = "Log message, {expression} is evaluated: " }, function(message)
    if message and message ~= "" then
      require("dap").set_breakpoint(nil, nil, message)
    end
  end)
end

local function toggle_explorer()
  -- Snacks.picker.get() leaves out closed pickers, so a hit means it is open.
  local explorer = Snacks.picker.get({ source = "explorer" })[1]
  if explorer then
    explorer:close()
  else
    Snacks.explorer()
  end
end

local function hide_tool_windows()
  local explorer = Snacks.picker.get({ source = "explorer" })[1]
  if explorer then
    explorer:close()
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
      if vim.bo[vim.api.nvim_win_get_buf(win)].buftype ~= "" then
        pcall(vim.api.nvim_win_close, win, false) -- fails on the last window, which should stay
      end
    end
  end
end

-- Terminals also need these, or the key that opened one could not close it.
local everywhere = { "n", "x", "i", "t" }

-- { name, run, keys = both systems, linux = , mac = , mode = }
-- On a Mac, Option stands in for Command: terminals keep Command for themselves.
M.list = {
  { "Search: Everywhere", function() M.search_everywhere() end, keys = "<Space><Space>", mode = "n" },
  { "Search: Find action", function() M.palette() end, linux = "<C-S-a>", mac = "<M-A>" },
  { "Search: Find in file", keys("/"), linux = "<C-f>", mac = "<M-f>", mode = { "n", "i" } },
  { "Search: Replace in file", keys(":%s/"), linux = "<C-r>", mac = "<M-r>", mode = "n" },
  { "Search: Find in files", find_in_files, linux = "<C-S-f>", mac = "<M-F>" },
  { "Search: Replace in files", replace_in_files, linux = "<C-S-r>", mac = "<M-R>" },
  { "Search: Next match", keys("n"), linux = "<F3>", mac = "<M-g>", mode = "n" },
  { "Search: Previous match", keys("N"), linux = "<S-F3>", mac = "<M-G>", mode = "n" },
  { "Search: Lines in this file", pick("lines") },
  { "Search: Open files only", pick("grep_buffers") },
  { "Search: Resume last search", pick("resume") },
  { "Search: Search history", pick("search_history") },
  { "Search: Help pages", pick("help") },
  { "Search: Vim keymaps", pick("keymaps") },
  { "Search: Vim commands", pick("commands") },
  { "Search: Command history", pick("command_history") },

  { "Go to: File", pick("files"), linux = "<C-S-n>", mac = "<M-O>" },
  { "Go to: Class or symbol", pick("lsp_workspace_symbols"), linux = { "<C-n>", "<C-M-S-n>" }, mac = "<M-o>" },
  { "Go to: Symbol in this file", pick("lsp_symbols"), keys = "<C-F12>" },
  { "Go to: Recent files", pick("recent"), linux = "<C-e>", mac = "<M-e>" },
  { "Go to: Recent locations", pick("jumps"), linux = "<C-S-e>", mac = "<M-E>" },
  { "Go to: Open files", pick("buffers") },
  { "Go to: Declaration", pick("lsp_definitions"), linux = "<C-b>", mac = "<M-b>" },
  { "Go to: Implementation", pick("lsp_implementations"), keys = "<C-M-b>" },
  { "Go to: Type declaration", pick("lsp_type_definitions"), linux = "<C-S-b>", mac = "<M-B>" },
  { "Go to: Find usages", pick("lsp_references"), keys = "<M-F7>" },
  { "Go to: Callers", pick("lsp_incoming_calls"), keys = "<C-M-h>" },
  { "Go to: Line", keys(":"), linux = "<C-g>", mac = "<M-l>", mode = "n" },
  { "Go to: Back", keys("<C-o>"), keys = "<C-M-Left>", mode = "n" },
  { "Go to: Forward", keys("<C-i>"), keys = "<C-M-Right>", mode = "n" },
  { "Go to: Next function", keys("]f"), linux = "<M-Down>", mac = "<C-Down>", mode = "n" },
  { "Go to: Previous function", keys("[f"), linux = "<M-Up>", mac = "<C-Up>", mode = "n" },
  { "Go to: Next problem", function() vim.diagnostic.jump({ count = 1, float = true }) end, keys = "<F2>" },
  { "Go to: Previous problem", function() vim.diagnostic.jump({ count = -1, float = true }) end, keys = "<S-F2>" },
  { "Go to: Navigation bar", call("dropbar.api", "pick"), keys = "<M-Home>" },
  { "Go to: Marks", pick("marks") },
  { "Go to: TODOs", cmd("Trouble todo toggle") },

  { "File: New", cmd("enew"), linux = "<M-Insert>" },
  { "File: Open folder", call("config.folder", "open") },
  { "File: Recent projects", pick("projects") },
  { "File: Save", cmd("write"), linux = "<C-s>", mac = "<M-s>", mode = { "n", "x", "i" } },
  { "File: Rename file", function() Snacks.rename.rename_file() end },
  { "File: Close tab", function() Snacks.bufdelete() end, linux = "<C-F4>", mac = "<M-w>" },
  { "File: Close other tabs", function() Snacks.bufdelete.other() end },
  { "File: Pin tab", cmd("BufferLineTogglePin") },
  { "File: Next tab", cmd("BufferLineCycleNext"), linux = "<M-Right>", mac = "<M-}>", mode = "n" },
  { "File: Previous tab", cmd("BufferLineCyclePrev"), linux = "<M-Left>", mac = "<M-{>", mode = "n" },
  {
    "File: Settings (this config)",
    function() Snacks.picker.files({ cwd = vim.fn.stdpath("config") }) end,
    linux = "<C-M-s>",
    mac = "<M-,>",
  },
  { "File: Restore session", call("persistence", "load") },
  { "File: Restore last session", call("persistence", "load", { last = true }) },
  { "File: Do not save this session", call("persistence", "stop") },
  { "File: Plugins", cmd("Lazy") },
  { "File: Language servers and tools", cmd("Mason") },
  { "File: Quit", cmd("quitall") },

  { "Edit: Undo", cmd("undo"), linux = "<C-z>", mac = "<M-z>", mode = { "n", "i" } },
  -- U as well: older terminals send Ctrl+Shift+Z as plain Ctrl+Z.
  { "Edit: Redo", cmd("redo"), linux = { "<C-S-z>", "U" }, mac = { "<M-Z>", "U" }, mode = "n" },
  -- Not typed through keys(): Ctrl+C also interrupts, which discards queued keys.
  { "Edit: Copy", cmd('normal! "+y'), linux = "<C-c>", mac = "<M-c>", mode = "x" },
  { "Edit: Cut", keys('"+d'), linux = "<C-x>", mac = "<M-x>", mode = "x" },
  {
    "Edit: Paste",
    function() vim.api.nvim_paste(vim.fn.getreg("+"), false, -1) end,
    linux = "<C-v>",
    mac = "<M-v>",
    mode = "i",
  },
  { "Edit: Clipboard history", pick("registers"), linux = "<C-S-v>", mac = "<M-V>" },
  { "Edit: Undo history", pick("undo") },
  { "Edit: Select all", keys("ggVG"), linux = "<C-a>", mac = "<M-a>", mode = "n" },
  { "Edit: Duplicate line or selection", duplicate, linux = "<C-d>", mac = "<M-d>" },
  { "Edit: Delete line", keys('"_dd'), linux = "<C-y>", mode = "n" },
  { "Edit: Join lines", keys("J"), keys = "<C-S-j>", mode = "n" },
  { "Edit: Start new line", keys("o"), keys = "<S-CR>", mode = { "n", "i" } },
  { "Edit: Move line down", move_lines(true), keys = "<M-S-Down>", linux = "<C-S-Down>" },
  { "Edit: Move line up", move_lines(false), keys = "<M-S-Up>", linux = "<C-S-Up>" },
  -- Older terminals send Ctrl+/ as Ctrl+_.
  { "Edit: Comment line", comment, linux = { "<C-/>", "<C-_>" }, mac = "<M-/>" },
  { "Edit: Extend selection", function() M.select(true) end, linux = "<C-w>", mac = "<M-Up>", mode = "x" },
  { "Edit: Shrink selection", function() M.select(false) end, linux = "<C-S-w>", mac = "<M-Down>", mode = "x" },
  { "Edit: Surround", function() feed(is_visual(mode()) and "S" or "ysiw") end, keys = "<C-M-t>", mode = { "n", "x" } },
  {
    "Edit: Add next occurrence",
    call("multicursor-nvim", "matchAddCursor", 1),
    linux = "<M-j>",
    mac = "<C-g>",
    mode = { "n", "x" },
  },
  {
    "Edit: Skip next occurrence",
    call("multicursor-nvim", "matchSkipCursor", 1),
    linux = "<M-J>",
    mode = { "n", "x" },
  },
  {
    "Edit: Select all occurrences",
    call("multicursor-nvim", "matchAllAddCursors"),
    linux = "<C-M-S-j>",
    mac = "<C-M-g>",
    mode = { "n", "x" },
  },
  { "Edit: Add cursor below", call("multicursor-nvim", "lineAddCursor", 1), linux = "<C-Down>", mode = { "n", "x" } },
  { "Edit: Add cursor above", call("multicursor-nvim", "lineAddCursor", -1), linux = "<C-Up>", mode = { "n", "x" } },
  { "Edit: Cursor on each selected line", call("multicursor-nvim", "splitCursors") },
  { "Edit: Toggle fold", keys("za"), linux = "<C-.>", mac = "<M-.>", mode = "n" },

  { "Code: Show actions", function() vim.lsp.buf.code_action() end, keys = "<M-CR>" },
  { "Code: Quick documentation", function() vim.lsp.buf.hover() end, linux = "<C-q>", mac = "<F1>", mode = "n" },
  {
    "Code: Parameter info",
    function() vim.lsp.buf.signature_help() end,
    linux = "<C-p>",
    mac = "<M-p>",
    mode = { "n", "i" },
  },
  { "Code: Reformat", call("conform", "format", { async = true }), keys = "<C-M-l>" },
  { "Code: Optimize imports", optimize_imports, keys = "<C-M-o>" },
  { "Code: Problem details", vim.diagnostic.open_float },
  {
    "Code: Swap parameter with next",
    function() require("nvim-treesitter-textobjects.swap").swap_next("@parameter.inner") end,
  },
  {
    "Code: Swap parameter with previous",
    function() require("nvim-treesitter-textobjects.swap").swap_previous("@parameter.inner") end,
  },
  { "Code: Install language support", call("config.languages", "install") },
  { "Code: Python interpreter", cmd("PythonVenv") },
  { "Code: Python sync dependencies (uv)", cmd("UvSync") },
  { "Code: Python inspect project (Ruff)", cmd("RuffCheck") },

  { "Refactor: Refactor this", call("refactoring", "select_refactor"), linux = "<C-M-S-t>", mac = "<C-t>" },
  { "Refactor: Rename", function() vim.lsp.buf.rename() end, keys = "<S-F6>" },
  { "Refactor: Extract variable", refactor("extract_var"), keys = "<C-M-v>", mode = { "n", "x" } },
  -- Not JetBrains' Ctrl+Alt+M: a terminal sends that as Alt+Enter.
  { "Refactor: Extract function", refactor("extract_func"), keys = "<C-M-f>", mode = { "n", "x" } },
  { "Refactor: Inline variable", refactor("inline_var"), keys = "<C-M-n>", mode = "n" },
  { "Refactor: Inline function", refactor("inline_func") },

  { "Run: Run", call("config.run", "run"), linux = "<S-F10>", mac = "<C-r>" },
  { "Run: Choose configuration", call("config.run", "choose"), linux = "<M-S-F10>", mac = "<C-M-r>" },
  { "Run: Debug", call("config.run", "debug"), linux = "<S-F9>", mac = "<C-d>" },
  { "Run: Stop", call("config.run", "stop"), keys = "<C-F2>" },

  { "Debug: Toggle breakpoint", call("dap", "toggle_breakpoint"), keys = "<C-F8>" },
  { "Debug: Conditional breakpoint", conditional_breakpoint, keys = "<C-S-F8>" },
  { "Debug: Log message breakpoint", log_breakpoint },
  { "Debug: Remove all breakpoints", call("dap", "clear_breakpoints") },
  { "Debug: Resume", call("dap", "continue"), keys = "<F9>" },
  { "Debug: Step over", call("dap", "step_over"), keys = "<F8>" },
  { "Debug: Step into", call("dap", "step_into"), keys = "<F7>" },
  { "Debug: Step out", call("dap", "step_out"), keys = "<S-F8>" },
  { "Debug: Run to cursor", call("dap", "run_to_cursor"), keys = "<M-F9>" },
  { "Debug: Evaluate expression", call("dap-view", "hover"), keys = "<M-F8>" },
  { "Debug: Add to watches", call("dap-view", "add_expr") },

  { "Test: Run nearest", call("neotest", "run.run"), linux = "<C-S-F10>", mac = "<C-S-r>" },
  {
    "Test: Debug nearest",
    function() require("neotest").run.run({ strategy = "dap" }) end,
    linux = "<C-S-F9>",
    mac = "<C-S-d>",
  },
  { "Test: Run this file", function() require("neotest").run.run(vim.api.nvim_buf_get_name(0)) end },
  { "Test: Run all", function() require("neotest").run.run(vim.fn.getcwd()) end },
  { "Test: Rerun last", call("neotest", "run.run_last") },
  { "Test: Stop", call("neotest", "run.stop") },
  { "Test: Show output", function() require("neotest").output.open({ enter = true }) end },

  { "Git: Commit", call("config.git", "commit"), linux = { "<C-k>", "<M-0>" }, mac = { "<M-k>", "<M-0>" } },
  -- "pushremote", not "upstream": pushing to `@{upstream}` fails on a branch
  -- that was never pushed. This variant sets the upstream.
  { "Git: Push", function() require("neogit").action("push", "to_pushremote")() end, linux = "<C-S-k>", mac = "<M-K>" },
  { "Git: Pull", function() require("neogit").action("pull", "from_pushremote")() end, linux = "<C-t>", mac = "<M-t>" },
  { "Git: Menu", function() M.palette("Git") end, keys = "<M-`>" },
  { "Git: How do I commit?", call("config.git", "cheatsheet") },
  { "Git: Branches", pick("git_branches") },
  { "Git: History", cmd("Neogit log") },
  { "Git: History of this file", cmd("DiffviewFileHistory %") },
  { "Git: History of this line", pick("git_log_line") },
  { "Git: Search commits", pick("git_log") },
  { "Git: Review all changes", cmd("DiffviewOpen") },
  { "Git: Close review", cmd("DiffviewClose") },
  { "Git: Changed files", pick("git_status") },
  { "Git: Stashes", pick("git_stash") },
  { "Git: Next change", keys("]h"), keys = "<C-M-S-Down>", mode = "n" },
  { "Git: Previous change", keys("[h"), keys = "<C-M-S-Up>", mode = "n" },
  { "Git: Preview this change", call("gitsigns", "preview_hunk_inline") },
  { "Git: Stage this change", function() M.hunk("stage_hunk") end },
  { "Git: Discard this change", function() M.hunk("reset_hunk") end, keys = "<C-M-z>" },
  { "Git: Stage this file", call("gitsigns", "stage_buffer") },
  { "Git: Compare this file with the last commit", call("gitsigns", "diffthis") },
  { "Git: Who changed this line", function() require("gitsigns").blame_line({ full = true }) end },
  { "Git: Annotate", call("gitsigns", "blame") },
  { "Git: Next conflict", keys("<Plug>(git-conflict-next-conflict)") },
  { "Git: Conflict, keep mine", keys("<Plug>(git-conflict-ours)") },
  { "Git: Conflict, keep theirs", keys("<Plug>(git-conflict-theirs)") },
  { "Git: Conflict, keep both", keys("<Plug>(git-conflict-both)") },
  { "Git: Conflict, keep neither", keys("<Plug>(git-conflict-none)") },
  { "Git: List conflicts", cmd("GitConflictListQf") },
  { "Git: LazyGit", function() Snacks.lazygit() end },
  { "GitHub: Open this file in browser", function() Snacks.gitbrowse() end },
  { "GitHub: Pull requests", octo("pr list") },
  { "GitHub: Search pull requests", octo("pr search") },
  { "GitHub: Create pull request", octo("pr create") },
  { "GitHub: Issues", octo("issue list") },
  { "GitHub: Search issues", octo("issue search") },
  { "GitHub: Start review", octo("review start") },
  { "GitHub: Resume review", octo("review resume") },
  { "GitHub: Notifications", octo("notification list") },

  { "Window: Project", toggle_explorer, keys = "<M-1>", mode = everywhere },
  { "Window: Run", function() require("overseer").toggle() end, keys = "<M-4>", mode = everywhere },
  { "Window: Debug", call("dap-view", "toggle"), keys = "<M-5>", mode = everywhere },
  { "Window: Problems", cmd("Trouble diagnostics toggle"), keys = "<M-6>", mode = everywhere },
  { "Window: Structure", cmd("AerialToggle!"), keys = "<M-7>", mode = everywhere },
  { "Window: Tests", call("neotest", "summary.toggle"), keys = "<M-8>", mode = everywhere },
  { "Window: Git", cmd("Neogit"), keys = "<M-9>", mode = everywhere },
  { "Window: Terminal", function() Snacks.terminal.toggle() end, keys = "<M-F12>", mode = everywhere },
  { "Window: Hide tool windows", hide_tool_windows, linux = "<C-S-F12>", mac = "<M-S-F12>", mode = everywhere },
  { "Window: Notifications", function() Snacks.notifier.show_history() end },
  { "Window: Quickfix list", cmd("Trouble qflist toggle") },
  { "Window: Split right", cmd("vsplit") },
  { "Window: Split down", cmd("split") },
  { "Window: Close split", cmd("close") },

  { "View: Color scheme", pick("colorschemes") },
  { "View: Toggle icons", function() require("config.icons").toggle() end },
  { "View: Toggle inlay hints", toggle("inlay_hints") },
  { "View: Toggle soft wrap", toggle("option", "wrap") },
  { "View: Toggle relative line numbers", toggle("option", "relativenumber") },
  { "View: Toggle problems in the editor", toggle("diagnostics") },
  { "View: Toggle indent guides", toggle("indent") },
  { "View: Toggle sticky lines", call("treesitter-context", "toggle") },
  { "View: Toggle distraction-free mode", toggle("zen") },
  {
    "View: Toggle format on save",
    function()
      vim.g.disable_autoformat = not vim.g.disable_autoformat
      vim.notify("Format on save " .. (vim.g.disable_autoformat and "disabled" or "enabled"))
    end,
  },
  { "Preview: Toggle live preview", call("config.preview", "toggle") },
  { "Preview: Pick a file", cmd("LivePreview pick") },
}

local index = {}
for i, action in ipairs(M.list) do
  index[action[1]] = i
end

--- Grow or shrink the visual selection by one syntax node (Neovim's `an` / `in`).
function M.select(grow) feed(grow and "an" or "in") end

--- Stage or discard the change under the cursor, or just the selected lines.
function M.hunk(name)
  local range = is_visual(mode()) and { vim.fn.line("."), vim.fn.line("v") } or nil
  require("gitsigns")[name](range)
end

--- The action's shortcuts on this system.
---@return string[]
function M.keys(action)
  local result = {}
  for _, value in ipairs({ action.keys or {}, (M.mac and action.mac or not M.mac and action.linux) or {} }) do
    vim.list_extend(result, type(value) == "table" and value or { value })
  end
  return result
end

-- Terminals number shifted function keys on from F12, so Shift+F10 reaches
-- Neovim as <F22> and Ctrl+F8 as <F32>. Measured in a PTY on Neovim 0.12.4.
-- The numbering stops at F63; beyond it the real name arrives.
local FN_OFFSET = { ["S-"] = 12, ["C-"] = 24, ["C-S-"] = 36, ["M-"] = 48, ["M-S-"] = 60 }

--- What the terminal sends for `lhs` when that differs from its name.
---@return string|nil
function M.terminal_key(lhs)
  local modifiers, number = lhs:match("^<([CMS%-]+%-)F(%d+)>$")
  local offset = modifiers and FN_OFFSET[modifiers]
  if offset and offset + number <= 63 then
    return ("<F%d>"):format(offset + number)
  end
end

--- Spell a shortcut out, "Ctrl+Shift+K" rather than "<C-S-k>".
---@param lhs string
---@return string
function M.label(lhs)
  if lhs == "<Space><Space>" then
    return "Space Space"
  end
  local inner = lhs:match("^<(.+)>$") or lhs
  local parts = {}
  while inner:match("^[CMS]%-.") do
    local modifier = inner:sub(1, 1)
    parts[#parts + 1] = ({ C = "Ctrl", M = M.mac and "Option" or "Alt", S = "Shift" })[modifier]
    inner = inner:sub(3)
  end
  if inner:match("^%u$") and #parts > 0 then
    parts[#parts + 1] = "Shift" -- <M-K>
  end
  parts[#parts + 1] = ({ CR = "Enter" })[inner] or (#inner == 1 and inner:upper() or inner)
  return table.concat(parts, "+")
end

--- The first shortcut of the named action, spelled out, or "" without one.
function M.shortcut(name)
  local lhs = M.keys(M.list[index[name]])[1]
  return lhs and M.label(lhs) or ""
end

function M.run(name)
  local action = M.list[index[name]]
  if not action then
    vim.notify("No such action: " .. name, vim.log.levels.ERROR)
    return
  end
  action[2]()
end

--- A clickable label for the statusline or tabline. The action's index travels
--- in the click label's number, the only argument Neovim passes through.
function M.button(name, label) return ("%%%d@v:lua.NvimIde.click@%s%%X"):format(index[name], label) end

-- Click labels can only call global functions (`:h statusline`).
_G.NvimIde = {
  click = function(i) M.list[i][2]() end,
}

local function source(category)
  local visual = is_visual(mode())
  local items = {}
  for _, action in ipairs(M.list) do
    if vim.startswith(action[1], category or "") then
      local shortcut = M.shortcut(action[1])
      items[#items + 1] = {
        text = action[1],
        shortcut = shortcut,
        preview = { text = action[1] .. "\n" .. shortcut, ft = "text", loc = false },
      }
    end
  end
  return {
    finder = function() return items end,
    format = function(item) return { { item.text }, { "  " }, { item.shortcut, "Comment" } } end,
    preview = "preview",
    confirm = function(picker, item)
      picker:close()
      if item then
        vim.schedule(function()
          if visual then
            vim.cmd("normal! gv") -- opening the picker dropped the selection
          end
          M.run(item.text)
        end)
      end
    end,
  }
end

--- Find Action, optionally only those whose name starts with `category`.
---@param category? string
function M.palette(category)
  local opts = source(category)
  opts.title = "Find action"
  opts.layout = { preset = "select" }
  Snacks.picker.pick(opts)
end

--- Files and actions together. JetBrains opens this on a double Shift, which a
--- terminal cannot report, hence the double Space.
function M.search_everywhere()
  Snacks.picker.pick({
    title = "Search everywhere",
    multi = { "buffers", "recent", "files", source() },
    matcher = { cwd_bonus = true, frecency = true, sort_empty = true },
    transform = function(item, ctx)
      if item.file then
        return require("snacks.picker.transform").unique_file(item, ctx)
      end
    end,
  })
end

function M.setup()
  for _, action in ipairs(M.list) do
    for _, lhs in ipairs(M.keys(action)) do
      -- Plain Ctrl+letter keeps its editing meaning while inserting; that is
      -- where Ctrl+W, Ctrl+R and the completion menu's keys live.
      local modes = action.mode or (lhs:match("^<C%-%l>$") and { "n", "x" }) or { "n", "x", "i" }
      for _, key in ipairs({ lhs, M.terminal_key(lhs) }) do
        vim.keymap.set(modes, key, action[2], { silent = true, desc = action[1] })
      end
    end
  end

  vim.api.nvim_create_user_command("Action", function(args)
    if args.args == "" then
      M.palette()
    else
      M.run(args.args)
    end
  end, {
    nargs = "?",
    complete = function(lead)
      return vim.tbl_filter(
        function(name) return name:lower():find(lead:lower(), 1, true) ~= nil end,
        vim.tbl_map(function(action) return action[1] end, M.list)
      )
    end,
    desc = "Run an IDE action by name",
  })

  -- Right-click menu. The stock one is dropped along with the autocommands that
  -- would try to update its entries.
  pcall(vim.api.nvim_del_augroup_by_name, "nvim.popupmenu")
  vim.cmd("silent! aunmenu PopUp")
  for _, name in ipairs({
    "Code: Show actions",
    "Go to: Declaration",
    "Go to: Find usages",
    "Refactor: Rename",
    "Refactor: Refactor this",
    "Code: Reformat",
    "Run: Run",
    "Test: Run nearest",
    "Test: Debug nearest",
    "Debug: Toggle breakpoint",
  }) do
    local label = name:gsub("^.-: ", ""):gsub(" ", "\\ ")
    vim.cmd(("anoremenu PopUp.%s <Cmd>Action %s<CR>"):format(label, name))
  end
end

return M

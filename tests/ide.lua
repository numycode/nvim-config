-- Self-check for the action table and run configurations:
--   nvim --headless -c 'luafile tests/ide.lua'
-- Prints "ide: OK" and exits 0, or names the failure and exits 1.
local function equal(actual, expected, what)
  assert(
    vim.deep_equal(actual, expected),
    ("%s: expected %s, got %s"):format(what, vim.inspect(expected), vim.inspect(actual))
  )
end

local function check_shortcuts(mac)
  local actions = require("config.actions")
  actions.mac = mac
  local taken, names = {}, {}
  for _, action in ipairs(actions.list) do
    local name = action[1]
    assert(name:match("^%u[%w ]+: %u"), "bad name: " .. name)
    assert(not names[name], "duplicate name: " .. name)
    assert(type(action[2]) == "function", "not callable: " .. name)
    names[name] = true

    for _, lhs in ipairs(actions.keys(action)) do
      for _, key in ipairs({ lhs, actions.terminal_key(lhs) }) do
        local code = vim.keycode(key)
        for _, mode in ipairs(type(action.mode) == "table" and action.mode or { action.mode or "n" }) do
          local id = mode .. code
          assert(not taken[id], ("%s is on both %q and %q"):format(key, name, taken[id] or ""))
          taken[id] = name
        end
      end
    end
  end
end

local ok, err = xpcall(function()
  local actions = require("config.actions")
  local mac = actions.mac
  check_shortcuts(false)
  check_shortcuts(true)

  equal(actions.label("<M-K>"), "Option+Shift+K", "mac label")
  actions.mac = mac

  equal(actions.terminal_key("<S-F10>"), "<F22>", "Shift+F10")
  equal(actions.terminal_key("<C-S-F10>"), "<F46>", "Ctrl+Shift+F10")
  equal(actions.terminal_key("<M-S-F10>"), nil, "past F63")
  equal(actions.terminal_key("<F8>"), nil, "no modifier")
  equal(actions.label("<C-S-k>"), "Ctrl+Shift+K", "label")

  local run = require("config.run")
  equal(
    run.project_scripts({
      "[project]",
      'name = "x"',
      "[project.scripts]",
      'serve = "x:main"',
      "# note",
      '"my-tool" = "x:tool"',
      "[tool.ruff]",
      "line-length = 100",
    }),
    { "serve", "my-tool" },
    "project scripts"
  )

  local file = vim.fn.tempname() .. ".js"
  vim.fn.writefile({ "" }, file)
  vim.cmd.edit(file)
  equal(run.command(0), { "node", vim.api.nvim_buf_get_name(0) }, "javascript command")
  vim.bo.filetype = "go"
  equal(run.command(0), { "go", "run", vim.api.nvim_buf_get_name(0) }, "go command")
  vim.bo.filetype = "text"
  equal(run.command(0), nil, "no runner for text")

  require("lazy").load({ plugins = { "mason-lspconfig.nvim", "nvim-dap" } })
  local languages = require("config.languages")
  equal(languages.servers("go"), { "gopls" }, "go servers")
  equal(languages.servers("rust"), { "rust_analyzer" }, "rust servers")
  equal(languages.servers("text"), {}, "plain text needs no server")
  equal(languages.debugger("rust"), "codelldb", "rust debugger")
  equal(languages.debugger("go"), "delve", "go debugger")

  local git = require("config.git")
  local conflicted = {
    "top",
    "<<<<<<< HEAD",
    "mine",
    "||||||| base",
    "old",
    "=======",
    "theirs",
    ">>>>>>> feature",
    "=======", -- a Markdown heading, not a marker
    "<<<<<<< cut short",
  }
  local conflicts = git.parse_conflicts(conflicted)
  equal(conflicts, { { first = 2, base = 4, middle = 6, last = 8, yours = "HEAD", theirs = "feature" } }, "conflicts")
  equal(git.pick_side(conflicted, conflicts[1], "yours"), { "mine" }, "keep upper")
  equal(git.pick_side(conflicted, conflicts[1], "theirs"), { "theirs" }, "keep lower")
  equal(git.pick_side(conflicted, conflicts[1], "both"), { "mine", "theirs" }, "keep both")

  -- The branch list, in a scratch repository. Its first row starts with a blank column.
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir)
  local function sh(...)
    local out = vim.system({ "git", "-c", "user.name=t", "-c", "user.email=t@localhost", ... }, { cwd = dir }):wait()
    assert(out.code == 0, out.stderr)
  end
  sh("init", "--quiet", "--initial-branch=main")
  sh("commit", "--quiet", "--allow-empty", "--message=first")
  sh("branch", "aaa")
  vim.cmd.enew()
  vim.fn.chdir(dir)
  local rows = {}
  vim.ui.select = function(items) rows = items end
  git.branches()
  equal(#rows, 3, "new branch, aaa and main")
  assert(rows[2][1]:find("aaa", 1, true), "the first branch is listed")
  -- The tab bar: what fits around the current tab.
  local function fit(...) return { require("config.tabs").fit(...) } end
  equal(fit({ 10, 10, 10 }, 2, 30), { 1, 3 }, "all tabs fit")
  equal(fit({ 10, 10, 10, 10 }, 4, 25), { 3, 4 }, "tabs beside the last one")
  equal(fit({ 50 }, 1, 20), { 1, 1 }, "the current tab always shows")
  equal(fit({}, 1, 20), { 1, 1 }, "no tabs")
  vim.cmd("silent! %bwipeout!")
  assert(not require("config.tabs").render():find("Untitled"), "no tab for the blank window")

  -- Dialog buttons: the shortcut letter, and the bytes that get the button colour.
  local buttons, row = require("config.dialog").buttons("Commit &all\n&Cancel")
  equal({ buttons[1].label, buttons[1].key, buttons[2].key }, { "Commit all", "a", "c" }, "buttons")
  for _, button in ipairs(buttons) do
    equal(vim.trim(row:sub(button.inner[1] + 1, button.inner[2])), button.label, "button text")
    equal(row:sub(button.mark + 1, button.mark + 1):lower(), button.key, "underlined letter")
  end
end, debug.traceback)

io.stdout:write(ok and "ide: OK\n" or ("ide: FAILED " .. err .. "\n"))
vim.cmd(ok and "qall!" or "cquit 1")

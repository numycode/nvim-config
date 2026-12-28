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
        local modes = actions.modes(action, lhs)
        for _, mode in ipairs(type(modes) == "table" and modes or { modes }) do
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

  -- What Run does with a file it has no command for: open a page, or say so.
  local notify, preview = vim.notify, require("config.preview")
  local start, said, opened = preview.start, nil, 0
  vim.notify = function(message) said = message end
  preview.start = function() opened = opened + 1 end
  run.run()
  equal(said ~= nil and said:find("cannot be run by itself", 1, true) ~= nil, true, "run a text file")
  vim.cmd.edit(vim.fn.tempname() .. ".html")
  run.run()
  equal(opened, 1, "run a web page")
  vim.cmd.new() -- from a blank split, the file beside it
  run.run()
  equal(opened, 2, "run from a blank split")
  vim.cmd.close()
  vim.notify, preview.start = notify, start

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
  equal(#rows, 8, "six steps, aaa and main")
  assert(rows[7][1]:find("aaa", 1, true), "the first branch is listed")

  local status = " M a b.txt\0R  new\0old\0 R to\0from\0?? app/[id].tsx\0UU both\0 D gone\0A  added\0"
  equal(git.parse_status(status), {
    { path = "a b.txt", kind = "M", staged = false, unstaged = true },
    { path = "new", from = "old", kind = "R", staged = true, unstaged = false },
    { path = "to", from = "from", kind = "R", staged = false, unstaged = true },
    { path = "app/[id].tsx", kind = "?", staged = false, unstaged = true },
    { path = "both", kind = "U", staged = true, unstaged = true },
    { path = "gone", kind = "D", staged = false, unstaged = true },
    { path = "added", kind = "A", staged = true, unstaged = false },
  }, "changed files")
  equal(git.parse_status(""), {}, "no changed files")

  -- Every name the short command list and the help box mention is a real action.
  for _, name in ipairs(actions.common) do
    actions.shortcut(name)
  end
  assert(#require("config.help").rows() > 10, "help rows")
  -- The tab bar: what fits around the current tab.
  local function fit(...) return { require("config.tabs").fit(...) } end
  equal(fit({ 10, 10, 10 }, 2, 30), { 1, 3 }, "all tabs fit")
  equal(fit({ 10, 10, 10, 10 }, 4, 25), { 3, 4 }, "tabs beside the last one")
  equal(fit({ 50 }, 1, 20), { 1, 1 }, "the current tab always shows")
  equal(fit({}, 1, 20), { 1, 1 }, "no tabs")
  -- A conflict in a file whose name git would quote.
  vim.fn.writefile({ "one" }, dir .. "/café.txt")
  sh("add", "--all")
  sh("commit", "--quiet", "--message=a")
  sh("branch", "other")
  vim.fn.writefile({ "two" }, dir .. "/café.txt")
  sh("commit", "--quiet", "--all", "--message=b")
  sh("switch", "--quiet", "other")
  vim.fn.writefile({ "three" }, dir .. "/café.txt")
  sh("commit", "--quiet", "--all", "--message=c")
  pcall(sh, "merge", "main") -- stops on the conflict
  git.conflicts()
  equal(rows[1][1], "café.txt", "conflicted file")
  equal(git.marker_line({ "a", "=======", ">>>>>>> b" }), 3, "part of a conflict")
  equal(git.marker_line({ "Heading", "=======" }), nil, "a heading is not a conflict")
  vim.cmd("silent! %bwipeout!")
  assert(not require("config.tabs").render():find("Untitled"), "no tab for the blank window")

  -- Dialog buttons: the shortcut letter, and the bytes that get the button colour.
  local buttons, row = require("config.dialog").buttons("Commit &all\n&Cancel")
  equal({ buttons[1].label, buttons[1].key, buttons[2].key }, { "Commit all", "a", "c" }, "buttons")
  for _, button in ipairs(buttons) do
    equal(vim.trim(row:sub(button.inner[1] + 1, button.inner[2])), button.label, "button text")
    equal(row:sub(button.mark + 1, button.mark + 1):lower(), button.key, "underlined letter")
  end

  -- Parsers built for an older nvim-treesitter are removed, and remembered until rebuilt.
  local site = vim.fn.tempname()
  require("nvim-treesitter").setup({ install_dir = site })
  local pinned = require("nvim-treesitter.parsers")
  for _, folder in ipairs({ "parser", "parser-info", "queries/go", "target" }) do
    vim.fn.mkdir(site .. "/" .. folder, "p")
  end
  for lang, revision in pairs({ go = "old", css = "old", lua = pinned.lua.install_info.revision }) do
    vim.fn.writefile({}, site .. "/parser/" .. lang .. ".so")
    vim.fn.writefile({ revision }, site .. "/parser-info/" .. lang .. ".revision")
  end
  vim.fn.writefile({}, site .. "/target/kept.scm")
  vim.uv.fs_symlink(site .. "/target", site .. "/queries/css")
  local parsers = require("config.parsers")
  local outdated = parsers.remove_outdated()
  table.sort(outdated)
  equal(outdated, { "css", "go" }, "outdated parsers")
  local missing = select(4, parsers.ensure({ max_jobs = 0 })) -- refused, so nothing is built
  assert(vim.list_contains(missing, "go"), "an on-demand parser that was not rebuilt is reported")
  equal(vim.fn.filereadable(site .. "/parser/go.so"), 0, "outdated parser removed")
  equal(vim.fn.isdirectory(site .. "/queries/go"), 0, "its queries removed")
  equal(vim.uv.fs_lstat(site .. "/queries/css"), nil, "its queries link removed")
  equal(vim.fn.filereadable(site .. "/target/kept.scm"), 1, "the plugin's queries kept")
  equal(vim.fn.filereadable(site .. "/parser/lua.so"), 1, "current parser kept")
  equal(#parsers.remove_outdated(), 2, "still to rebuild")
end, debug.traceback)

io.stdout:write(ok and "ide: OK\n" or ("ide: FAILED " .. err .. "\n"))
vim.cmd(ok and "qall!" or "cquit 1")

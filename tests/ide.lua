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
end, debug.traceback)

io.stdout:write(ok and "ide: OK\n" or ("ide: FAILED " .. err .. "\n"))
vim.cmd(ok and "qall!" or "cquit 1")

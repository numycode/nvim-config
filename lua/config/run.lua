-- Run configurations: the widget at the right of the tab bar, and the Run, Debug
-- and Stop actions. Overseer finds the tasks (npm scripts, make, just,
-- .vscode/tasks.json, ...); this adds "Current file" and a project's own
-- [project.scripts], and remembers which one is selected.
local M = {}

local CURRENT_FILE = "Current file"

-- shortcut: the choice lasts for this Neovim process, save it per project if
-- re-choosing gets tedious.
M.selected = CURRENT_FILE

local function node(file) return { "node", file } end
local function bash(file) return { "bash", file } end

--- `program ... file`, for interpreters and for toolchains that run one file.
local function with(...)
  local command = { ... }
  return function(file) return vim.list_extend(vim.deepcopy(command), { file }) end
end

local function compile(compiler)
  return function(file)
    return { "sh", "-c", compiler .. ' -g "$1" -o "$2" && exec "$2"', "sh", file, vim.fn.tempname() }
  end
end

local runners = {
  python = function(file, buf)
    local python = require("config.python").detect_venv(buf)
    if python then
      return { python, file }
    end
    if vim.fn.executable("uv") == 1 and vim.fs.root(buf, "uv.lock") then
      return { "uv", "run", file }
    end
    return { "python3", file }
  end,
  javascript = node,
  typescript = node, -- Node 22.18+ runs TypeScript directly
  sh = bash,
  bash = bash,
  -- Rust is missing on purpose: Overseer offers cargo's own commands.
  c = compile("cc"),
  cpp = compile("c++"),
  dart = with("dart", "run"),
  elixir = with("elixir"),
  go = with("go", "run"),
  java = with("java"),
  julia = with("julia"),
  perl = with("perl"),
  php = with("php"),
  r = with("Rscript"),
  ruby = with("ruby"),
  swift = with("swift"),
  zig = with("zig", "run"),
  lua = function(file) return { vim.v.progpath, "-l", file } end,
}

--- The window holding the file being worked on, even when a tool window has focus.
local function editor_window()
  local wins = vim.api.nvim_tabpage_list_wins(0)
  table.insert(wins, 1, vim.api.nvim_get_current_win())
  for _, win in ipairs(wins) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= "" then
      return win, buf
    end
  end
end

--- The command that runs `buf`, or nil for a language with no runner.
---@param buf integer
---@return string[]|nil
function M.command(buf)
  local runner = runners[vim.bo[buf].filetype]
  return runner and runner(vim.api.nvim_buf_get_name(buf), buf)
end

--- Names under [project.scripts] in a pyproject.toml.
---@param lines string[]
---@return string[]
function M.project_scripts(lines)
  local names, inside = {}, false
  for _, line in ipairs(lines) do
    local section = line:match("^%s*%[([^%]]+)%]")
    if section then
      inside = vim.trim(section) == "project.scripts"
    elseif inside then
      names[#names + 1] = line:match("^%s*[\"']?([%w_.-]+)[\"']?%s*=")
    end
  end
  return names
end

function M.register()
  local overseer = require("overseer")

  overseer.register_template({
    name = CURRENT_FILE,
    condition = { filetype = vim.tbl_keys(runners) },
    builder = function()
      local _, buf = editor_window()
      return { cmd = assert(M.command(assert(buf, "No file is open"))) }
    end,
  })

  overseer.register_template({
    name = "uv",
    generator = function(search)
      local file = vim.fs.find("pyproject.toml", { upward = true, path = search.dir })[1]
      if not file then
        return "No pyproject.toml found"
      end
      return vim.tbl_map(function(name)
        return {
          name = "uv run " .. name,
          builder = function() return { cmd = { "uv", "run", name }, cwd = vim.fs.dirname(file) } end,
        }
      end, M.project_scripts(vim.fn.readfile(file)))
    end,
  })
end

--- Where Overseer looks for tasks: around the file being worked on.
local function search_params()
  local _, buf = editor_window()
  return {
    dir = buf and vim.fs.dirname(vim.api.nvim_buf_get_name(buf)) or vim.fn.getcwd(),
    filetype = buf and vim.bo[buf].filetype,
  }
end

local function start(name)
  if not require("config.files").save_all() then
    return
  end
  require("overseer").run_task({ name = name, search_params = search_params() }, function(task, err)
    if not task then
      if err then
        vim.notify(err .. "\nPick another run configuration.", vim.log.levels.WARN, { title = "Run" })
      end
      return
    end
    require("overseer").open({ enter = false })
  end)
end

--- Run the selected configuration. For a web page or Markdown, "Current file"
--- means the live preview.
function M.run()
  if M.selected ~= CURRENT_FILE then
    start(M.selected)
    return
  end
  local win, buf = editor_window()
  if not win then
    vim.notify("Open a file to run first.", vim.log.levels.WARN, { title = "Run" })
  elseif require("config.preview").previewable(buf) then
    if require("config.files").save_all() then
      vim.api.nvim_set_current_win(win) -- the preview serves the current buffer
      require("config.preview").start()
    end
  elseif runners[vim.bo[buf].filetype] then
    start(CURRENT_FILE)
  else
    local name = vim.fs.basename(vim.api.nvim_buf_get_name(buf))
    vim.notify(
      name .. " cannot be run by itself. Pick a run configuration with ▾, beside ▶.",
      vim.log.levels.WARN,
      { title = "Run" }
    )
  end
end

--- Pick a configuration, run it, and keep it selected.
function M.choose()
  require("overseer.template").list(search_params(), function(templates)
    local names = { CURRENT_FILE } -- always: it also opens pages, which Overseer knows nothing of
    for _, template in ipairs(templates) do
      if not template.hide and template.name ~= CURRENT_FILE then
        names[#names + 1] = template.name
      end
    end
    vim.ui.select(names, { prompt = "Run" }, function(name)
      if name then
        M.selected = name
        vim.cmd.redrawtabline()
        M.run()
      end
    end)
  end)
end

--- Debug the current file, or a configuration from .vscode/launch.json. Resumes
--- when already stopped at a breakpoint.
function M.debug()
  local win = editor_window()
  if win then
    vim.api.nvim_set_current_win(win)
  end
  if not require("config.files").save_all() then
    return
  end
  require("dap").continue()
end

--- Stop the debugger if it is running, otherwise every running task.
function M.stop()
  local dap = package.loaded.dap
  if dap and dap.session() then
    dap.terminate()
    return
  end
  for _, task in ipairs(require("overseer").list_tasks({ status = "RUNNING" })) do
    task:stop()
  end
end

return M

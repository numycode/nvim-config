-- One git flow, JetBrains style: a docked Commit window, one menu for the rest
-- (click the branch), and a button bar on conflicted files. Every step is an action
-- (config/actions.lua) or a button that says what it does.
--
-- Everything here is plain `git`, so the terminal and other tools always agree with
-- it. gitsigns.nvim draws the gutter and the changes of a whole commit.
local M = {}

local function save_all() return require("config.files").save_all() end

local function notify(message, level) vim.notify(message, level or vim.log.levels.INFO, { title = "Git" }) end

local function fail(message) notify(message, vim.log.levels.ERROR) end

--- The repository of the current file, else of the working directory.
---@return string|nil
local function root()
  if vim.b.git_root then
    return vim.b.git_root -- the Commit window's own buffers are not files
  end
  local name = vim.api.nvim_buf_get_name(0)
  local here = vim.bo.buftype == "" and name ~= "" and vim.fs.root(name, ".git")
  return here or vim.fs.root(vim.fn.getcwd(), ".git")
end

--- Tell the status bar, gitsigns and open files that git moved under them.
local function changed()
  vim.cmd("silent! checktime")
  vim.api.nvim_exec_autocmds("User", { pattern = "GitChanged" })
end

---@class config.git.Repo
---@field dir string
local Repo = {}
Repo.__index = Repo

---@return config.git.Repo|nil
local function repo()
  local dir = root()
  if not dir then
    notify("Not in a git repository.", vim.log.levels.WARN)
    return nil
  end
  return setmetatable({ dir = dir }, Repo)
end

--- Quick local commands only: this blocks. Returns nil when git fails.
---@return string|nil stdout, string stderr
function Repo:read(...)
  local out = vim.system({ "git", ... }, { cwd = self.dir, text = true }):wait(5000)
  -- Only the end: a leading blank is a column in most of git's lists.
  return out.code == 0 and (out.stdout or ""):gsub("%s+$", "") or nil, vim.trim(out.stderr or "")
end

function Repo:lines(...) return vim.split(self:read(...) or "", "\n", { trimempty = true }) end

--- Anything that changes the repository or uses the network.
---@param args string[]
---@param on_done? fun(output: string) only on success
---@param opts? { stdin?: string, on_fail?: fun(output: string) }
function Repo:run(args, on_done, opts)
  opts = opts or {}
  vim.system(vim.list_extend({ "git" }, args), {
    cwd = self.dir,
    text = true,
    stdin = opts.stdin,
    -- A question git asks on the terminal would hang behind the editor.
    env = { GIT_TERMINAL_PROMPT = "0", GIT_EDITOR = "true" },
  }, function(out)
    vim.schedule(function()
      changed()
      local output = vim.trim((out.stdout or "") .. "\n" .. (out.stderr or ""))
      if out.code == 0 then
        if on_done then
          on_done(output)
        end
      elseif opts.on_fail then
        opts.on_fail(output)
      else
        fail(output ~= "" and output or ("git " .. args[1] .. " failed"))
      end
    end)
  end)
end

--- NUL-separated, because git quotes names like `café.txt` in its line format.
function Repo:conflicts()
  local output = self:read("diff", "--name-only", "--diff-filter=U", "-z") or ""
  return vim.split(output, "\0", { plain = true, trimempty = true })
end

--- What to do when a merge-like command stops: on conflicts, which is normal, or on an
--- error. Bound to this repository, as the user may be in another one by then.
---@return fun(output: string)
function Repo:stopped()
  return function(output)
    if #self:conflicts() > 0 then
      M.conflicts(self)
    else
      fail(output)
    end
  end
end

--- Pop, apply or drop one stash. By its commit, since `stash@{0}` is another one as soon
--- as anything else is put aside.
---@param action "pop"|"apply"|"drop"
---@param id string
---@param on_done? fun()
function Repo:stash(action, id, on_done)
  local at = vim.fn.index(self:lines("stash", "list", "--format=%H"), id)
  if at < 0 then
    fail("Those changes are no longer put aside.")
    return
  end
  self:run({ "stash", action, ("stash@{%d}"):format(at) }, on_done, { on_fail = self:stopped() })
end

--- What git is in the middle of, if anything.
---@return "merge"|"rebase"|"cherry-pick"|"revert"|nil
function Repo:operation()
  local git_dir = self:read("rev-parse", "--absolute-git-dir") or ""
  for file, name in pairs({
    ["rebase-merge"] = "rebase",
    ["rebase-apply"] = "rebase",
    CHERRY_PICK_HEAD = "cherry-pick",
    REVERT_HEAD = "revert",
    MERGE_HEAD = "merge",
  }) do
    -- A rebase that stops on a conflict can also leave a CHERRY_PICK_HEAD.
    if
      vim.uv.fs_stat(git_dir .. "/" .. file) and (name == "rebase" or not vim.uv.fs_stat(git_dir .. "/rebase-merge"))
    then
      return name
    end
  end
end

--- A menu of `{ label, function }` rows.
local function menu(title, rows)
  vim.ui.select(rows, { prompt = title, format_item = function(row) return row[1] end }, function(row)
    if row then
      row[2]()
    end
  end)
end

--- Ask before something that is hard to take back. Defaults to not doing it.
local function sure(question, verb) return vim.fn.confirm(question, "&" .. verb .. "\n&Cancel", 2) == 1 end

local function ask(prompt, callback)
  vim.ui.input({ prompt = prompt }, function(value)
    value = value and vim.trim(value)
    if value and value ~= "" then
      callback(value)
    end
  end)
end

-- Buttons ------------------------------------------------------------------

-- Click labels can only call global functions.
_G.NvimGit = {}

---@param buttons { [1]: string, [2]: string, [3]: string }[] function name, label, pill
local function bar(buttons)
  return table.concat(
    vim.tbl_map(
      function(button)
        return ("%%@v:lua.NvimGit.%s@%s%%X"):format(button[1], require("config.look").pill(button[2], button[3]))
      end,
      buttons
    ),
    " "
  ) .. "%<"
end

-- The Commit window --------------------------------------------------------
-- Docked on the left in the explorer's place: the changed files with a tick each, a
-- message box, and Commit. There is no staging to learn; what is ticked is committed.

local WIDTH = 40

---@class config.git.Change
---@field path string relative to the repository
---@field from? string the old name of a renamed file
---@field kind "M"|"A"|"D"|"R"|"?"|"U"
---@field staged boolean in the index
---@field unstaged boolean edited since, or not in the index at all

---@class config.git.Panel
---@field dir string repository
---@field buf integer the list
---@field win integer
---@field message_win integer
---@field explorer boolean the explorer was open, so it comes back afterwards
---@field changes config.git.Change[]
---@field rows table<integer, config.git.Change> by line
---@field merging? boolean
---@type config.git.Panel|nil
local panel

-- One draft for the session, so closing the window never loses a message.
local message_buf
local amend = false
-- Only the ticks the user changed, by full path. New files start unticked.
local ticks = {}

local list_ns = vim.api.nvim_create_namespace("commit_list")

--- `git status --porcelain -z`, as a list.
---@param output string
---@return config.git.Change[]
function M.parse_status(output)
  local result = {}
  local fields = vim.split(output, "\0", { plain = true })
  local i = 1
  while fields[i] and fields[i] ~= "" do
    local x, y, path = fields[i]:match("^(.)(.) (.*)$")
    local change = { path = path, staged = x ~= " " and x ~= "?", unstaged = y ~= " " }
    if x .. y == "??" then
      change.kind = "?"
    elseif x == "U" or y == "U" or x .. y == "AA" or x .. y == "DD" then
      change.kind = "U"
    elseif (x .. y):find("[RC]") then -- in the second column after `git add -N`
      local renamed = (x .. y):find("R") ~= nil
      change.kind = renamed and "R" or "A"
      i = i + 1
      change.from = renamed and fields[i] or nil
    elseif x == "A" then
      change.kind = "A"
    else
      change.kind = (x == "D" or y == "D") and "D" or "M"
    end
    result[#result + 1] = change
    i = i + 1
  end
  return result
end

local function ticked(change)
  local choice = ticks[vim.fs.joinpath(panel.dir, change.path)]
  if choice == nil then
    return change.kind ~= "?"
  end
  return choice
end

local function get_message() return vim.trim(table.concat(vim.api.nvim_buf_get_lines(message_buf, 0, -1, false), "\n")) end

local function draw_message_bar()
  if panel and vim.api.nvim_win_is_valid(panel.message_win) then
    vim.wo[panel.message_win][0].winbar = bar({
      { "commit", amend and "Amend" or "Commit", "Green" },
      { "commit_and_push", "and push", "Green" },
      { "amend", amend and "☑ Amend" or "☐ Amend", "Soft" },
    })
  end
end

local function set_message(text)
  vim.api.nvim_buf_set_lines(message_buf, 0, -1, false, vim.split(text, "\n"))
  vim.bo[message_buf].modified = false
end

local COLOR = { M = "DiagnosticInfo", R = "DiagnosticInfo", A = "DiagnosticOk", ["?"] = "DiagnosticOk", U = "LookBad" }

local function draw_list()
  if not panel then
    return
  end
  local lines, marks = {}, {}
  panel.rows = {}
  for _, group in ipairs({ { "Changes", false }, { "New files", true } }) do
    local changes = vim.tbl_filter(function(change) return (change.kind == "?") == group[2] end, panel.changes)
    if #changes > 0 then
      lines[#lines + 1] = (" %s (%d)"):format(group[1], #changes)
      marks[#marks + 1] = { #lines - 1, 0, #lines[#lines], "LookAccent" }
      for _, change in ipairs(changes) do
        local folder = vim.fs.dirname(change.path)
        local name = " " .. (ticked(change) and "☑" or "☐") .. "  " .. vim.fs.basename(change.path)
        lines[#lines + 1] = name .. (folder ~= "." and "  " .. folder or "")
        panel.rows[#lines] = change
        marks[#marks + 1] = { #lines - 1, 0, #name, COLOR[change.kind] or "LookMuted" }
        marks[#marks + 1] = { #lines - 1, #name, #lines[#lines], "LookMuted" }
      end
    end
  end
  if #lines == 0 then
    lines = { " No changes" }
  end
  if panel.merging and vim.iter(panel.changes):any(function(change) return change.staged end) then
    for _, line in ipairs({ "", " This finishes a merge. What it", " changed goes in even if unticked." }) do
      lines[#lines + 1] = line
      marks[#marks + 1] = { #lines - 1, 0, #line, "LookMuted" }
    end
  end
  vim.bo[panel.buf].modifiable = true
  vim.api.nvim_buf_set_lines(panel.buf, 0, -1, false, lines)
  vim.bo[panel.buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(panel.buf, list_ns, 0, -1)
  for _, mark in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(panel.buf, list_ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
end

--- Read the changed files again.
---@param on_done? fun()
local function refresh(on_done)
  local mine = panel
  if not mine then
    return
  end
  vim.system(
    { "git", "status", "--porcelain", "-z", "--untracked-files=all" },
    { cwd = mine.dir, text = true },
    vim.schedule_wrap(function(out)
      if panel == mine and out.code == 0 then
        mine.changes = M.parse_status(out.stdout)
        mine.merging = setmetatable({ dir = mine.dir }, Repo):operation() == "merge"
        draw_list()
        if on_done then
          on_done()
        end
      end
    end)
  )
end

--- The changed file the list's cursor is on.
local function selected() return panel and panel.rows[vim.api.nvim_win_get_cursor(panel.win)[1]] end

local function toggle_tick()
  local change = selected()
  if panel and change then
    ticks[vim.fs.joinpath(panel.dir, change.path)] = not ticked(change)
    draw_list()
  end
end

-- The file on the right, its last commit on the left.
---@type { old: integer, new: integer, buf: integer }|nil windows
local compared

local function close_compared()
  local was = compared
  compared = nil
  if was then
    if vim.api.nvim_win_is_valid(was.new) then
      vim.api.nvim_win_call(was.new, function() vim.cmd.diffoff() end)
    end
    if vim.api.nvim_win_is_valid(was.old) then
      vim.api.nvim_win_close(was.old, true)
    end
  end
end

--- Where files are shown, made when there is no such window.
local function editor_window()
  return require("config.tabs").editor_window()
    or vim.api.nvim_open_win(vim.api.nvim_create_buf(true, false), false, { split = "right", win = -1 })
end

--- Show what changed in the selected file.
local function show()
  local change = selected()
  if not panel or not change then
    return
  end
  local r = setmetatable({ dir = panel.dir }, Repo)
  close_compared()
  local win = editor_window()
  local full = vim.fs.joinpath(r.dir, change.path)
  if change.kind ~= "D" then
    vim.api.nvim_win_call(win, function() vim.cmd.edit(vim.fn.fnameescape(full)) end)
  end
  if change.kind == "?" or change.kind == "A" or change.kind == "U" then
    return
  end

  local out = vim.system({ "git", "show", "HEAD:" .. (change.from or change.path) }, { cwd = r.dir }):wait(5000)
  if out.code ~= 0 or out.stdout:find("\0", 1, true) then
    notify(out.code == 0 and "This is not a text file, so there is nothing to compare." or out.stderr)
    return
  end
  local old = vim.api.nvim_create_buf(false, true)
  vim.b[old].git_root = r.dir
  vim.api.nvim_buf_set_lines(old, 0, -1, false, vim.split((out.stdout:gsub("\r?\n$", "")), "\r?\n"))
  vim.bo[old].bufhidden = "wipe"
  vim.bo[old].modifiable = false
  vim.bo[old].filetype = vim.filetype.match({ filename = change.path }) or ""
  local old_win = vim.api.nvim_open_win(old, false, { split = "left", win = win })
  vim.wo[old_win][0].winbar = " %#LookMuted#"
    .. (change.kind == "D" and "Deleted: " or "Last commit: ")
    .. change.path:gsub("%%", "%%%%")
  compared = { old = old_win, new = win, buf = vim.api.nvim_win_get_buf(win) }
  if change.kind ~= "D" then
    for _, side in ipairs({ old_win, win }) do
      vim.api.nvim_win_call(side, function() vim.cmd.diffthis() end)
    end
    vim.api.nvim_win_call(win, function() vim.cmd("silent! normal! gg]c") end)
  end
end

local function ensure_message_buffer()
  if message_buf and vim.api.nvim_buf_is_valid(message_buf) then
    return
  end
  message_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(message_buf, "Commit message")
  vim.bo[message_buf].bufhidden = "hide"
  vim.bo[message_buf].filetype = "gitcommit"
  -- Ctrl+Enter is JetBrains' key, but many terminals send it as a plain Enter.
  for _, key in ipairs({ "<C-CR>", "<C-s>", "<M-s>" }) do
    vim.keymap.set({ "n", "i" }, key, function() M.commit() end, { buffer = message_buf, desc = "Commit" })
  end
  vim.api.nvim_create_autocmd({ "BufEnter", "TextChanged", "TextChangedI" }, {
    buffer = message_buf,
    desc = "Say what an empty box is for",
    callback = function()
      local ns = vim.api.nvim_create_namespace("commit_hint")
      vim.api.nvim_buf_clear_namespace(message_buf, ns, 0, -1)
      if get_message() == "" then
        vim.api.nvim_buf_set_extmark(message_buf, ns, 0, 0, {
          virt_text = { { "Commit message", "Comment" } },
          virt_text_pos = "overlay",
        })
      end
    end,
  })
end

local function explorer() return Snacks.picker.get({ source = "explorer" })[1] end

local function close_panel()
  local was = panel
  if not was then
    return
  end
  if amend then
    M.toggle_amend() -- or the next commit would quietly rewrite the last one
  end
  panel = nil
  vim.cmd.stopinsert()
  close_compared()
  local editor = editor_window()
  for _, win in ipairs({ was.message_win, was.win }) do
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  if vim.api.nvim_win_is_valid(editor) then
    vim.api.nvim_set_current_win(editor)
  end
  if was.explorer and not explorer() then
    Snacks.explorer({ enter = false })
  end
end

local function open_panel(dir)
  local tree = explorer()
  if tree then
    tree:close()
  end
  ensure_message_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "commit-list"
  local win = vim.api.nvim_open_win(buf, false, { split = "left", win = -1, width = WIDTH })
  local message_win = vim.api.nvim_open_win(message_buf, false, { split = "below", win = win, height = 8 })
  for _, each in ipairs({ win, message_win }) do
    for option, value in pairs({
      number = false,
      relativenumber = false,
      signcolumn = "no",
      statuscolumn = "",
      foldcolumn = "0",
      list = false,
      winfixwidth = true,
    }) do
      vim.wo[each][0][option] = value
    end
  end
  vim.wo[win][0].cursorline = true
  vim.wo[win][0].wrap = false
  vim.wo[win][0].winbar = bar({
    { "tick_all", "☑ All", "Soft" },
    { "discard", "Discard", "Red" },
    { "close", "Close", "Soft" },
  })
  vim.wo[message_win][0].wrap = true
  vim.wo[message_win][0].spell = true
  vim.wo[message_win][0].winfixheight = true
  panel =
    { dir = dir, buf = buf, win = win, message_win = message_win, explorer = tree ~= nil, changes = {}, rows = {} }

  local function map(lhs, rhs, desc)
    vim.keymap.set({ "n", "i" }, lhs, rhs, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  -- A click from the message box arrives still in insert mode.
  vim.api.nvim_create_autocmd("BufEnter", { buffer = buf, command = "stopinsert" })
  map("<Space>", toggle_tick, "Tick or untick")
  map("<CR>", show, "Show what changed")
  map("q", close_panel, "Close")
  map("<LeftRelease>", function()
    -- On the box: tick it. On the name: show the change.
    if vim.fn.getmousepos().wincol <= 4 then
      toggle_tick()
    else
      show()
    end
  end, "Tick or show")
  vim.b[buf].git_root, vim.b[message_buf].git_root = dir, dir
  draw_message_bar()
end

--- Go to the Commit window's message box, opening it if needed.
---@param r? config.git.Repo the current one by default
function M.window(r)
  r = r or repo()
  if not r then
    return
  end
  if panel and panel.dir ~= r.dir then
    close_panel() -- it is showing another repository
  end
  if panel then
    vim.api.nvim_set_current_win(panel.message_win)
    -- Later, as the explorer this may have replaced stops insert mode when it closes.
    vim.schedule(function()
      if panel and vim.api.nvim_get_current_win() == panel.message_win then
        vim.cmd.startinsert({ bang = true })
      end
    end)
    return
  end
  if #r:conflicts() > 0 then
    M.conflicts(r)
    return
  end
  if not save_all() then -- the list is of saved files
    return
  end
  open_panel(r.dir)
  local prepared = r:operation() == "merge" and r:read("rev-parse", "--git-path", "MERGE_MSG")
  if prepared and get_message() == "" then
    local path = prepared:sub(1, 1) == "/" and prepared or vim.fs.joinpath(r.dir, prepared)
    local lines = vim.uv.fs_stat(path) and vim.fn.readfile(path) or {}
    set_message(table.concat(vim.tbl_filter(function(line) return line:sub(1, 1) ~= "#" end, lines), "\n"))
  end
  refresh(function() pcall(vim.api.nvim_win_set_cursor, panel.win, { 2, 0 }) end)
  M.window(r)
end

--- What the Commit shortcut and button do: open it, or close it when already in it.
function M.toggle()
  local win = vim.api.nvim_get_current_win()
  if panel and (win == panel.win or win == panel.message_win) then
    close_panel()
  else
    M.window()
  end
end

--- Commit the ticked files.
---@param on_done? fun(r: config.git.Repo)
function M.commit(on_done)
  if not panel then
    M.window()
    return
  end
  local mine = panel
  local r = setmetatable({ dir = panel.dir }, Repo)
  local text = get_message()
  if text == "" then
    notify("Type a commit message first.", vim.log.levels.WARN)
    M.window(r)
    return
  end

  if not save_all() then
    return
  end
  -- As it is now: the switch can change while git is still busy with the files.
  local amending = amend
  -- Saving may have changed the list, so read it again before trusting the ticks.
  refresh(function()
    if #r:conflicts() > 0 then
      M.conflicts(r)
      return
    end
    local merging = r:operation() == "merge"
    local paths, new, edited, left = {}, {}, {}, 0
    local kept, others -- a file git is to forget but that is still there; anything staged but not ticked
    for _, change in ipairs(panel.changes) do
      if ticked(change) then
        vim.list_extend(paths, { change.path, change.from })
        if change.kind == "?" then
          new[#new + 1] = change.path
        end
        if change.unstaged then
          vim.list_extend(edited, { change.path, not change.staged and change.from or nil })
        end
        local gone = change.staged and (change.from or change.kind == "D" and change.path)
        if gone and vim.uv.fs_lstat(vim.fs.joinpath(r.dir, gone)) then
          kept = gone
        end
      elseif change.kind == "?" then
        left = left + 1
      elseif change.staged then
        others = change.path
      end
    end
    if kept and others and not merging then
      notify(
        ("%s is removed from git but still in the folder, so it can only be committed together with every staged file.\nTick %s too, or untick %s."):format(
          kept,
          others,
          kept
        ),
        vim.log.levels.WARN
      )
      return
    end
    -- Git only accepts a merge whole, and --only would read a removed file back
    -- in from the folder. These commit what is staged, plus the ticked edits.
    local whole = merging or kept ~= nil
    if #paths == 0 and not amending and not merging then
      local empty = #panel.changes == 0
      notify(empty and "Nothing to commit." or "Tick the files to commit first: click the box beside a name.")
      return
    end

    -- Paths go in on stdin, literally: `app/[id].tsx` is a name here, not a pattern.
    local function with_paths(args, list, callback)
      if #list > 0 then
        vim.list_extend(args, { "--pathspec-from-file=-", "--pathspec-file-nul" })
      end
      r:run(vim.list_extend({ "--literal-pathspecs" }, args), callback, { stdin = table.concat(list, "\0") })
    end

    local function commit()
      local args = { "commit", "--message=" .. text }
      if amending then
        args[#args + 1] = "--amend"
      end
      if not whole then
        args[#args + 1] = "--only" -- leaves out anything staged from the terminal that is not ticked
      end
      with_paths(args, whole and {} or paths, function()
        if panel == mine then
          amend = false -- else it is the choice made in a window opened since
        end
        for path in pairs(ticks) do
          if vim.startswith(path, r.dir .. "/") then
            ticks[path] = nil
          end
        end
        if get_message() == text then
          set_message("")
        end
        draw_message_bar()
        vim.cmd.stopinsert()
        local note = left > 0 and ("\n%d new file%s left out."):format(left, left == 1 and " was" or "s were") or ""
        notify("Committed " .. (r:read("log", "-1", "--format=%h %s") or "") .. note)
        if panel and panel.dir == r.dir and r:read("status", "--porcelain") == "" then
          close_panel()
        end
        if on_done then
          on_done(r)
        end
      end)
    end

    local add = whole and edited or new
    if #add > 0 then
      with_paths({ "add" }, add, commit)
    else
      commit()
    end
  end)
end

function M.toggle_amend()
  local r = panel and setmetatable({ dir = panel.dir }, Repo) or repo()
  if not r then
    return
  end
  if not amend and not r:read("rev-parse", "HEAD") then
    notify("There is no commit to amend yet.", vim.log.levels.WARN)
    return
  end
  amend = not amend
  local last = r:read("log", "-1", "--format=%B") or ""
  if amend and get_message() == "" then
    set_message(last)
  elseif not amend and get_message() == last then
    set_message("")
  end
  draw_message_bar()
end

function M.discard_file()
  if not save_all() then
    return
  end
  local r = repo()
  local win = vim.api.nvim_get_current_win()
  local path, from
  if panel and (win == panel.win or win == panel.message_win) then
    local change = selected() or {}
    path, from = change.path, change.from
  elseif r and vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
    path = vim.fs.relpath(r.dir, vim.api.nvim_buf_get_name(0))
  end
  if not r or not path then
    notify("Choose the file to discard first.", vim.log.levels.WARN)
    return
  end
  local tracked = r:read("cat-file", "-e", "HEAD:" .. path) ~= nil
  local question = tracked and ("Throw away every change to %s?"):format(path)
    or from and ("Undo renaming %s to %s, and every change to it?"):format(from, path)
    or ("%s is new. Delete it?"):format(path)
  if not sure(question .. "\nThis cannot be undone.", (tracked or from) and "Discard" or "Delete") then
    return
  end
  close_compared()
  if tracked then
    r:run({ "--literal-pathspecs", "restore", "--source=HEAD", "--staged", "--worktree", "--", path })
    return
  end
  r:run({ "--literal-pathspecs", "rm", "--cached", "--quiet", "--ignore-unmatch", "--", path }, function()
    local full = vim.fs.joinpath(r.dir, path)
    local buf = vim.fn.bufnr(full)
    vim.fn.delete(full)
    if buf ~= -1 then
      -- Wiped, not just unloaded: gitsigns unloads it itself later and fails if it already is.
      Snacks.bufdelete({ buf = buf, force = true, wipe = true })
    end
    changed()
    if from then
      r:run({ "--literal-pathspecs", "restore", "--source=HEAD", "--staged", "--worktree", "--", from })
    end
  end)
end

function NvimGit.commit() M.commit() end
function NvimGit.commit_and_push() M.commit(M.push) end
function NvimGit.amend() M.toggle_amend() end
function NvimGit.close() close_panel() end
function NvimGit.discard()
  if panel then
    vim.api.nvim_set_current_win(panel.win)
    vim.cmd.stopinsert()
    M.discard_file()
  end
end
--- Tick everything, or untick everything when it already is.
function NvimGit.tick_all()
  if panel then
    local all = vim.iter(panel.changes):all(ticked)
    for _, change in ipairs(panel.changes) do
      ticks[vim.fs.joinpath(panel.dir, change.path)] = not all
    end
    draw_list()
  end
end

local function setup_panel(group)
  vim.api.nvim_create_autocmd({ "BufWritePost", "FocusGained", "TermLeave" }, {
    group = group,
    callback = function() refresh() end,
  })
  vim.api.nvim_create_autocmd("User", { group = group, pattern = "GitChanged", callback = function() refresh() end })
  vim.api.nvim_create_autocmd({ "WinClosed", "BufWinEnter" }, {
    group = group,
    desc = "Close what is left when one half of a pair is closed or shows another file",
    callback = vim.schedule_wrap(function()
      if panel and not (vim.api.nvim_win_is_valid(panel.win) and vim.api.nvim_win_is_valid(panel.message_win)) then
        close_panel()
      end
      if
        compared
        and not (
          vim.api.nvim_win_is_valid(compared.old)
          and vim.api.nvim_win_is_valid(compared.new)
          and vim.api.nvim_win_get_buf(compared.new) == compared.buf
        )
      then
        close_compared()
      end
    end),
  })
end

-- Push and pull ------------------------------------------------------------

--- `refs/remotes/...` of the current branch, or nil when never pushed.
function Repo:upstream() return self:read("rev-parse", "--abbrev-ref", "@{upstream}") end

---@param r? config.git.Repo the current one by default
function M.push(r)
  r = r or repo()
  if not r then
    return
  end
  local branch = r:read("symbolic-ref", "--short", "HEAD")
  if not branch then
    notify("You are not on a branch, so there is nothing to push.", vim.log.levels.WARN)
    return
  end
  local remotes = r:lines("remote")
  if #remotes == 0 then
    notify("This repository has no remote to push to.", vim.log.levels.WARN)
    return
  end

  local upstream = r:upstream()
  local remote = vim.list_contains(remotes, "origin") and "origin" or remotes[1]
  local commits = upstream and r:lines("log", "--format=%h %s", "@{upstream}..HEAD")
    or r:lines("log", "--format=%h %s", "HEAD", "--not", "--remotes=" .. remote)
  if upstream and #commits == 0 then
    notify("Nothing to push. " .. upstream .. " is up to date.")
    return
  end

  local shown = vim.list_slice(commits, 1, 10)
  if #commits > #shown then
    shown[#shown + 1] = ("... and %d more"):format(#commits - #shown)
  end
  local question = ("Push %d commit%s to %s?\n\n%s"):format(
    #commits,
    #commits == 1 and "" or "s",
    upstream or (remote .. "/" .. branch .. " (new branch)"),
    table.concat(shown, "\n")
  )
  if vim.fn.confirm(question, "&Push\n&Cancel", 1) ~= 1 then
    return
  end

  notify("Pushing...")
  r:run(upstream and { "push" } or { "push", "--set-upstream", remote, branch }, function() notify("Pushed.") end, {
    on_fail = function(output)
      if output:match("%[rejected%]") then
        if
          vim.fn.confirm("The remote has commits you do not have yet.\nPull them first?", "Pu&ll\n&Cancel", 1) == 1
        then
          M.pull(r, function() M.push(r) end)
        end
      else
        fail(output)
      end
    end,
  })
end

---@param r? config.git.Repo the current one by default
---@param on_done? fun()
function M.pull(r, on_done)
  r = r or repo()
  if not r then
    return
  end
  if not r:upstream() then
    notify("This branch is not on a remote yet. Push it first.", vim.log.levels.WARN)
    return
  end
  if not save_all() then
    return
  end
  notify("Checking for new commits...")
  r:run({ "fetch" }, function()
    local behind, ahead = (r:read("rev-list", "--left-right", "--count", "@{upstream}...HEAD") or ""):match(
      "(%d+)%s+(%d+)"
    )
    if behind == "0" then
      notify("Already up to date.")
      return
    end

    local how = "--ff-only"
    if ahead ~= "0" then
      local choice = vim.fn.confirm(
        ("New commits: %s here, %s on the remote.\nHow should they be combined?"):format(ahead, behind),
        "&Merge\n&Rebase mine on top\n&Cancel",
        1
      )
      how = ({ "--no-rebase", "--rebase" })[choice]
      if not how then
        return
      end
    end

    -- autostash: uncommitted work is set aside and put back.
    r:run({ "pull", "--autostash", "--no-edit", how }, function()
      if #r:conflicts() > 0 then
        M.conflicts(r) -- the pull worked, putting uncommitted work back did not
        return
      end
      notify(("Pulled %s new commit%s."):format(behind, behind == "1" and "" or "s"))
      if on_done then
        on_done()
      end
    end, { on_fail = r:stopped() })
  end)
end

-- Branches -----------------------------------------------------------------

--- Switch branches, offering to carry uncommitted changes across.
function Repo:switch(args)
  if not save_all() then
    return
  end
  self:run(vim.list_extend({ "switch" }, args), function() notify("On branch " .. args[#args] .. ".") end, {
    on_fail = function(output)
      if not output:match("would be overwritten") then
        fail(output)
        return
      end
      if
        vim.fn.confirm("Your uncommitted changes are in the way.\nTake them along?", "&Take along\n&Cancel", 1) ~= 1
      then
        return
      end
      local before = self:read("rev-parse", "--quiet", "--verify", "refs/stash")
      self:run({ "stash", "push", "--include-untracked", "--message", "Before switching branches" }, function()
        local id = self:read("rev-parse", "--quiet", "--verify", "refs/stash")
        if not id or id == before then
          fail(output) -- git had nothing to put aside, so the top stash is an older one
          return
        end
        self:run(vim.list_extend({ "switch" }, args), function()
          self:stash("pop", id, function() notify("On branch " .. args[#args] .. ".") end)
        end, {
          on_fail = function(err)
            self:stash("pop", id)
            fail(err)
          end,
        })
      end)
    end,
  })
end

function M.new_branch(from)
  local r = repo()
  if r then
    ask("New branch name", function(name) r:switch({ "--create", (name:gsub("%s+", "-")), from }) end)
  end
end

local function branch_menu(r, branch)
  local name, current = branch.name, branch.current
  local rows = {}
  local function add(label, callback) rows[#rows + 1] = { label, callback } end

  if not current then
    add("Switch to it", function() r:switch(branch.remote and { "--track", name } or { name }) end)
    add("Merge it into the current branch", function()
      r:run({ "merge", "--no-edit", name }, function() notify("Merged " .. name .. ".") end, { on_fail = r:stopped() })
    end)
    add("Rebase the current branch onto it", function()
      r:run({ "rebase", "--autostash", name }, function() notify("Rebased onto " .. name .. ".") end, {
        on_fail = r:stopped(),
      })
    end)
    add("Compare with my files", function() require("gitsigns").diff(name) end)
  end
  add("New branch from it", function()
    ask("New branch name", function(new) r:switch({ "--create", (new:gsub("%s+", "-")), "--no-track", name }) end)
  end)
  if not branch.remote then
    add("Rename", function()
      ask("New name for " .. name, function(new) r:run({ "branch", "--move", name, new }) end)
    end)
    if not current then
      add("Delete", function()
        r:run({ "branch", "--delete", name }, function() notify("Deleted " .. name .. ".") end, {
          on_fail = function(output)
            if not output:match("not fully merged") then
              fail(output)
            elseif sure(name .. " has commits that are nowhere else.\nDelete it anyway?", "Delete") then
              r:run({ "branch", "-D", name })
            end
          end,
        })
      end)
    end
  end
  menu(name, rows)
end

--- The branch button: what JetBrains' branch popup has, the everyday steps and then
--- every branch.
function M.branches()
  local r = repo()
  if not r then
    return
  end
  local rows = {
    { "Commit", function() M.window(r) end },
    { "Pull", function() M.pull(r) end },
    { "Push", function() M.push(r) end },
    { "New branch", function() M.new_branch() end },
    { "History", function() M.history() end },
    { "More", function() require("config.actions").palette("Git") end },
  }
  local remote = {}
  local format = "%(HEAD)\t%(refname)\t%(refname:short)\t%(symref)\t%(committerdate:relative)"
  for _, line in
    ipairs(r:lines("for-each-ref", "--sort=-committerdate", "--format=" .. format, "refs/heads", "refs/remotes"))
  do
    local head, ref, name, symref, age = unpack(vim.split(line, "\t"))
    if symref == "" then
      local branch = { name = name, current = head == "*", remote = vim.startswith(ref, "refs/remotes/") }
      table.insert(branch.remote and remote or rows, {
        ("  %s %s   %s"):format(branch.current and "●" or "○", name, age),
        function() branch_menu(r, branch) end,
      })
    end
  end
  menu("Git", vim.list_extend(rows, remote))
end

-- History and stashes ------------------------------------------------------

---@param opts? { file?: boolean }
function M.history(opts)
  local r = repo()
  if not r then
    return
  end
  local file = opts and opts.file
  Snacks.picker[file and "git_log_file" or "git_log"]({
    title = file and "History of this file" or "History",
    cwd = r.dir,
    confirm = function(picker, item)
      picker:close()
      if not item then
        return
      end
      local commit = item.commit
      local rows = {
        { "Show its changes", function() require("gitsigns").diff(commit, nil, { commit = true }) end },
      }
      if file then
        table.insert(rows, 1, {
          "Compare this file with how it is now",
          function() require("gitsigns").diffthis(commit) end,
        })
      end
      vim.list_extend(rows, {
        { "Copy its hash", function() vim.fn.setreg("+", commit) end },
        { "New branch from it", function() M.new_branch(commit) end },
        {
          "Undo it with a new commit (revert)",
          function()
            r:run({ "revert", "--no-edit", commit }, function() notify("Reverted.") end, { on_fail = r:stopped() })
          end,
        },
        {
          "Copy it onto the current branch (cherry-pick)",
          function()
            r:run({ "cherry-pick", commit }, function() notify("Copied.") end, { on_fail = r:stopped() })
          end,
        },
      })
      vim.schedule(function() menu(commit .. " " .. (item.msg or ""), rows) end)
    end,
  })
end

--- Take the last commit apart, keeping its changes and its message.
function M.undo_commit()
  local r = repo()
  if not r then
    return
  end
  if not r:read("rev-parse", "HEAD~1") then
    notify("There is no earlier commit to go back to.", vim.log.levels.WARN)
    return
  end
  local text = r:read("log", "-1", "--format=%B") or ""
  local question = ("Undo the commit %q?\nIts changes stay in your files."):format(vim.split(text, "\n")[1])
  if r:upstream() and #r:lines("log", "--format=%h", "@{upstream}..HEAD") == 0 then
    question = question .. "\n\nIt has already been pushed, so undoing it will clash with the remote."
  end
  if sure(question, "Undo") then
    r:run({ "reset", "--soft", "HEAD~1" }, function()
      ensure_message_buffer()
      if get_message() == "" then
        set_message(text)
      end
      notify("Undone. The changes are ready to commit again.")
    end)
  end
end

function M.stash()
  local r = repo()
  if not r then
    return
  end
  if not save_all() then
    return
  end
  ask("Name for the changes to put aside", function(name)
    r:run({ "stash", "push", "--include-untracked", "--message", name }, function() notify("Put aside.") end)
  end)
end

function M.stashes()
  local r = repo()
  if not r then
    return
  end
  local rows = {}
  for _, line in ipairs(r:lines("stash", "list", "--format=%H\t%s   %cr")) do
    local id, title = line:match("^(.-)\t(.*)$")
    rows[#rows + 1] = {
      title,
      function()
        menu(title, {
          {
            "Bring the changes back",
            function() r:stash("pop", id) end,
          },
          {
            "Bring them back and keep a copy",
            function() r:stash("apply", id) end,
          },
          { "Show the changes", function() require("gitsigns").diff(id .. "^1.." .. id) end },
          {
            "Delete",
            function()
              if sure("Delete these changes for good?\n" .. title, "Delete") then
                r:stash("drop", id)
              end
            end,
          },
        })
      end,
    }
  end
  if #rows == 0 then
    notify("Nothing is put aside.")
    return
  end
  menu("Changes put aside", rows)
end

-- Conflicts ----------------------------------------------------------------

---@class config.git.Conflict
---@field first integer line of <<<<<<<
---@field base integer|nil line of |||||||
---@field middle integer line of =======
---@field last integer line of >>>>>>>
---@field yours string what git calls the upper side
---@field theirs string

---@param lines string[]
---@return config.git.Conflict[]
function M.parse_conflicts(lines)
  local found, open = {}, nil
  for number, line in ipairs(lines) do
    local marker = line:sub(1, 7)
    local label = line:sub(9)
    if marker == "<<<<<<<" and line:match("^<<<<<<< ") then
      open = { first = number, yours = label }
    elseif open and marker == "|||||||" then
      open.base = number
    elseif open and line == "=======" and not open.middle then
      open.middle = number
    elseif open and open.middle and line:match("^>>>>>>> ") then
      open.last, open.theirs = number, label
      found[#found + 1], open = open, nil
    end
  end
  return found
end

--- The first line that still has a conflict marker, also one of an incomplete set.
--- A lone ======= is left out, as it also underlines headings: after_save() asks about it.
---@param lines string[]
---@return integer|nil
function M.marker_line(lines)
  for number, line in ipairs(lines) do
    if line:match("^<<<<<<< ") or line:match("^>>>>>>> ") or line:match("^||||||| ") then
      return number
    end
  end
end

local conflict_ns = vim.api.nvim_create_namespace("git_conflicts")

--- Lines of the conflict to keep.
---@param side "yours"|"theirs"|"both"
function M.pick_side(lines, conflict, side)
  local yours = vim.list_slice(lines, conflict.first + 1, (conflict.base or conflict.middle) - 1)
  local theirs = vim.list_slice(lines, conflict.middle + 1, conflict.last - 1)
  return side == "yours" and yours or side == "theirs" and theirs or vim.list_extend(yours, theirs)
end

local function nearest(conflicts)
  local line = vim.fn.line(".")
  for index, conflict in ipairs(conflicts) do
    if line <= conflict.last then
      return index
    end
  end
  return 1
end

local function scan(buf)
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local conflicts, marker = M.parse_conflicts(lines), M.marker_line(lines)
  local had = vim.b[buf].git_conflicts
  vim.b[buf].git_conflicts = marker and #conflicts or nil -- 0 with only part of a conflict left
  vim.api.nvim_buf_clear_namespace(buf, conflict_ns, 0, -1)
  if not marker and not had then
    return
  end

  local function paint(first, last, group)
    for line = first, last do
      vim.api.nvim_buf_set_extmark(buf, conflict_ns, line - 1, 0, { line_hl_group = group })
    end
  end
  for _, conflict in ipairs(conflicts) do
    paint(conflict.first, (conflict.base or conflict.middle) - 1, "DiffChange")
    paint(conflict.middle + 1, conflict.last, "DiffAdd")
  end

  if not had then
    -- Half a file of markers does not parse, so every checker complains.
    vim.b[buf].git_conflict_diagnostics = vim.diagnostic.is_enabled({ bufnr = buf })
    vim.diagnostic.enable(false, { bufnr = buf })
  elseif not marker then
    vim.diagnostic.enable(vim.b[buf].git_conflict_diagnostics ~= false, { bufnr = buf })
  end

  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if #conflicts > 0 then
      local function short(label) return vim.fn.strcharpart(label, 0, 20):gsub("%%", "%%%%") end
      vim.wo[win][0].winbar = bar({
        { "next_conflict", ("%d conflict%s: next"):format(#conflicts, #conflicts == 1 and "" or "s"), "Soft" },
        { "keep_yours", "Keep upper (" .. short(conflicts[1].yours) .. ")", "Blue" },
        { "keep_theirs", "Keep lower (" .. short(conflicts[1].theirs) .. ")", "Green" },
        { "keep_both", "Keep both", "Soft" },
        { "compare", "Side by side", "Soft" },
      })
    elseif marker then
      vim.wo[win][0].winbar = " Part of a conflict is left on line " .. marker .. ". Edit it by hand."
    elseif had then
      vim.wo[win][0].winbar = bar({ { "save", "All resolved: save the file to finish", "Green" } })
    end
  end
end

function M.next_conflict()
  if vim.fn.search("^<<<<<<< ", "w") == 0 then
    M.conflicts()
  end
end

---@param side "yours"|"theirs"|"both"
function M.keep(side)
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local conflicts = M.parse_conflicts(lines)
  if #conflicts == 0 then
    notify("There is no conflict in this file.")
    return
  end
  local conflict = conflicts[nearest(conflicts)]
  vim.api.nvim_buf_set_lines(0, conflict.first - 1, conflict.last, false, M.pick_side(lines, conflict, side))
  scan(vim.api.nvim_get_current_buf())
  if #conflicts > 1 then
    M.next_conflict()
  end
end

for name, action in pairs({
  keep_yours = function() M.keep("yours") end,
  keep_theirs = function() M.keep("theirs") end,
  keep_both = function() M.keep("both") end,
  next_conflict = function() M.next_conflict() end,
  compare = function() require("gitsigns").diffthis() end,
  save = function() vim.cmd("write") end,
}) do
  NvimGit[name] = function()
    vim.api.nvim_set_current_win(vim.fn.getmousepos().winid) -- a click there does not focus it
    action()
  end
end

--- Everything resolved: finish what the conflict interrupted.
---@param r? config.git.Repo the current one by default
function M.continue(r)
  r = r or repo()
  local operation = r and r:operation()
  if not r or not operation then
    notify("No merge or rebase is in progress.")
    return
  end
  if #r:conflicts() > 0 then
    M.conflicts(r)
  elseif operation == "merge" then
    M.window(r)
  else
    r:run({ operation, "--continue" }, function() notify("Finished the " .. operation .. ".") end, {
      on_fail = r:stopped(),
    })
  end
end

---@param r? config.git.Repo the current one by default
function M.abort(r)
  r = r or repo()
  local operation = r and r:operation()
  if not r or not operation then
    notify("No merge or rebase is in progress.")
  elseif sure(("Give up on this %s and go back to how things were?"):format(operation), "Give up") then
    r:run({ operation, "--abort" }, function() notify("Back to before the " .. operation .. ".") end)
  end
end

--- List the conflicted files. This is where every interrupted merge lands.
---@param r? config.git.Repo the current one by default
function M.conflicts(r)
  r = r or repo()
  if not r then
    return
  end
  local files = r:conflicts()
  if #files == 0 then
    if r:operation() then
      M.continue(r)
    else
      notify("There are no conflicts.")
    end
    return
  end

  local rows = {}
  for _, path in ipairs(files) do
    rows[#rows + 1] = {
      path,
      function()
        local full = vim.fs.joinpath(r.dir, path)
        local marker = vim.uv.fs_stat(full) and M.marker_line(vim.fn.readfile(full))
        if marker then
          vim.cmd.edit(vim.fn.fnameescape(full))
          vim.fn.cursor(marker, 1)
          return
        end
        -- Deleted on one side, or not text: nothing to merge line by line.
        local choice =
          vim.fn.confirm(path .. "\nOne side deleted or replaced this file.", "&Keep it\n&Delete it\n&Later", 3)
        if choice < 3 and choice > 0 then
          local args = choice == 1 and { "add", "--", path } or { "rm", "--quiet", "--", path }
          r:run(vim.list_extend({ "--literal-pathspecs" }, args), function() M.conflicts(r) end)
        end
      end,
    }
  end
  if r:operation() then
    rows[#rows + 1] = { "Give up on this " .. r:operation(), function() M.abort(r) end }
  end
  menu(#files == 1 and "1 file has conflicts" or (#files .. " files have conflicts"), rows)
end

-- Saving a file with no markers left is what tells git it is resolved.
local function after_save(buf)
  local r = vim.api.nvim_get_current_buf() == buf and root()
  if not r or vim.b[buf].git_conflicts then
    return
  end
  r = setmetatable({ dir = r }, Repo)
  local path = vim.fs.relpath(r.dir, vim.api.nvim_buf_get_name(buf))
  if not path or not vim.list_contains(r:conflicts(), path) then
    return
  end
  -- What is left of a conflict, or a Markdown heading: only the reader can tell.
  local line = vim.fn.index(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "=======") + 1
  if line > 0 then
    vim.fn.cursor(line, 1)
    local question = ('Line %d is still "=======".\nIs %s resolved?'):format(line, path)
    if vim.fn.confirm(question, "&Yes, it belongs there\n&Not yet", 2) ~= 1 then
      return
    end
  end
  r:run({ "--literal-pathspecs", "add", "--", path }, function()
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      vim.wo[win][0].winbar = ""
    end
    local left = #r:conflicts()
    notify(left == 0 and "All conflicts are resolved." or ("%s is resolved. %d left."):format(path, left))
    if left > 0 then
      M.conflicts(r)
    elseif r:operation() then
      M.continue(r)
    end
  end)
end

function M.setup()
  local group = vim.api.nvim_create_augroup("git_conflicts", { clear = true })
  setup_panel(group)
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWinEnter", "FileChangedShellPost" }, {
    group = group,
    callback = function(event) scan(event.buf) end,
  })
  vim.api.nvim_create_autocmd({ "TextChanged", "InsertLeave" }, {
    group = group,
    callback = function(event)
      if vim.b[event.buf].git_conflicts then
        scan(event.buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    callback = function(event)
      -- Set once a buffer has shown a conflict; ordinary saves never run git.
      if vim.b[event.buf].git_conflict_diagnostics ~= nil then
        scan(event.buf)
        after_save(event.buf)
      end
    end,
  })
end

return M

-- One git flow, JetBrains style: a Commit window, plus dialogs for push, pull,
-- branches, history and stashes, and a button bar on conflicted files. Every step
-- is an action (config/actions.lua) or a button that says what it does.
--
-- gitsigns.nvim draws the changed files and the side-by-side diff. Everything
-- here is plain `git`, so the terminal and other tools always agree with it.
local M = {}

local function notify(message, level) vim.notify(message, level or vim.log.levels.INFO, { title = "Git" }) end

local function fail(message) notify(message, vim.log.levels.ERROR) end

--- The repository of the current file, else of the working directory.
---@return string|nil
local function root()
  if vim.t.git_root then
    return vim.t.git_root -- the Commit window's own buffers are not files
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

function Repo:conflicts() return self:lines("diff", "--name-only", "--diff-filter=U") end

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

-- The diff colours, with text that stays readable in a window without focus.
local function button_colors()
  local text = vim.api.nvim_get_hl(0, { name = "Normal", link = false }).fg
  for name, source in pairs({ [""] = "CursorLine", Green = "DiffAdd", Red = "DiffDelete", Blue = "DiffChange" }) do
    local bg = vim.api.nvim_get_hl(0, { name = source, link = false }).bg
    vim.api.nvim_set_hl(0, "GitButton" .. name, { fg = text, bg = bg })
  end
end

---@param buttons { [1]: string, [2]: string, [3]: string }[] function name, label, highlight
local function bar(buttons)
  return table.concat(
    vim.tbl_map(
      function(button) return ("%%@v:lua.NvimGit.%s@%%#%s# %s %%*%%X"):format(button[1], button[3], button[2]) end,
      buttons
    )
  ) .. "%<"
end

-- The Commit window --------------------------------------------------------

-- One draft for the session, so closing the window never loses a message.
local message_buf
local amend = false

local function panel_window()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.w[win].git_commit_panel then
      return win
    end
  end
end

local function message_window()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_buf(win) == message_buf then
      return win
    end
  end
end

local function draw_message_bar()
  local win = message_window()
  if win then
    vim.wo[win][0].winbar = bar({
      { "commit", amend and "✓ Amend" or "✓ Commit", "GitButtonGreen" },
      { "commit_and_push", "✓ and push", "GitButtonGreen" },
      { "amend", amend and "☑ Amend" or "☐ Amend", "GitButton" },
    })
  end
end

local function set_message(text)
  vim.api.nvim_buf_set_lines(message_buf, 0, -1, false, vim.split(text, "\n"))
  vim.bo[message_buf].modified = false
end

local function get_message() return vim.trim(table.concat(vim.api.nvim_buf_get_lines(message_buf, 0, -1, false), "\n")) end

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

--- Add the message box and buttons to gitsigns' panel of changed files.
local function dress_panel(panel_buf)
  local panel = vim.fn.bufwinid(panel_buf)
  if panel == -1 then
    return
  end
  vim.w[panel].git_commit_panel = true
  vim.wo[panel][0].winbar = bar({
    { "stage", "Stage/unstage", "GitButton" },
    { "stage_all", "Stage all", "GitButton" },
    { "discard", "Discard", "GitButtonRed" },
  })

  -- Without nowait each tick would wait to see whether it is Space Space.
  local space = vim.fn.maparg("<Space>", "n", false, true)
  if space.callback and space.buffer == 1 then
    vim.keymap.set("n", "<Space>", space.callback, { buffer = panel_buf, nowait = true, desc = "Stage or unstage" })
  end

  ensure_message_buffer()
  local win = vim.api.nvim_open_win(message_buf, false, { win = panel, split = "below", height = 8 })
  for option, value in pairs({ number = false, signcolumn = "no", wrap = true, spell = true, winfixheight = true }) do
    vim.wo[win][0][option] = value
  end
  draw_message_bar()
  vim.api.nvim_exec_autocmds("BufEnter", { buffer = message_buf })
end

local function close_window()
  if panel_window() and #vim.api.nvim_list_tabpages() > 1 then
    vim.cmd.tabclose()
  end
end

--- Open the Commit window, or go to it, or close it when already there.
function M.window()
  if panel_window() then
    close_window()
    return
  end
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
      if vim.w[win].git_commit_panel then
        vim.api.nvim_set_current_tabpage(tab)
        return
      end
    end
  end

  local r = repo()
  if not r then
    return
  end
  if #r:conflicts() > 0 then
    M.conflicts()
    return
  end
  if r:read("status", "--porcelain") == "" and r:operation() ~= "merge" then
    notify("Nothing to commit. Every change is already committed.")
    return
  end

  ensure_message_buffer()
  local prepared = r:operation() == "merge" and r:read("rev-parse", "--git-path", "MERGE_MSG")
  if prepared and get_message() == "" then
    local path = prepared:sub(1, 1) == "/" and prepared or vim.fs.joinpath(r.dir, prepared)
    local lines = vim.uv.fs_stat(path) and vim.fn.readfile(path) or {}
    set_message(table.concat(vim.tbl_filter(function(line) return line:sub(1, 1) ~= "#" end, lines), "\n"))
  end

  -- The panel lists saved files.
  vim.cmd("silent! wall")
  require("gitsigns").diff(nil, nil, {}, function()
    vim.schedule(function()
      if vim.bo.filetype == "gitsigns-diff" then
        vim.t.git_root = r.dir
        dress_panel(vim.api.nvim_get_current_buf())
      end
    end)
  end)
end

--- Commit what is staged. From anywhere else, open the Commit window first.
---@param on_done? fun()
function M.commit(on_done)
  if not panel_window() then
    M.window()
    return
  end
  local r = repo()
  if not r then
    return
  end

  local text = get_message()
  if text == "" then
    if vim.api.nvim_get_current_buf() == message_buf then
      notify("Type a commit message first.", vim.log.levels.WARN)
    end
    vim.api.nvim_set_current_win(message_window() or 0)
    vim.cmd.startinsert()
    return
  end

  vim.cmd("silent! wall")
  if not amend and r:read("diff", "--cached", "--quiet") and r:operation() ~= "merge" then
    local files = r:lines("status", "--porcelain", "--untracked-files=all")
    if #files == 0 then
      notify("Nothing to commit.")
      return
    end
    local question = ("Nothing is staged yet.\nCommit all %d changed files?"):format(#files)
    if vim.fn.confirm(question, "Commit &all\n&Cancel", 1) ~= 1 then
      return
    end
    local _, err = r:read("add", "--all")
    if err:match("^fatal") or err:match("^error") then
      fail(err)
      return
    end
  end

  local args = { "commit", "--file=-" }
  if amend then
    args[#args + 1] = "--amend"
  end
  r:run(args, function()
    amend = false
    set_message("")
    draw_message_bar()
    vim.cmd.stopinsert()
    notify("Committed " .. (r:read("log", "-1", "--format=%h %s") or ""))
    if r:read("status", "--porcelain") == "" then
      close_window()
    end
    if on_done then
      on_done()
    end
  end, { stdin = text .. "\n" })
end

function M.toggle_amend()
  local r = repo()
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

--- The file shown in the current window, or beside the Commit window's list.
---@return string|nil path relative to the repository
local function current_path(r)
  local wins = panel_window() and vim.api.nvim_tabpage_list_wins(0) or { 0 }
  for _, win in ipairs(wins) do
    local buf = vim.api.nvim_win_get_buf(win)
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].buftype == "" and name ~= "" then
      return vim.fs.relpath(r.dir, name)
    end
    -- A deleted file is only shown as git's copy of it.
    local deleted = name:match("^gitsigns%-%a+://.*%.git/[^:]*:(.+)$")
    if deleted then
      return deleted
    end
  end
end

function M.discard_file()
  vim.cmd("silent! wall")
  local r = repo()
  local path = r and current_path(r)
  if not r or not path then
    notify("Open the file to discard first.", vim.log.levels.WARN)
    return
  end
  local tracked = r:read("cat-file", "-e", "HEAD:" .. path) ~= nil
  local question = tracked and ("Throw away every change to %s?"):format(path) or ("%s is new. Delete it?"):format(path)
  if not sure(question .. "\nThis cannot be undone.", tracked and "Discard" or "Delete") then
    return
  end
  if tracked then
    r:run({ "restore", "--source=HEAD", "--staged", "--worktree", "--", path })
    return
  end
  r:run({ "rm", "--cached", "--quiet", "--ignore-unmatch", "--", path }, function()
    local full = vim.fs.joinpath(r.dir, path)
    local buf = vim.fn.bufnr(full)
    vim.fn.delete(full)
    if buf ~= -1 then
      -- Wiped, not just unloaded: gitsigns unloads it itself later and fails if it already is.
      Snacks.bufdelete({ buf = buf, force = true, wipe = true })
    end
    changed()
  end)
end

function NvimGit.commit() M.commit() end
function NvimGit.commit_and_push() M.commit(M.push) end
function NvimGit.amend() M.toggle_amend() end
function NvimGit.discard() M.discard_file() end
function NvimGit.stage()
  local panel = panel_window()
  if panel then
    vim.api.nvim_set_current_win(panel)
    vim.api.nvim_feedkeys(" ", "m", false)
  end
end
function NvimGit.stage_all()
  local r = repo()
  if r then
    vim.cmd("silent! wall")
    r:run({ "add", "--all" })
  end
end

-- Push and pull ------------------------------------------------------------

--- `refs/remotes/...` of the current branch, or nil when never pushed.
function Repo:upstream() return self:read("rev-parse", "--abbrev-ref", "@{upstream}") end

function M.push()
  local r = repo()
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
          M.pull(M.push)
        end
      else
        fail(output)
      end
    end,
  })
end

---@param on_done? fun()
function M.pull(on_done)
  local r = repo()
  if not r then
    return
  end
  if not r:upstream() then
    notify("This branch is not on a remote yet. Push it first.", vim.log.levels.WARN)
    return
  end
  vim.cmd("silent! wall")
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
        M.conflicts() -- the pull worked, putting uncommitted work back did not
        return
      end
      notify(("Pulled %s new commit%s."):format(behind, behind == "1" and "" or "s"))
      if on_done then
        on_done()
      end
    end, { on_fail = M.after_failure })
  end)
end

--- A merge-like command stopped: on conflicts, which is normal, or on an error.
function M.after_failure(output)
  local r = repo()
  if r and #r:conflicts() > 0 then
    M.conflicts()
  else
    fail(output)
  end
end

-- Branches -----------------------------------------------------------------

--- Switch branches, offering to carry uncommitted changes across.
function Repo:switch(args)
  vim.cmd("silent! wall")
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
      self:run({ "stash", "push", "--include-untracked", "--message", "Before switching branches" }, function()
        self:run(vim.list_extend({ "switch" }, args), function()
          self:run({ "stash", "pop" }, function() notify("On branch " .. args[#args] .. ".") end, {
            on_fail = M.after_failure,
          })
        end, {
          on_fail = function(err)
            self:run({ "stash", "pop" })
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
      r:run(
        { "merge", "--no-edit", name },
        function() notify("Merged " .. name .. ".") end,
        { on_fail = M.after_failure }
      )
    end)
    add("Rebase the current branch onto it", function()
      r:run({ "rebase", "--autostash", name }, function() notify("Rebased onto " .. name .. ".") end, {
        on_fail = M.after_failure,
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

function M.branches()
  local r = repo()
  if not r then
    return
  end
  local rows = { { "+ New branch", function() M.new_branch() end } }
  local format = "%(HEAD)\t%(refname)\t%(refname:short)\t%(symref)\t%(committerdate:relative)"
  for _, line in
    ipairs(r:lines("for-each-ref", "--sort=-committerdate", "--format=" .. format, "refs/heads", "refs/remotes"))
  do
    local head, ref, name, symref, age = unpack(vim.split(line, "\t"))
    if symref == "" then
      local branch = { name = name, current = head == "*", remote = vim.startswith(ref, "refs/remotes/") }
      rows[#rows + 1] = {
        ("%s %s   %s"):format(branch.current and "●" or " ", name, age),
        function() branch_menu(r, branch) end,
      }
    end
  end
  menu("Branches", rows)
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
            r:run({ "revert", "--no-edit", commit }, function() notify("Reverted.") end, { on_fail = M.after_failure })
          end,
        },
        {
          "Copy it onto the current branch (cherry-pick)",
          function()
            r:run({ "cherry-pick", commit }, function() notify("Copied.") end, { on_fail = M.after_failure })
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
  vim.cmd("silent! wall")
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
  for _, line in ipairs(r:lines("stash", "list", "--format=%gd\t%s   %cr")) do
    local ref, title = line:match("^(.-)\t(.*)$")
    rows[#rows + 1] = {
      title,
      function()
        menu(title, {
          {
            "Bring the changes back",
            function() r:run({ "stash", "pop", ref }, nil, { on_fail = M.after_failure }) end,
          },
          {
            "Bring them back and keep a copy",
            function() r:run({ "stash", "apply", ref }, nil, { on_fail = M.after_failure }) end,
          },
          { "Show the changes", function() require("gitsigns").diff(ref .. "^1.." .. ref) end },
          {
            "Delete",
            function()
              if sure("Delete these changes for good?\n" .. title, "Delete") then
                r:run({ "stash", "drop", ref })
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
  local conflicts = M.parse_conflicts(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  local had = vim.b[buf].git_conflicts
  vim.b[buf].git_conflicts = #conflicts > 0 and #conflicts or nil
  vim.api.nvim_buf_clear_namespace(buf, conflict_ns, 0, -1)
  if #conflicts == 0 and not had then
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
  elseif #conflicts == 0 then
    vim.diagnostic.enable(vim.b[buf].git_conflict_diagnostics ~= false, { bufnr = buf })
  end

  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if #conflicts > 0 then
      local function short(label) return vim.fn.strcharpart(label, 0, 20):gsub("%%", "%%%%") end
      vim.wo[win][0].winbar = bar({
        { "next_conflict", ("%d conflict%s: next"):format(#conflicts, #conflicts == 1 and "" or "s"), "GitButton" },
        { "keep_yours", "Keep upper (" .. short(conflicts[1].yours) .. ")", "GitButtonBlue" },
        { "keep_theirs", "Keep lower (" .. short(conflicts[1].theirs) .. ")", "GitButtonGreen" },
        { "keep_both", "Keep both", "GitButton" },
        { "compare", "Side by side", "GitButton" },
      })
    elseif had then
      vim.wo[win][0].winbar = bar({ { "save", "All resolved: save the file to finish", "GitButtonGreen" } })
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

for name, side in pairs({ keep_yours = "yours", keep_theirs = "theirs", keep_both = "both" }) do
  NvimGit[name] = function()
    vim.api.nvim_set_current_win(vim.fn.getmousepos().winid)
    M.keep(side)
  end
end
function NvimGit.next_conflict() M.next_conflict() end
function NvimGit.compare() require("gitsigns").diffthis() end
function NvimGit.save() vim.cmd("write") end

--- Everything resolved: finish what the conflict interrupted.
function M.continue()
  local r = repo()
  local operation = r and r:operation()
  if not r or not operation then
    notify("No merge or rebase is in progress.")
    return
  end
  if #r:conflicts() > 0 then
    M.conflicts()
  elseif operation == "merge" then
    M.window()
  else
    r:run({ operation, "--continue" }, function() notify("Finished the " .. operation .. ".") end, {
      on_fail = M.after_failure,
    })
  end
end

function M.abort()
  local r = repo()
  local operation = r and r:operation()
  if not r or not operation then
    notify("No merge or rebase is in progress.")
  elseif sure(("Give up on this %s and go back to how things were?"):format(operation), "Give up") then
    r:run({ operation, "--abort" }, function() notify("Back to before the " .. operation .. ".") end)
  end
end

--- List the conflicted files. This is where every interrupted merge lands.
function M.conflicts()
  local r = repo()
  if not r then
    return
  end
  local files = r:conflicts()
  if #files == 0 then
    if r:operation() then
      M.continue()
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
        if vim.uv.fs_stat(full) and #M.parse_conflicts(vim.fn.readfile(full)) > 0 then
          vim.cmd.edit(vim.fn.fnameescape(full))
          vim.fn.cursor(1, 1)
          vim.fn.search("^<<<<<<< ", "cW")
          return
        end
        -- Deleted on one side, or not text: nothing to merge line by line.
        local choice =
          vim.fn.confirm(path .. "\nOne side deleted or replaced this file.", "&Keep it\n&Delete it\n&Later", 3)
        if choice < 3 and choice > 0 then
          r:run(choice == 1 and { "add", "--", path } or { "rm", "--quiet", "--", path }, function() M.conflicts() end)
        end
      end,
    }
  end
  if r:operation() then
    rows[#rows + 1] = { "Give up on this " .. r:operation(), M.abort }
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
  r:run({ "add", "--", path }, function()
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      vim.wo[win][0].winbar = ""
    end
    local left = #r:conflicts()
    notify(left == 0 and "All conflicts are resolved." or ("%s is resolved. %d left."):format(path, left))
    if left > 0 then
      M.conflicts()
    elseif r:operation() then
      M.continue()
    end
  end)
end

function M.setup()
  local group = vim.api.nvim_create_augroup("git_conflicts", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = button_colors })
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

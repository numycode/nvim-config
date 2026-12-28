-- Everyday file operations and the terminal: the buttons above the explorer, its
-- right-click menu, and the same actions by name. In the explorer they work on the
-- selected row, anywhere else on the open file.
local M = {}

local function notify(message, level) vim.notify(message, level or vim.log.levels.INFO, { title = "Files" }) end

local function explorer() return Snacks.picker.get({ source = "explorer" })[1] end

--- The explorer's selected row when it has the focus, else the open file.
---@return string|nil path
local function target()
  local tree = explorer()
  if tree and tree:is_focused() then
    local item = tree:current()
    return item and item.file or tree:cwd()
  end
  local name = vim.api.nvim_buf_get_name(0)
  return vim.bo.buftype == "" and name ~= "" and vim.uv.fs_stat(name) and name or nil
end

--- The folder new things go in: the target itself, or the one it is in.
local function folder()
  local path = target()
  if not path then
    return vim.fn.getcwd()
  end
  return vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
end

local function short(path) return vim.fn.fnamemodify(path, ":~:.") end

--- Show `path` in the explorer, if that is open.
local function reveal(path)
  if explorer() then
    require("snacks.explorer.tree"):refresh(vim.fs.dirname(path))
    Snacks.explorer.reveal({ file = path })
  end
end

---@param prompt string
---@param default string
---@param base string folder a relative answer is in
---@param callback fun(path: string, is_folder: boolean)
local function ask_path(prompt, default, base, callback)
  vim.ui.input({ prompt = prompt, default = default }, function(value)
    value = value and vim.trim(value) or ""
    if value == "" or value == default then
      return
    end
    local typed = vim.fs.normalize(value)
    local path = typed:sub(1, 1) == "/" and typed or vim.fs.joinpath(base, typed)
    if vim.uv.fs_lstat(path) then
      notify(short(path) .. " already exists.", vim.log.levels.WARN)
      return
    end
    callback(path, value:sub(-1) == "/")
  end)
end

local function make_folder(path) return pcall(vim.fn.mkdir, path, "p") end

function M.new_file()
  local dir = folder()
  ask_path("New file in " .. short(dir) .. "/", "", dir, function(path, is_folder)
    if not make_folder(is_folder and path or vim.fs.dirname(path)) then
      notify("Could not create " .. short(path), vim.log.levels.ERROR)
      return
    end
    if not is_folder then
      local file, err = vim.uv.fs_open(path, "wx", 438) -- 0666; fails if it exists by now
      if not file then
        notify(err or "Could not create the file.", vim.log.levels.ERROR)
        return
      end
      vim.uv.fs_close(file)
      require("config.tabs").open(vim.fn.bufadd(path))
      vim.bo.buflisted = true
    end
    reveal(path)
  end)
end

function M.new_folder()
  local dir = folder()
  ask_path("New folder in " .. short(dir) .. "/", "", dir, function(path)
    if make_folder(path) then
      reveal(path)
    else
      notify("Could not create " .. short(path), vim.log.levels.ERROR)
    end
  end)
end

--- Rename, or move by changing the folder part.
function M.rename()
  local path = target()
  if not path then
    notify("Choose a file first.", vim.log.levels.WARN)
    return
  end
  local cwd = vim.fn.getcwd()
  ask_path("Rename or move to", vim.fs.relpath(cwd, path) or path, cwd, function(to)
    -- Also moves the open tab and tells the language servers, which fix imports.
    Snacks.rename.rename_file({
      from = path,
      to = to,
      on_rename = function(new, old)
        if explorer() then
          require("snacks.explorer.tree"):refresh(vim.fs.dirname(old))
        end
        reveal(new)
      end,
    })
  end)
end

function M.duplicate()
  local path = target()
  if not path then
    notify("Choose a file first.", vim.log.levels.WARN)
    return
  end
  local cwd = vim.fn.getcwd()
  ask_path("Copy to", vim.fs.relpath(cwd, path) or path, cwd, function(to)
    make_folder(vim.fs.dirname(to))
    Snacks.picker.util.copy_path(path, to)
    reveal(to)
  end)
end

function M.delete()
  local actions = require("snacks.explorer.actions")
  local tree = explorer()
  local paths = { target() }
  if tree and tree:is_focused() then
    paths = vim.tbl_map(function(item) return item.file end, tree:selected({ fallback = true }))
  end
  if #paths == 0 then
    notify("Choose a file first.", vim.log.levels.WARN)
    return
  end
  -- The open tabs of what goes: the file itself, or everything in the folder.
  local function tabs(path)
    return vim.tbl_filter(function(buf)
      local name = vim.api.nvim_buf_get_name(buf)
      return vim.bo[buf].buftype == "" and (name == path or vim.startswith(name, path .. "/"))
    end, vim.api.nvim_list_bufs())
  end
  local unsaved = vim.iter(paths):map(tabs):flatten():any(function(buf) return vim.bo[buf].modified end)
  local trash = vim.iter(actions.get_trash_cmds("")):any(function(cmd) return vim.fn.executable(cmd[1]) == 1 end)
  local what = #paths == 1 and short(paths[1]) or #paths .. " files"
  local question = trash and ("Move %s to the trash?"):format(what)
    or ("Delete %s for good?\nThere is no trash here."):format(what)
  if unsaved then
    question = question .. "\nIt has unsaved changes, and those will be lost."
  end
  if vim.fn.confirm(question, "&Delete\n&Cancel", trash and not unsaved and 1 or 2) ~= 1 then
    return
  end
  for _, path in ipairs(paths) do
    local ok, err = actions.trash(path)
    if ok then
      for _, buf in ipairs(tabs(path)) do
        Snacks.bufdelete({ buf = buf, force = true })
      end
    else
      notify(("Could not delete %s\n%s"):format(short(path), err), vim.log.levels.ERROR)
    end
    require("snacks.explorer.tree"):refresh(vim.fs.dirname(path))
  end
  if tree then
    tree.list:set_selected()
    require("snacks.explorer.actions").update(tree, { refresh = true })
  end
end

function M.copy_path()
  local path = target()
  if path then
    vim.fn.setreg("+", path)
    notify("Copied " .. short(path))
  end
end

--- Save every open file, before something reads them from disk.
---@return boolean saved false when a file could not be written, which it reports
function M.save_all()
  -- With 'confirm', a read-only file would raise a question that silent! hides.
  local confirm = vim.o.confirm
  vim.o.confirm = false
  vim.cmd("silent! wall")
  vim.o.confirm = confirm
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].modified and vim.bo[buf].buftype == "" and name ~= "" then
      notify(("Stopped: could not save %s"):format(short(name)), vim.log.levels.ERROR)
      return false
    end
  end
  return true
end

-- Terminal -----------------------------------------------------------------

--- Open the terminal, go to it, or hide it when already in it.
function M.terminal()
  for _, terminal in ipairs(Snacks.terminal.list()) do
    if terminal.buf == vim.api.nvim_get_current_buf() then
      terminal:hide()
      return
    end
  end
  Snacks.terminal.focus()
end

--- A terminal already in the selected folder.
function M.terminal_here() Snacks.terminal.focus(nil, { cwd = folder() }) end

-- Buttons and menu ---------------------------------------------------------

-- Click labels can only call global functions.
_G.NvimFiles = {}

for name, action in pairs({ new = "new_file", rename = "rename", delete = "delete" }) do
  NvimFiles[name] = function()
    local tree = explorer()
    if tree then
      tree:focus("list")
      M[action]()
    end
  end
end

function NvimFiles.more()
  local tree = explorer()
  if tree then
    tree:focus("list")
    vim.schedule(function() vim.cmd("popup! Files") end)
  end
end

--- The buttons above the explorer. Set once it is shown, as snacks blanks the option.
function M.add_bar(picker)
  local pill = require("config.look").pill
  local parts = {}
  for _, button in ipairs({ { "new", "New" }, { "rename", "Rename" }, { "delete", "Delete" }, { "more", "More" } }) do
    parts[#parts + 1] = ("%%@v:lua.NvimFiles.%s@%s%%X"):format(button[1], pill(button[2], "Soft"))
  end
  local root = picker.layout.root
  root.opts.wo.winbar = table.concat(parts, "")
  vim.wo[root.win].winbar = root.opts.wo.winbar
  picker.layout:update() -- the list is now one row shorter
end

--- Right click in the explorer: select that row, then show the menu.
function M.right_click(tree)
  local mouse = vim.fn.getmousepos()
  local index = tree.list:row2idx(mouse.line)
  if mouse.winid == tree.list.win.win and index then
    tree.list:view(index)
  end
  vim.schedule(function() vim.cmd("popup! Files") end)
end

function M.setup()
  for _, item in ipairs({
    { "New file", "File: New file" },
    { "New folder", "File: New folder" },
    { "Rename or move", "File: Rename or move" },
    { "Copy to", "File: Copy to" },
    { "Delete", "File: Delete" },
    { "Copy path", "File: Copy path" },
    { "Open terminal here", "Window: Terminal in this folder" },
  }) do
    vim.cmd(("anoremenu Files.%s <Cmd>Action %s<CR>"):format(item[1]:gsub(" ", "\\ "), item[2]))
  end
end

return M

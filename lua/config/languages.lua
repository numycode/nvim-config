-- Languages beyond the ones set up in servers.lua, the way VS Code does it: open
-- a file, get told support exists, and "Code: Install language support" fetches
-- the language server, parser and debugger. Nothing is downloaded unasked.
--
-- There is no list to maintain: what Mason has installed is what runs.
local M = {}

-- Servers that attach to a language without being its language support: linters,
-- spelling checkers, CSS frameworks. Ones claiming many filetypes are detected.
local MANY = 8
local extras = {
  bacon_ls = true,
  eslint = true,
  golangci_lint_ls = true,
  oxlint = true,
  rubocop = true,
  rust_glancer = true,
  standardrb = true,
  stimulus_ls = true,
  stylelint_lsp = true,
  tflint = true,
  vale_ls = true,
}

-- Taken without asking where Mason offers several.
local preferred = {
  "clangd",
  "cmake",
  "dockerls",
  "elixirls",
  "gopls",
  "intelephense",
  "jdtls",
  "kotlin_language_server",
  "lemminx",
  "nil_ls",
  "omnisharp",
  "r_language_server",
  "ruby_lsp",
  "rust_analyzer",
  "sqls",
  "terraformls",
  "texlab",
}

-- The rest of mason-nvim-dap's adapters duplicate one of these or run.lua's.
local debuggers = { "codelldb", "delve", "bash", "coreclr", "php", "kotlin", "dart", "haskell" }

--- Language servers for a filetype, leaving out linters and the like.
---@param filetype string
---@return string[]
function M.servers(filetype)
  local map = require("mason-lspconfig.filetype_mappings")
  if not map[filetype] or filetype == "text" then
    return {}
  end

  local uses = {}
  for _, names in pairs(map) do
    for _, name in ipairs(names) do
      uses[name] = (uses[name] or 0) + 1
    end
  end

  return vim.tbl_filter(function(name) return uses[name] <= MANY and not extras[name] end, map[filetype])
end

--- Whether servers.lua already looks after this language.
local function configured(names)
  local servers = require("config.servers")
  return vim.iter(names):any(function(name) return servers[name] ~= nil end)
end

local function enable(names)
  local capabilities = require("config.lsp").capabilities()
  for _, name in ipairs(names) do
    vim.lsp.config(name, { capabilities = capabilities })
  end
  vim.lsp.enable(names)
end

local function start_highlighting(buf)
  if vim.api.nvim_buf_is_valid(buf) and pcall(vim.treesitter.start, buf) then
    vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
  end
end

local seen = {}

local function on_filetype(event)
  local buf, filetype = event.buf, event.match
  if vim.bo[buf].buftype ~= "" then
    return
  end

  -- Before looking for a server: some languages, such as CSV, only have a parser.
  if not vim.list_contains(require("config.parsers").filetypes, filetype) then
    start_highlighting(buf)
  end
  local names = M.servers(filetype)
  if #names == 0 then
    return
  end
  if seen[filetype] or configured(names) then
    return
  end
  seen[filetype] = true

  -- Reads Mason's registry, so not in the way of opening the file.
  vim.schedule(function()
    local installed = require("mason-lspconfig").get_installed_servers()
    local mine = vim.tbl_filter(function(name) return vim.list_contains(installed, name) end, names)
    if #mine > 0 then
      enable(mine)
    else
      vim.notify(
        ('Support for %s is available.\nPress Space twice and run "Install language support".'):format(filetype),
        vim.log.levels.INFO,
        { title = "Languages", timeout = false }
      )
    end
  end)
end

--- Pick the language server to install, asking only when there is no clear one.
local function choose_server(filetype, callback)
  local names = M.servers(filetype)
  if #names == 0 or configured(names) then
    return callback(nil)
  end
  for _, name in ipairs(names) do
    if #names == 1 or vim.list_contains(preferred, name) then
      return callback(name)
    end
  end
  vim.ui.select(names, { prompt = "Language server for " .. filetype }, function(name)
    if name then
      callback(name)
    end
  end)
end

---@param filetype string
---@return string|nil package Mason's name for the debugger
function M.debugger(filetype)
  local filetypes = require("mason-nvim-dap.mappings.filetypes")
  for _, name in ipairs(debuggers) do
    if vim.list_contains(filetypes[name], filetype) then
      return require("mason-nvim-dap.mappings.source").nvim_dap_to_package[name]
    end
  end
end

--- Install whatever the current file's language is missing.
function M.install()
  local buf, filetype = vim.api.nvim_get_current_buf(), vim.bo.filetype
  local registry = require("mason-registry")

  local function notify(message, level) vim.notify(message, level or vim.log.levels.INFO, { title = "Languages" }) end

  local function install(name, on_success)
    local ok, package = pcall(registry.get_package, name)
    if not ok then
      notify(name .. " is not in Mason's registry.", vim.log.levels.ERROR)
      return false
    end
    if package:is_installed() then
      on_success()
      return false
    end
    if not package:is_installing() then
      package:install({}, function(success)
        vim.schedule(function()
          if success then
            notify(name .. " is installed.")
            on_success()
          else
            -- Usually a missing toolchain: gopls needs go, for one.
            notify(name .. " could not be installed. :MasonLog says why.", vim.log.levels.ERROR)
          end
        end)
      end)
    end
    return true
  end

  registry.refresh(vim.schedule_wrap(function(updated)
    -- An older copy of the registry still works offline; none at all does not.
    if not updated and #registry.get_all_package_names() == 0 then
      notify("Could not download Mason's list of tools. :MasonLog says why.", vim.log.levels.ERROR)
      return
    end
    choose_server(filetype, function(server)
      local busy = {}

      if server then
        local package = require("mason-lspconfig.mappings").get_mason_map().lspconfig_to_package[server]
        if package and install(package, function() enable({ server }) end) then
          busy[#busy + 1] = package
        end
      end

      local debugger = M.debugger(filetype)
      if debugger and install(debugger, function() end) then
        busy[#busy + 1] = debugger
      end

      if require("config.parsers").add(filetype, function() start_highlighting(buf) end) then
        busy[#busy + 1] = "syntax highlighting"
      end

      notify(
        #busy > 0 and ("Installing %s."):format(table.concat(busy, ", "))
          or ("Nothing more to install for %s."):format(filetype ~= "" and filetype or "this file")
      )
    end)
  end))
end

function M.setup()
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("languages", { clear = true }),
    callback = on_filetype,
  })
end

return M

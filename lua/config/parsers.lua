-- Treesitter parsers, and the filetypes highlighting is started for.
--
-- Also owns parser installation, so lua/plugins/treesitter.lua (async, at
-- startup) and install.sh (synchronous, during setup) share one code path.
-- lazy.nvim's `build` step is not enough on its own: it only runs when the
-- plugin itself is installed or updated, so adding a parser to this list would
-- never fetch it.
local M = {}

M.parsers = {
  "bash",
  "css",
  "diff",
  "dockerfile",
  "git_config",
  "git_rebase",
  "gitcommit",
  "gitignore",
  "html",
  "javascript",
  "jsdoc",
  "json",
  -- No jsonc parser exists upstream; Neovim maps the jsonc filetype onto the
  -- json parser, so highlighting still works for .jsonc files.
  "lua",
  "luadoc",
  "markdown",
  "markdown_inline",
  "python",
  "query",
  "regex",
  "scss",
  "sql",
  "toml",
  "tsx",
  "typescript",
  "vim",
  "vimdoc",
  "xml",
  "yaml",
}

M.filetypes = {
  "css",
  "diff",
  "dockerfile",
  "gitcommit",
  "gitconfig",
  "gitignore",
  "gitrebase",
  "html",
  "javascript",
  "javascriptreact",
  "json",
  "jsonc",
  "lua",
  "markdown",
  "python",
  "query",
  "scss",
  "sh",
  "sql",
  "toml",
  "typescript",
  "typescriptreact",
  "vim",
  "vimdoc",
  "xml",
  "yaml",
}

--- Put the vendored tree-sitter CLI on PATH when there is no system one.
---@return boolean available
local function ensure_cli()
  if vim.fn.executable("tree-sitter") == 1 then
    return true
  end

  local local_cli =
    vim.fs.joinpath(vim.fs.normalize(vim.fn.stdpath("config")), "node_modules", "tree-sitter-cli", "tree-sitter")

  if vim.fn.filereadable(local_cli) == 1 then
    vim.env.PATH = vim.fs.dirname(local_cli) .. ":" .. vim.env.PATH
  end

  return vim.fn.executable("tree-sitter") == 1
end

local function default_max_jobs()
  local gib = 1024 ^ 3
  local memory = vim.uv.get_total_memory()
  local constrained = vim.uv.get_constrained_memory()
  if constrained > 0 then
    memory = math.min(memory, constrained)
  end
  memory = math.min(memory, vim.uv.get_available_memory())

  -- Upstream otherwise starts up to 100 parser tasks concurrently. Budget one
  -- compiler per 2 GiB, then cap for CPU use and diminishing install returns.
  local memory_jobs = math.max(1, math.floor(memory / (2 * gib)))
  return math.min(memory_jobs, vim.uv.available_parallelism(), 4)
end

--- Install any parser that is not already on disk.
---@param opts? { timeout_ms?: integer, max_jobs?: integer } when timeout_ms is set, block until done
---@return integer installed, integer wanted, string|nil error, string[] missing
function M.ensure(opts)
  opts = opts or {}

  local ok, nts = pcall(require, "nvim-treesitter")
  if not ok then
    return 0, #M.parsers, "nvim-treesitter is not available", vim.deepcopy(M.parsers)
  end

  -- Count only the parsers this config asks for. get_installed() also reports
  -- parsers nvim-treesitter pulled in as dependencies -- `xml` drags in `dtd` --
  -- so a bare count of it can equal #M.parsers while a wanted parser is absent.
  -- That is not hypothetical: a Fedora install reported "26/26 installed" with
  -- `dtd` present and `vimdoc` missing, and a Debian one reported "27/26".
  local function missing_parsers()
    local installed = {}
    for _, name in ipairs(nts.get_installed("parsers") or {}) do
      installed[name] = true
    end
    return vim.tbl_filter(function(name) return not installed[name] end, M.parsers)
  end

  local function report(err)
    local missing = missing_parsers()
    return #M.parsers - #missing, #M.parsers, err, missing
  end

  if #missing_parsers() == 0 then
    return report(nil)
  end

  if not ensure_cli() then
    return report(("tree-sitter CLI not found; run `npm install` in %s"):format(vim.fn.stdpath("config")))
  end

  local max_jobs = opts.max_jobs or default_max_jobs()
  if type(max_jobs) ~= "number" or max_jobs < 1 or max_jobs ~= math.floor(max_jobs) then
    return report("max_jobs must be a positive integer")
  end

  -- Deliberately just the batch and its handle -- see the treesitter notes in
  -- AGENTS.md. nvim-treesitter drops one to three parsers out of a 26-parser
  -- batch and resolves the handle anyway, and neither polling the wanted set
  -- nor reinstalling the shortfall fixed it here: polling to completion stalls
  -- for the whole budget, and a retry loop with stall detection measured
  -- *worse*, 3/26, because it cuts into compiles that were still progressing.
  -- So report the shortfall honestly; install.sh calls ensure() twice, which is
  -- what actually gets all of them in place.
  local done, err = pcall(function()
    local handle = nts.install(missing_parsers(), { max_jobs = max_jobs })
    if opts.timeout_ms and handle and handle.wait then
      handle:wait(opts.timeout_ms)
    end
  end)

  return report((not done) and tostring(err) or nil)
end

--- Install the parser for a language outside the list above.
---@param filetype string
---@param on_done fun()
---@return boolean started false when it is already there, or none exists
function M.add(filetype, on_done)
  local config = require("nvim-treesitter.config")
  local lang = vim.treesitter.language.get_lang(filetype)

  if
    not vim.list_contains(config.get_available(), lang)
    or vim.list_contains(config.get_installed("parsers"), lang)
    or not ensure_cli()
  then
    return false
  end

  require("nvim-treesitter").install({ lang }):await(vim.schedule_wrap(on_done))
  return true
end

return M

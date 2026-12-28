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

---@param dir "parser"|"parser-info"|"queries"
---@param lang string
---@param extension string
---@return string path of an installed parser's file in one of nvim-treesitter's folders
local function installed_file(dir, lang, extension)
  return vim.fs.joinpath(require("nvim-treesitter.config").get_install_dir(dir), lang .. extension)
end

-- Written over the revision of a parser that was removed for being outdated, so
-- that one outside M.parsers is still remembered when its rebuild fails.
local OUTDATED = "outdated"

---@return table<string, string> revisions the parsers on disk were built from
local function built_revisions()
  local revisions = {}
  local dir = require("nvim-treesitter.config").get_install_dir("parser-info")
  for file in vim.fs.dir(dir) do
    local lang = file:match("^(.+)%.revision$")
    if lang then
      revisions[lang] = vim.trim(vim.fn.readblob(vim.fs.joinpath(dir, file)))
    end
  end
  return revisions
end

--- Remove parsers built for an older nvim-treesitter. Its queries are linked from the
--- plugin and so are always current; an old parser rejects them with "Impossible
--- pattern", and on Neovim 0.13 that breaks the command line. Without the pair, Neovim
--- uses its own parser and queries, or no highlighting, until the rebuild is done.
---@return string[] removed or still to rebuild, from any language
function M.remove_outdated()
  local pinned = require("nvim-treesitter.parsers")
  local built = built_revisions()
  local outdated = {}
  for _, lang in ipairs(require("nvim-treesitter").get_installed("parsers")) do
    local info = pinned[lang] and pinned[lang].install_info
    if info and info.revision and info.revision ~= built[lang] then
      vim.fn.writefile({ OUTDATED }, installed_file("parser-info", lang, ".revision"))
      vim.fn.delete(installed_file("queries", lang, ""), "rf") -- a link goes, its target stays
      vim.fn.delete(installed_file("parser", lang, ".so"))
      built[lang] = OUTDATED
    end
  end
  for lang, revision in pairs(built) do
    if revision == OUTDATED and pinned[lang] then
      outdated[#outdated + 1] = lang
    end
  end
  return outdated
end

-- Files opened while their parser was missing have no highlighting yet.
---@param langs string[] the parsers just built, also those outside M.parsers
local function highlight_open_files(langs)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
    local wanted = vim.api.nvim_buf_is_loaded(buf) and vim.list_contains(langs, lang)
    if wanted and not vim.treesitter.highlighter.active[buf] then
      pcall(vim.treesitter.start, buf)
    end
  end
end

--- Install the parsers that are missing, and rebuild outdated ones.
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

  -- Includes languages installed on demand, which are not in M.parsers.
  local pending = M.remove_outdated()

  -- `missing` also names on-demand parsers that were not rebuilt; the counts leave them out.
  local function report(err)
    local missing = missing_parsers()
    local count = #M.parsers - #missing
    local installed = nts.get_installed("parsers")
    for _, name in ipairs(pending) do
      if not vim.list_contains(installed, name) and not vim.list_contains(missing, name) then
        missing[#missing + 1] = name
      end
    end
    return count, #M.parsers, err, missing
  end

  vim.list_extend(pending, missing_parsers())
  pending = vim.list.unique(pending)
  if #pending == 0 then
    return report(nil)
  end

  if not ensure_cli() then
    return report(("tree-sitter CLI not found; run `npm ci` in %s"):format(vim.fn.stdpath("config")))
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
    local handle = nts.install(pending, { max_jobs = max_jobs })
    if opts.timeout_ms and handle and handle.wait then
      handle:wait(opts.timeout_ms)
    elseif handle and handle.await then
      handle:await(vim.schedule_wrap(function() highlight_open_files(pending) end))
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

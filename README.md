# Neovim config

A Neovim IDE that looks and behaves like a JetBrains one: the JetBrains shortcuts, the New UI
Dark colors, run configurations, a debugger, a test runner and clickable tool windows. No distro
base, just [lazy.nvim](https://github.com/folke/lazy.nvim) and a curated plugin set.

Primary languages: **Python** (basedpyright, ruff, uv, debugpy, pytest), **TypeScript and
JavaScript** (ts_ls, eslint, prettier, js-debug, Jest, Vitest). Also covers Lua, Bash,
HTML/CSS/SCSS, JSON, YAML, TOML, Markdown, SQL and XML. Everything else installs on demand, as in
VS Code: see [Other languages](#other-languages).

New here? Press **Space** twice and type what you want to do. That one box finds files
and every command, with its shortcut beside it.

## Requirements

Neovim **0.12+** is required. The 0.11 APIs this config uses (`vim.lsp.config`,
`vim.lsp.foldexpr`, `vim.hl.on_yank`) are not the constraint — `nvim-treesitter`'s `main`
branch calls `vim.list.unique()`, which does not exist before 0.12, and parser installation
fails without it. `install.sh` uses a distribution package when it is new enough and otherwise
stages and validates the upstream tarball before replacing an existing installation.

`./install.sh` installs all of this for you — see [Install](#install). The table below is
what it sets up, and what to install by hand on an unsupported platform.

### Required

| Tool | Used for | macOS | Debian / Ubuntu |
| --- | --- | --- | --- |
| `neovim` ≥ 0.12 | — | `brew install neovim` | installed from the upstream tarball by `install.sh` |
| `git` | lazy.nvim, Mason, gitsigns | preinstalled | `apt install git` |
| `curl`, `unzip`, `tar`, `gzip` | Mason downloads | preinstalled | `apt install curl unzip tar gzip` |
| C compiler + `make` | Treesitter parsers | `xcode-select --install` | `apt install build-essential` |
| `ripgrep` | picker grep | `brew install ripgrep` | `apt install ripgrep` |
| `fd` | picker file listing | `brew install fd` | `apt install fd-find` |
| `node` + `npm` | ts_ls, eslint, emmet, prettierd, tree-sitter CLI, JavaScript debugger. Running a `.ts` file directly needs Node 22.18+ | `brew install node` | `apt install nodejs npm` |
| `python3` | basedpyright, ruff, debugpy | preinstalled | `apt install python3` |
| `uv` | `:UvSync`, venv detection | `brew install uv` | `curl -LsSf https://astral.sh/uv/install.sh \| sh` |
| `gh` | the **GitHub:** actions (pull requests and issues) — run `gh auth login` after | `brew install gh` | installed from the upstream release by `install.sh` |
| `wakatime-cli` | time tracking | installed by `install.sh` to `~/.local/bin` | same |

### Optional

| Tool | Adds |
| --- | --- |
| A Nerd Font | rounded pills and richer icons; the installer uses JetBrainsMono Nerd Font by default |

### Look

- **The background is transparent**, so your terminal's own background shows. For a wallpaper or
  blur, set opacity in the terminal. **View: Toggle transparent background** switches to solid
  colors for this session; `NVIM_TRANSPARENT=0` in your shell makes that the default.
- **The rounded ends need a Nerd Font.** Without one they show as boxes: run
  **View: Toggle icons** for square blocks instead.
- **The cursor glides and scrolling is smooth**, except over SSH, where it would lag.
  **View: Toggle animations** switches that either way.
- **The command line, search and questions open in a box** in the middle of the screen. In a
  question, use the arrows and Enter, click a button, or press the underlined letter.

### SSH and icons

SSH sessions start in plain-icon mode because Neovim runs on the server and cannot detect the
font selected by the client terminal. Run the **View: Toggle icons** action, or `:Icons`, to switch
for the current Neovim process. Nothing is saved.

Use `:Icons nerd` or `:Icons plain` to select a mode directly. To override the SSH default before
startup, use `NVIM_ICONS=nerd nvim` (or `NVIM_ICONS=plain nvim`).

## Install

### One command

Nothing needs to be installed first — not even git. The script clones the config to
`~/.config/nvim` for you, installs every dependency, and sets up plugins and language servers:

```sh
curl -fsSL https://raw.githubusercontent.com/numycode/nvim-config/main/install.sh | bash
```

Then run `nvim`. To pass flags through the pipe, use `bash -s --`:

```sh
curl -fsSL https://raw.githubusercontent.com/numycode/nvim-config/main/install.sh | bash -s -- --check
```

Prefer to read it before running it — always reasonable for a piped installer:

```sh
curl -fsSL https://raw.githubusercontent.com/numycode/nvim-config/main/install.sh -o install.sh
less install.sh
bash install.sh
```

Installing a fork or branch:

```sh
NVIM_CONFIG_REPO=https://github.com/you/fork.git \
NVIM_CONFIG_BRANCH=my-branch \
  bash <(curl -fsSL https://raw.githubusercontent.com/numycode/nvim-config/main/install.sh)
```

### From a clone

```sh
git clone https://github.com/numycode/nvim-config.git ~/.config/nvim
cd ~/.config/nvim
./install.sh
```

It is safe to re-run — every step checks before acting. Run from a clone anywhere else and it
symlinks that directory to `~/.config/nvim`; an existing config is moved aside to
`~/.config/nvim.bak.<timestamp>` after asking.

RHEL and compatible distributions need EPEL for `ripgrep` and `fd-find`. The installer enables
CodeReady Builder (through `subscription-manager` on RHEL), installs the matching EPEL release,
and then installs the normal package set. A subscribed RHEL system is required for that repository.

| Flag | Effect |
| --- | --- |
| `--check` | Report what is missing, change nothing |
| `--dry-run` | Print the commands instead of running them |
| `-y`, `--yes` | Do not prompt |
| `--skip-font` | Do not install the Nerd Font |
| `--no-sync` | Do not run the headless plugin/LSP install |

Several tools come from upstream rather than the system package manager, because the packaged
versions are too old or missing:

- **Neovim** — whenever the packaged build is older than 0.12. The replacement is staged and
  validated under `/opt` before `/opt/nvim` is changed, with a symlink in `/usr/local/bin`.
- **gh** — absent from Debian bookworm. Installed to `~/.local/bin`.
- **uv** — via the official Astral installer.
- **wakatime-cli** — not packaged anywhere. Installed to `~/.local/bin`; see
  [Time tracking](#time-tracking).

On Debian the `fd` binary is installed as `fdfind`; the script symlinks it to `~/.local/bin/fd`
because the snacks picker looks for `fd`. If `~/.local/bin` is not on your `PATH`, the script
adds it for its own run and tells you to persist it in your shell profile.

The final step runs `:Lazy restore` twice, which installs the exact commits pinned in
`lazy-lock.json` rather than updating to latest. The second run moves plugins you already had to
their new commits, which Lazy skips while it is installing missing ones. It then verifies the requested Treesitter and Mason sets rather than
accepting an empty probe, and rebuilds syntax parsers the plugin update has outdated.
Run `:Lazy update` yourself when you actually want newer plugins, then restart Neovim.

### Manual

```sh
git clone https://github.com/numycode/nvim-config.git ~/.config/nvim
cd ~/.config/nvim && npm ci   # provides the tree-sitter CLI for parser builds
nvim                               # lazy.nvim bootstraps, Mason installs servers
```

`npm ci` is what supplies the `tree-sitter` CLI used to compile parsers.
`lua/plugins/treesitter.lua` prefers a system `tree-sitter` if one is on `$PATH` and falls
back to the local `node_modules` copy. A system-wide install works equally well:

```sh
cargo install tree-sitter-cli   # or: npm install -g tree-sitter-cli
```

First launch downloads plugins and language servers, so give it a minute. Check progress
with `:Lazy` and `:Mason`, then `:checkhealth`.

### Platform notes

- **blink.cmp** ships a prebuilt Rust fuzzy matcher, downloaded on first run. On a platform
  with no prebuilt binary, set `fuzzy = { implementation = "lua" }` in
  `lua/plugins/completion.lua`.
- **Terminal**: see [What your terminal can send](#what-your-terminal-can-send).

## Layout

```
install.sh                cross-platform installer (macOS / Debian / Fedora / RHEL)
init.lua                  config.* requires, lazy.nvim bootstrap
colors/
  jetbrains-dark.lua      the New UI Dark color scheme
lua/config/
  options.lua             vim.opt, folding, diagnostics presentation
  actions.lua             every IDE command and its shortcut, in one table
  git.lua                 the git flow: commit, push, pull, branches, conflicts
  files.lua               the file buttons and right-click menu, and the terminal
  help.lua                the box of shortcuts behind `?`
  pointer.lua             the shape of the mouse pointer
  browser.lua             iTerm2's browser or the default one
  languages.lua           every other language, installed on demand
  run.lua                 run configurations: what Run, Debug and Stop do
  look.lua                transparency, pill shapes and colors, animations
  tabs.lua                the tab bar: project button, open files, run widget
  dialog.lua              yes/no questions with buttons
  keymaps.lua             Vim-style motions and small fixes
  autocmds.lua            yank highlight, cursor restore, LspAttach, mkdir-on-write
  lsp.lua                 capabilities + on_attach (buffer-local LSP motions)
  servers.lua             LSP servers and their settings (read by install.sh)
  parsers.lua             treesitter parsers + install (read by install.sh)
  tools.lua               formatters/linters for Mason (read by install.sh)
  python.lua              venv auto-detection, :UvSync / :UvAdd / :UvRun / :RuffCheck
lua/plugins/
  snacks.lua              picker, explorer, terminal, notifier, GitHub
  run.lua                 overseer (tasks), nvim-dap + nvim-dap-view, neotest
  ui.lua                  lualine (the status bar), dropbar, treesitter-context, which-key,
                          tiny-cmdline (floating command line), smear-cursor
  colorscheme.lua         jetbrains-dark (default), tokyonight, catppuccin, gruvbox-material
  completion.lua          blink.cmp (completion and snippets), autopairs
  lsp.lua                 server table, mason + mason-lspconfig
  treesitter.lua          parsers, textobjects, structural motions
  editor.lua              trouble, todo-comments, aerial, flash, surround,
                          multicursor, refactoring, grug-far (replace in files), persistence
  git.lua                 gitsigns (gutter, blame, diffs, list of changes)
  formatting.lua          conform, format on save
  hackatime.lua           time tracking
tests/
  ide.lua                 self-check for the shortcuts, run configurations and git
```

## Opening a folder

`nvim` opens the folder you are in: its files on the left, an empty editor beside them. `nvim some/folder`
opens that one. Arrow keys and Enter open a file; `/` filters the list.

Above the files are `New`, `Rename`, `Delete` and `More`. Right-clicking a file has the same, with
Copy and **Open terminal here**. To move a file, change the folder part of its name in `Rename`.
Nothing here overwrites a file that already exists, and Delete asks first. It moves files to the
trash when the system has a command for that, and says so when it does not.

## New to Vim?

Press `i` to start typing and Escape to stop; the first button in the status bar says which applies.
**Press `?` when not typing** (or click `? Help`) for one box with the few keys worth knowing. The mouse works everywhere.

**Ctrl+`** opens the terminal at the bottom, from anywhere, and hides it again. Whatever was running
in it keeps running. Alt+F12 (Option+F12) does the same.

To continue where you left off, run **File: Restore session**. To switch folders, **File: Open folder**
or **File: Recent projects**.

## Shortcuts

The Linux column is the JetBrains Windows/Linux keymap. The Mac column is the macOS keymap with
**Option standing in for Command**, because a terminal never sees Command. The config picks one by
operating system; `NVIM_KEYMAP=mac nvim` or `NVIM_KEYMAP=linux nvim` overrides it, which is what
you want over SSH from a Mac.

This is still Vim underneath: `i` to type, Escape to stop. Shortcuts on a function key or
Alt/Option also work while typing.

Nothing depends on a shortcut. Every command is also in **Search Everywhere** (press Space twice,
in place of double Shift, which a terminal cannot send) and in `:Action`, as in
`:Action Git: Push` with Tab completion. Right-click opens a context menu. Commands with no
shortcut, such as **Test: Run all**, are only there. **Find action** starts with the ten most common
commands and searches all of them once you type.

### Search

| Action | Linux | Mac |
| --- | --- | --- |
| Everywhere | Space Space | Space Space |
| Find action | Ctrl+Shift+A | Option+Shift+A |
| Find in file | Ctrl+F | Option+F |
| Replace in file | Ctrl+R | Option+R |
| Find in files | Ctrl+Shift+F | Option+Shift+F |
| Replace in files | Ctrl+Shift+R | Option+Shift+R |
| Next match | F3 | Option+G |
| Previous match | Shift+F3 | Option+Shift+G |

### Navigate

| Action | Linux | Mac |
| --- | --- | --- |
| File | Ctrl+Shift+N | Option+Shift+O |
| Class or symbol | Ctrl+N | Option+O |
| Symbol in this file | Ctrl+F12 | Ctrl+F12 |
| Recent files | Ctrl+E | Option+E |
| Recent locations | Ctrl+Shift+E | Option+Shift+E |
| Declaration | Ctrl+B | Option+B |
| Implementation | Ctrl+Alt+B | Ctrl+Option+B |
| Type declaration | Ctrl+Shift+B | Option+Shift+B |
| Find usages | Alt+F7 | Option+F7 |
| Callers | Ctrl+Alt+H | Ctrl+Option+H |
| Line | Ctrl+G | Option+L |
| Back | Ctrl+Alt+Left | Ctrl+Option+Left |
| Forward | Ctrl+Alt+Right | Ctrl+Option+Right |
| Next function | Alt+Down | Ctrl+Down |
| Previous function | Alt+Up | Ctrl+Up |
| Next problem | F2 | F2 |
| Previous problem | Shift+F2 | Shift+F2 |
| Navigation bar | Alt+Home | Option+Home |

### Files and tabs

| Action | Linux | Mac |
| --- | --- | --- |
| New file | Alt+Insert | — |
| Save | Ctrl+S | Option+S |
| Close tab | Ctrl+F4 | Option+W |
| Next tab | Alt+Right | Option+} |
| Previous tab | Alt+Left | Option+{ |
| Settings (this config) | Ctrl+Alt+S | Option+, |

### Edit

| Action | Linux | Mac |
| --- | --- | --- |
| Undo | Ctrl+Z | Option+Z |
| Redo | Ctrl+Shift+Z | Option+Shift+Z |
| Copy | Ctrl+C | Option+C |
| Cut | Ctrl+X | Option+X |
| Paste | Ctrl+V | Option+V |
| Clipboard history | Ctrl+Shift+V | Option+Shift+V |
| Select all | Ctrl+A | Option+A |
| Duplicate line or selection | Ctrl+D | Option+D |
| Delete line | Ctrl+Y | — |
| Join lines | Ctrl+Shift+J | Ctrl+Shift+J |
| Start new line | Shift+Enter | Shift+Enter |
| Move line down | Alt+Shift+Down | Option+Shift+Down |
| Move line up | Alt+Shift+Up | Option+Shift+Up |
| Comment line | Ctrl+/ | Option+/ |
| Extend selection | Ctrl+W | Option+Up |
| Shrink selection | Ctrl+Shift+W | Option+Down |
| Surround | Ctrl+Alt+T | Ctrl+Option+T |
| Add next occurrence | Alt+J | Ctrl+G |
| Skip next occurrence | Alt+Shift+J | — |
| Select all occurrences | Ctrl+Alt+Shift+J | Ctrl+Option+G |
| Add cursor below | Ctrl+Down | — |
| Add cursor above | Ctrl+Up | — |
| Toggle fold | Ctrl+. | Option+. |

### Code

| Action | Linux | Mac |
| --- | --- | --- |
| Show actions | Alt+Enter | Option+Enter |
| Quick documentation | Ctrl+Q | F1 |
| Parameter info | Ctrl+P | Option+P |
| Reformat | Ctrl+Alt+L | Ctrl+Option+L |
| Optimize imports | Ctrl+Alt+O | Ctrl+Option+O |

### Refactor

| Action | Linux | Mac |
| --- | --- | --- |
| Refactor this | Ctrl+Alt+Shift+T | Ctrl+T |
| Rename | Shift+F6 | Shift+F6 |
| Extract variable | Ctrl+Alt+V | Ctrl+Option+V |
| Extract function | Ctrl+Alt+F | Ctrl+Option+F |
| Inline variable | Ctrl+Alt+N | Ctrl+Option+N |

### Run, debug, test

| Action | Linux | Mac |
| --- | --- | --- |
| Run | Shift+F10 | Ctrl+R |
| Choose configuration | Alt+Shift+F10 | Ctrl+Option+R |
| Debug | Shift+F9 | Ctrl+D |
| Stop | Ctrl+F2 | Ctrl+F2 |
| Toggle breakpoint | Ctrl+F8 | Ctrl+F8 |
| Conditional breakpoint | Ctrl+Shift+F8 | Ctrl+Shift+F8 |
| Resume | F9 | F9 |
| Step over | F8 | F8 |
| Step into | F7 | F7 |
| Step out | Shift+F8 | Shift+F8 |
| Run to cursor | Alt+F9 | Option+F9 |
| Evaluate expression | Alt+F8 | Option+F8 |
| Test: Run nearest | Ctrl+Shift+F10 | Ctrl+Shift+R |
| Test: Debug nearest | Ctrl+Shift+F9 | Ctrl+Shift+D |

### Git

| Action | Linux | Mac |
| --- | --- | --- |
| Commit | Ctrl+K | Option+K |
| Push | Ctrl+Shift+K | Option+Shift+K |
| Pull | Ctrl+T | Option+T |
| Branches, pull, push | `` Alt+` `` | `` Option+` `` |
| Next change | Ctrl+Alt+Shift+Down | Ctrl+Option+Shift+Down |
| Previous change | Ctrl+Alt+Shift+Up | Ctrl+Option+Shift+Up |
| Discard this change | Ctrl+Alt+Z | Ctrl+Option+Z |

### Tool windows

| Action | Linux | Mac |
| --- | --- | --- |
| Project | Alt+1 | Option+1 |
| Run | Alt+4 | Option+4 |
| Debug | Alt+5 | Option+5 |
| Problems | Alt+6 | Option+6 |
| Structure | Alt+7 | Option+7 |
| Tests | Alt+8 | Option+8 |
| Git | Alt+9 | Option+9 |
| Terminal | `` Ctrl+` `` or Alt+F12 | `` Ctrl+` `` or Option+F12 |
| Hide tool windows | Ctrl+Shift+F12 | Option+Shift+F12 |

### Where it differs from JetBrains

- **Ctrl+W** extends the selection only once something is selected. Otherwise it keeps its Vim
  meaning, the prefix for moving between splits.
- **Ctrl+V** pastes while typing. In normal mode it is still Vim's block selection.
- **Extract function** is Ctrl+Alt+F. A terminal cannot tell Ctrl+Alt+M from Alt+Enter.
- **Alt+8** is the Tests window.
- **`U`** also redoes, since many terminals send Ctrl+Shift+Z as plain Ctrl+Z.

### What your terminal can send

- **Ctrl+`** arrives as Ctrl+Space in terminals without the keyboard protocol below, so Ctrl+Space
  opens the terminal too, except while typing, where it is completion. Use Alt+F12 there.

- **Ctrl+Shift+letter** and **Ctrl+/**-style chords need a terminal with the kitty keyboard
  protocol or an equivalent, such as kitty, Ghostty, WezTerm or foot. In iTerm2 and other
  terminals look for a setting that reports modifiers (CSI u). Without it, Ctrl+Shift+F arrives
  as Ctrl+F.
- **On a Mac, Option must act as Alt** (iTerm2: Profiles, Keys, Left Option key, `Esc+`).
  Otherwise it types accented characters.
- **Some terminals and desktops take shortcuts for themselves**: tab switching, Shift+F10,
  Alt+F-keys, Ctrl+Alt+arrows. Unbind them there, or use Search Everywhere.

Which of these a given terminal delivers was checked against emulated `xterm` key codes, not on
each terminal listed.

### Vim motions that remain

| Key | Action |
| --- | --- |
| `s` / `S` | Flash jump / treesitter jump |
| `gd` `gD` `gr` `gI` `gy` | Definition / declaration / references / implementation / type |
| `K` / `gK` | Hover / signature help |
| `]d` `[d` / `]e` `[e` | Next/prev diagnostic / error |
| `]h` `[h` | Next/prev git change |
| `]f` `[f` / `]c` `[c` / `]a` `[a` | Next/prev function / class / parameter |
| `]t` `[t` / `]]` `[[` | Next/prev TODO / reference to the symbol under the cursor |

Text objects: `af`/`if` function · `ac`/`ic` class · `aa`/`ia` parameter · `ai`/`ii` conditional ·
`al`/`il` loop · `ih` git change

With several cursors active, Left and Right cycle between them and Escape clears them.

### Mouse

The pointer becomes a hand over buttons and lists, a text beam over text and an arrow pair on the
lines that resize. That needs a terminal that lets programs set it (OSC 22): Ghostty, kitty, foot
and iTerm2 3.5 do. Alacritty does not, WezTerm has it only as an open proposal, and Apple's
Terminal and tmux are untested.

| Target | Click |
| --- | --- |
| Project name (tab bar, left) | Toggles the Project window |
| A file (tab bar) | Goes to it. `×` or a middle click closes it. `‹3` and `3›` count the files that do not fit |
| `Current file ▾` (tab bar, right) | Chooses a run configuration |
| `▶` `Debug` `■` (tab bar, right) | Run, debug, stop |
| Line gutter | Toggles a breakpoint, or a fold on the fold marker |
| Breadcrumbs | The symbol menu at that level |
| `Commit`, branch name (status bar) | The Commit window, the Git menu. Hidden outside a git repo |
| `↑`/`↓` (status bar) | `↑` pushes, `↓` pulls; with both, it pulls first |
| `☑` beside a file (Commit window) | Puts the file in the next commit, or leaves it out |
| A file name (Commit window) | Shows it side by side with its last commit |
| `All` `Discard` `Close` (Commit window, top) | Tick all or none, throw away the selected file's changes, close |
| `Commit` `and push` `Amend` (Commit window, above the message) | Commit; with Amend ticked, change the last commit |
| `New` `Rename` `Delete` `More` (above the files) | Do that to the selected file. Right-click a file for the same |
| `Keep upper` `Keep lower` `Keep both` (top of a conflicted file) | Settle the conflict at the cursor |
| `Live` (status bar) | Opens a web page, Markdown or SVG in the browser and reloads it as you save; click again to stop |
| `Terminal` `? Help` (status bar) | Opens or hides the terminal; shows the shortcuts |

### Web pages

In iTerm2 on a Mac, opening a page (the live preview, a link with `gx`, a GitHub page) asks whether
to use iTerm2's built-in browser or your default one; Enter repeats the last choice. The built-in one
needs iTerm2 3.7 and its browser plugin, which iTerm2 offers to install. In Ghostty and every other
terminal, pages open in the default browser.

### Completion

Tab accepts and then jumps between snippet placeholders · Ctrl+Space opens the menu or docs ·
Ctrl+E hides it · Ctrl+K shows the signature.

## Run, debug, test

**Run.** The widget at the top right names the selected configuration, "Current file" to begin
with. Choosing another offers whatever the project defines: npm scripts, `make` and `just`
targets, `.vscode/tasks.json`, and `[project.scripts]` from `pyproject.toml`. The choice lasts
until you quit. Python files run with the project's virtual environment. For HTML, Markdown and SVG,
"Current file" opens the live preview in the browser.

**Debug.** Click the gutter for a breakpoint, then Debug. Python and Node work with no setup, and
values appear beside the code as you step. Anything else (arguments, Chrome, attaching to a
server) goes in `.vscode/launch.json`, in VS Code's format. Debugging an npm script needs an
entry there too.

**Test.** pytest, unittest, Jest and Vitest. Run nearest runs the test under the cursor; the Tests
window shows the tree.

## Other languages

Open a Go, Rust, C++ or Kotlin file and a message says that support is available. Press Space twice
and run **Code: Install language support**. It installs what is missing for that language: the
language server, the syntax parser and the debugger. From then on it starts by itself. Where there
is no obvious choice of language server, it asks.

- Anything [Mason](https://github.com/mason-org/mason.nvim) has a server for works, which is most
  languages. Uninstall one from `:Mason`.
- You still need the language's own toolchain. Installing Go support, for one, runs `go`.
- "Current file" can run C, C++, Dart, Elixir, Go, Java, Julia, Perl, PHP, R, Ruby, Swift and Zig.
  Rust runs through the cargo entries in the configuration list.
- Debuggers exist for C, C++, Rust, Swift, Zig, Go, C#, F#, PHP, Kotlin, Dart, Haskell and Bash.
- The Tests window stays Python, Jest and Vitest only.

## Git, by task

It works like the JetBrains **Commit window**, which takes the place of the files on the left: tick
the files, type a message under them, click `Commit`. There is no staging. Changed files start
ticked and new files do not. Open it with Ctrl+K or by clicking `Commit` in the status bar; the same
again closes it. For everything else, click the branch name.

Names in bold are actions: press Space twice and type them. Shortcuts here are the Linux ones; the
Mac ones are in the tables above. There are no letters to memorize: every step is a button, a
shortcut or a named action.

| I want to… | Do this |
| --- | --- |
| See what I have changed | Ctrl+K, then click a file or press Enter on it |
| Commit everything | Ctrl+K, type a message, click `Commit` or press Ctrl+S. Tick any new files first |
| Commit only some files | Click the box beside each, or press Space on it, then commit |
| Commit only part of a file | In the terminal: `git add -p`, then `git commit` |
| Fix the last commit | Click `☐ Amend`, change the message or tick files, then click `Amend`. **Git: Undo last commit** takes it apart instead |
| Undo a change I have not committed | Ctrl+Alt+Z on it, or `Discard` for the whole file, which asks first |
| Send my commits | Ctrl+Shift+K, which lists them and asks. If the remote is ahead, it offers to pull first |
| Get everyone else's commits | Ctrl+T. If both sides have new commits, it asks whether to merge or rebase |
| Switch, create, merge, rename or delete a branch | Click the branch name, or **Git: Branches** |
| Look at the history | Alt+9, or **Git: History of this file**. Pick a commit to view, revert or copy it |
| See who wrote a line | **Git: Who changed this line** |
| Put changes aside for later | **Git: Put changes aside**, then **Git: Bring changes back** |
| Review a pull request | **GitHub: Pull requests** |

**Conflicts.** When a merge, rebase or pull stops, the conflicted files are listed. Open one, click
`Keep upper`, `Keep lower` or `Keep both` for each conflict (the buttons name the branch each side
came from) or edit the text yourself, and save. The next file follows, and after the last one the
merge or rebase carries on. **Git: Give up on merge or rebase** puts everything back.

Opening the Commit window, committing, pulling and switching branches save your open files first.

## Commands

| Command | Does |
| --- | --- |
| `:Action <name>` | Run any IDE command by name |
| `:UvSync` | `uv sync` in the project root |
| `:UvAdd <pkg>...` | `uv add` |
| `:UvRun <cmd>...` | `uv run` |
| `:RuffCheck` | `ruff check .` (falls back to `uvx ruff`) |
| `:PythonVenv` | Show and re-apply the detected interpreter |
| `:FormatDisable[!]` | Disable format on save (`!` = current buffer) |
| `:FormatEnable` | Re-enable format on save |
| `:ConformInfo` | Formatter status for the buffer |
| `:WakaTimeToday` | Today's total as a notification |
| `:WakaTimeApiKey` | Set the API key (**rewrites `~/.wakatime.cfg`**) |
| `:WakaTimeCliLocation` | Which `wakatime-cli` binary is in use |

## Time tracking

Heartbeats go to a self-hosted [Hackatime](https://hackatime.hackclub.com) instance via
`vim-wakatime`. `:WakaTimeToday` shows today's total.

Configuration lives in `~/.wakatime.cfg`, which is **hand-maintained — the installer never
reads, merges or overwrites an existing one.** On a machine that has no such file yet:

| Variable | Effect |
| --- | --- |
| `HACKATIME_API_KEY` | Key to write. `WAKATIME_API_KEY` is accepted as a fallback. |
| `HACKATIME_API_URL` | Server, defaulting to `https://hackatime.hackclub.com/api/hackatime/v1` |

```sh
HACKATIME_API_KEY=... ./install.sh
```

With neither set the installer writes nothing and tells you to run `:WakaTimeApiKey` instead.
Note that `:WakaTimeApiKey`, `:WakaTimeStatusBar*` and `:WakaTimeDebug*` all rewrite the cfg;
the settings this config cares about are passed in Lua instead, from
`lua/plugins/hackatime.lua`.

`:WakaTimeFileExpert` and today-goal reporting are wakatime.com features and return nothing
against a Hackatime backend.

## Notes

- **Python interpreter** is detected automatically from `$VIRTUAL_ENV`, `.venv`, `venv` or
  `.env` under the project root and pushed into basedpyright. Without this, third-party imports
  resolve against the system interpreter and show as unresolved. `:PythonVenv` reports what
  was picked.
- **Inlay hints** are on by default where the server supports it. Python uses
  **basedpyright** rather than pyright precisely because pyright does not implement
  `textDocument/inlayHint`. Toggle them with **View: Toggle inlay hints**.
- **For the primary languages, only the servers listed in `lua/config/servers.lua` run.** For any
  other language, whatever Mason has installed runs.
- **Remote provider hosts are disabled** (`python3`, `perl`, `ruby`, `node`). Nothing here uses
  them, and probing the python3 provider cost ~160 ms on the first Python buffer. Re-enable by
  deleting the `loaded_*_provider` lines in `lua/config/options.lua` if you add a plugin that
  needs `:python3`.
- **Folding** uses the built-in `vim.lsp.foldexpr()`, so no nvim-ufo. Folds start open
  (`foldlevel = 99`).
- **Format on save** is on for all configured filetypes, with LSP formatting as fallback.
- `lazy-lock.json` is committed; run `:Lazy restore` to pin the exact plugin set.

## Startup

Headless medians of 8 or 9 runs on one Linux container, before and after the IDE rewrite. Compare the
columns, not the absolute numbers: a real terminal is slower.

| | Before | After |
| --- | --- | --- |
| `nvim` | 24.9 ms | 31.0 ms |
| `nvim file.py` | 111 ms | 111 ms |

The LSP chain — mason-lspconfig, blink.cmp — is deferred to `BufReadPre`, so
opening a folder never pays for it. The debugger, test runner and task runner load on first use. Profile with `:Lazy profile` or
`nvim --startuptime /tmp/st.log`.

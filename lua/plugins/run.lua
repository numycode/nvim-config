-- Running, debugging and testing. The shortcuts are in lua/config/actions.lua
-- and the run-configuration logic in lua/config/run.lua.
return {
  {
    "stevearc/overseer.nvim",
    cmd = { "OverseerRun", "OverseerToggle", "OverseerOpen" },
    lazy = true,
    config = function()
      require("overseer").setup({
        -- Otherwise running any task loads the debugger. nvim-dap turns it on below.
        dap = false,
        component_aliases = {
          default = {
            "on_exit_set_status",
            "on_complete_notify",
            { "on_complete_dispose", require_view = { "SUCCESS", "FAILURE" } },
            -- Running a configuration again replaces the previous run.
            { "unique", compare = function(a, b) return a.name == b.name and a.cwd == b.cwd end },
          },
        },
      })
      require("config.run").register()
    end,
  },

  {
    "mfussenegger/nvim-dap",
    lazy = true,
    dependencies = {
      -- Puts the Mason-installed debug adapters on PATH.
      "mason-org/mason.nvim",
      "igorlfs/nvim-dap-view",
      "stevearc/overseer.nvim",
      "jay-babu/mason-nvim-dap.nvim",
    },
    config = function()
      local dap = require("dap")

      require("overseer").enable_dap()

      local function python(callback, config)
        if config.request == "attach" and config.connect then
          callback({ type = "server", host = config.connect.host or "127.0.0.1", port = config.connect.port })
          return
        end
        callback({
          type = "executable",
          command = "debugpy-adapter",
          options = { source_filetype = "python" },
          -- Also covers a launch.json that names no interpreter; debugpy would
          -- otherwise run the program with its own.
          enrich_config = function(launch, on_config)
            if not launch.python and not launch.pythonPath then
              launch = vim.tbl_extend("force", launch, {
                python = require("config.python").detect_venv() or vim.fn.exepath("python3"),
              })
            end
            on_config(launch)
          end,
        })
      end

      -- VS Code's launch.json calls the same adapter "debugpy".
      dap.adapters.python = python
      dap.adapters.debugpy = python

      for _, name in ipairs({ "node", "chrome" }) do
        local adapter = {
          type = "server",
          host = "127.0.0.1",
          port = "${port}",
          executable = { command = "js-debug-adapter", args = { "${port}", "127.0.0.1" } },
        }
        dap.adapters["pwa-" .. name] = adapter
        -- js-debug only answers to the pwa- names; launch.json files often omit it.
        dap.adapters[name] = function(callback, config)
          config.type = "pwa-" .. name
          callback(adapter)
        end
      end

      dap.configurations.python = {
        {
          type = "python",
          request = "launch",
          name = "Current file",
          program = "${file}",
          cwd = "${workspaceFolder}",
          console = "integratedTerminal",
        },
      }
      for _, filetype in ipairs({ "javascript", "typescript" }) do
        dap.configurations[filetype] = {
          {
            type = "pwa-node",
            request = "launch",
            name = "Current file",
            program = "${file}",
            cwd = "${workspaceFolder}",
            console = "integratedTerminal",
            skipFiles = { "<node_internals>/**" },
          },
        }
      end

      -- Every other debugger Mason has installed, see config/languages.lua.
      require("mason-nvim-dap").setup({
        handlers = {
          function(config) require("mason-nvim-dap").default_setup(config) end,
          python = function() end, -- set up above
        },
      })

      for name, sign in pairs({
        DapBreakpoint = { text = "●", texthl = "DiagnosticError" },
        DapBreakpointCondition = { text = "◆", texthl = "DiagnosticError" },
        DapLogPoint = { text = "◆", texthl = "DiagnosticWarn" },
        DapBreakpointRejected = { text = "○", texthl = "DiagnosticError" },
        DapStopped = { text = "▶", texthl = "DiagnosticOk", linehl = "Visual" },
      }) do
        vim.fn.sign_define(name, sign)
      end
    end,
  },

  -- The Debug tool window, and variable values shown inline in the editor.
  {
    "igorlfs/nvim-dap-view",
    lazy = true,
    opts = {
      auto_toggle = true,
      winbar = {
        sections = { "scopes", "watches", "breakpoints", "threads", "exceptions", "repl" },
        default_section = "scopes",
        -- The tabs are clickable, and the key hints push them out of a half-width window.
        show_keymap_hints = false,
        controls = {
          enabled = true,
          buttons = { "play", "step_over", "step_into", "step_out", "run_last", "terminate" },
        },
      },
      virtual_text = { enabled = true, position = "eol" },
      -- Ordinary Unicode, so the buttons survive a terminal with no Nerd Font.
      icons = {
        collapsed = "▸ ",
        expanded = "▾ ",
        disabled = "○",
        enabled = "●",
        filter = "Filter",
        negate = "!",
        disconnect = "⏏",
        pause = "‖",
        play = "▶",
        run_last = "↻",
        step_back = "↶",
        step_into = "↓",
        step_out = "↑",
        step_over = "↷",
        terminate = "■",
      },
    },
  },

  {
    "nvim-neotest/neotest",
    lazy = true,
    dependencies = {
      "nvim-neotest/nvim-nio",
      "nvim-lua/plenary.nvim",
      "nvim-treesitter/nvim-treesitter",
      "nvim-neotest/neotest-python",
      "nvim-neotest/neotest-jest",
      "marilari88/neotest-vitest",
    },
    config = function()
      require("neotest").setup({
        adapters = {
          require("neotest-python")({
            python = function(root)
              local command = require("neotest-python.base").get_python_command(root)
              -- With uv.lock and no .venv yet, upstream returns uv's whole result, not the path in it.
              if type(command[1]) == "table" then
                command[1] = vim.trim(command[1].stdout)
              end
              return command
            end,
          }),
          require("neotest-jest")({}),
          require("neotest-vitest"),
        },
        icons = {
          passed = "✓",
          failed = "✗",
          running = "…",
          skipped = "○",
          unknown = "·",
          watching = "◉",
        },
      })
    end,
  },
}

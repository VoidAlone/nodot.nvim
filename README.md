# nodot.nvim

A vibe coded neovim plugin because I hate guis and don't have time.

--- Okay, here's the AI stuff ---

Manage a headless editor and connect Neovim to its GDScript language server.

First pass: one active project per Neovim instance, explicit commands, no
DAP integration or game launching yet. Requires Neovim 0.11+ and a Godot 4
editor supporting `--lsp-port`, `--dap-port`, and `--debug-server`.

## Installation with lazy.nvim

```lua
{
  "VoidAlone/nodot.nvim",
  lazy = false,
  opts = {},
}
```

For local development, replace `"VoidAlone/nodot.nvim"` with
`dir = "/path/to/nodot.nvim"` in the spec above.

Alternatively, add the repository to your runtime path and call
`require("nodot").setup({})`.
Disable your existing automatic Godot LSP configuration before using nodot's
connection commands to avoid duplicate clients. Setup does not launch Godot.

## Commands

Open a file inside a Godot project and run `:Nodot up` to start the managed
editor and enable its LSP once the editor is ready. To do those steps
separately, run `:Nodot start`, wait for the ready notification, then run
`:Nodot connect`.

| Command | Behavior |
| --- | --- |
| `:Nodot up` | Start or reuse managed Godot, then connect its LSP for the selected project. |
| `:Nodot start` | Start headless Godot; reuse the plugin's running process. |
| `:Nodot stop` | Disconnect nodot's LSP and stop only its own Godot process. |
| `:Nodot restart` | Stop/start the managed process; preserve LSP enablement. |
| `:Nodot connect` | Connect/reconnect to the configured localhost LSP port. |
| `:Nodot disconnect` | Disconnect nodot's LSP, leaving Godot running. |
| `:Nodot status` | Show process state, ownership, project, port, and LSP state. |
| `:Nodot logs` | Open a snapshot of recent Godot output (up to 1,000 chunks). |

Project discovery walks upward from the current file to `project.godot`.
An unnamed buffer uses the working directory. There is no `.git` fallback.
Stop the active project before switching projects. Godot stays alive until
stop or Neovim exit. Startup is asynchronous and can be cancelled by stop.
`up` captures the project when invoked, so changing buffers during startup
does not change the LSP target. If a startup is already in progress, `up`
asks you to wait and retry rather than queueing another request. Disconnecting
during `up` cancels the pending LSP enablement without stopping the editor.

`connect` can use an externally started Godot editor. Ensure that editor has
opened the same project and uses the configured port: TCP availability alone
cannot verify identity. External processes are never terminated by nodot.
`start` and `up` refuse occupied service ports rather than adopting an unknown process;
restart cannot restart external Godot instances.

Readiness means the LSP TCP port accepts connections. LSP status reports
`waiting` when enabled without a matching GDScript buffer, `connecting` while initialization is pending and `connected` only after
initialization. Repeating `up` leaves a same-project LSP alone while it is
waiting, connecting, or connected, but retries if it is disconnected or
disabled. A stalled LSP handshake is closed after `timeout_ms`; retry with
`:Nodot up` for a managed editor or `:Nodot connect` for any editor. Only
GDScript buffers in the selected project are attached. Godot may write its
normal `.godot` cache when started.

## Native LSP integration

Setup registers the native `nodot` configuration with `vim.lsp.config()`.
`connect` enables it with `vim.lsp.enable()`; `disconnect` disables it.
Neovim manages buffer attachment and client reuse. No nvim-lspconfig dependency
is required, and setup alone does not enable the connection.

On Neovim 0.12, `:lsp restart nodot` restarts the LSP connection while keeping
Godot running. `:Nodot restart` restarts the managed Godot process itself and
restores LSP enablement, including when waiting for a script to open. Native `:lsp enable nodot` and
`:lsp disable nodot` also work. On Neovim 0.11, use the Lua enable/disable API
or nodot commands; the native `:lsp` commands require 0.12.

Standard configuration overrides apply, including shared capabilities:

```lua
vim.lsp.config("*", {
  capabilities = require("cmp_nvim_lsp").default_capabilities(),
})
```

Use `vim.lsp.config("nodot", { ... })` after setup for per-server overrides.
Keep nodot's `cmd` and `root_dir` unless intentionally replacing its TCP
connection or single-project policy. Use `:Nodot disconnect` before switching
projects to clear that selection. Enabling the LSP does not start Godot; the
configured endpoint must already be available. Connecting without a matching
GDScript buffer enables attachment for future matching buffers.

## Configuration

```lua
require("nodot").setup({
  godot = "godot", -- executable name or absolute path
  lsp_port = 6005,
  dap_port = 6006,
  debug_port = 6007,
  timeout_ms = 15000, -- process readiness and LSP initialization timeout
  -- capabilities = require("cmp_nvim_lsp").default_capabilities(),
  -- on_attach = function(client, bufnr) end,
})
```

All ports must be distinct. DAP and runtime-debugger ports are reserved for
the headless editor; this version does not configure nvim-dap. Use different
ports when another editor or Neovim instance occupies them.

Lua API: `up(path?)`, `start(path?)`, `stop()`, `restart(path?)`, `connect(path?)`,
`disconnect()`, `status()`, and `logs()`. Optional paths select the project;
`status()` returns a table without a notification, including `lsp`,
`lsp_enabled`, and `lsp_root`. LSP states are `waiting`, `connecting`,
`connected`, and `disconnected`; `lsp_enabled` distinguishes a disabled
configuration from an enabled connection that has stopped. Call setup first.

## Integration test

From the repository root:

```sh
nvim --headless -u NONE -l tests/integration.lua
```

Requires Neovim 0.12+, Godot, and free localhost ports 16005–16007. Creates
and removes a temporary project, checks lifecycle operations and real LSP initialization,
and verifies native LSP restart/enable/disable, configuration merging, buffer
attachment, waiting-state restart, stalled-handshake recovery, cancellation,
and occupied-port refusal.

# Possible next moves

Nodot currently owns one thing: the lifecycle of a headless Godot editor and
its GDScript LSP connection. It intentionally does not own debugging, game
launching, or a particular Neovim UI. This document records useful directions
without turning each into a promise.

## 1. Optional nvim-dap bridge

This is the highest-value next feature. Nodot already starts Godot with a DAP
port, but it does not configure or start `nvim-dap` sessions.

The preferred shape is an **optional integration module**, not an `nvim-dap`
dependency in Nodot's core:

- expose a helper that returns a Godot DAP adapter/configuration using Nodot's
  configured host and DAP port;
- provide an explicit command or Lua helper that ensures the managed editor is
  ready before beginning a DAP launch; and
- keep ownership clear: Nodot stops only the Godot process it started, while
  `nvim-dap` owns breakpoints, sessions, and debug UI.

The existing user-configured adapter (`127.0.0.1:6006`, `request = "launch"`)
is the starting point. Before adding glue, test the exact order needed for
Godot's DAP handshake: start editor, wait for the DAP port, launch the project,
then attach/continue.

## 2. Public readiness hook

Both DAP and task runners need a reliable "Godot is ready" boundary. A small
public helper or event is more generally useful than hard-coding integrations:

```lua
require("nodot").when_ready(function(root)
  -- start a dependent action
end)
```

It should handle an already-ready editor, an in-progress startup, startup
failure, and cancellation. This can later power DAP, Overseer tasks, or a
custom picker without coupling Nodot to any of them.

## 3. Explicit game actions

After debugging is understood, consider commands for intentional actions such
as running the project or the current scene. These should remain explicit—no
automatic game launch on opening a `.gd` file—and should state whether they
reuse the managed editor or spawn a separate game process.

## 4. Better status and logs UX

The current `:Nodot status` and `:Nodot logs` are enough for troubleshooting.
Possible incremental improvements:

- distinguish editor-ready, LSP-ready, and DAP-ready states;
- make the log buffer live/followable rather than a snapshot; and
- add a compact health check for the Godot executable, project discovery, and
  occupied ports.

## 5. Compatibility and test coverage

The integration test already exercises real Godot startup, TCP LSP connection,
native LSP enable/disable/restart, cancellation, and port conflicts. Useful
future coverage includes DAP lifecycle behavior and a small version matrix for
supported Godot and Neovim releases.

## Non-goals for now

- A mandatory `nvim-dap`, Overseer, Telescope, or Snacks dependency.
- Replacing Godot's project/build system.
- Multiple simultaneously managed Godot projects in one Neovim instance.

One active project plus explicit commands is a deliberate simplification. Add
complexity only when a concrete workflow proves it necessary.

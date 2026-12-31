-- Run: nvim --headless -u NONE -l tests/integration.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local base = vim.fn.tempname()
vim.fn.mkdir(base .. '/project', 'p')
vim.fn.writefile({ 'config_version=5', '[application]', 'config/name="nodot test"', '[rendering]', 'renderer/rendering_method="gl_compatibility"' }, base .. '/project/project.godot')
vim.fn.writefile({ 'extends Node', 'func hello() -> int:', '\treturn 42', 'func caller() -> int:', '\treturn hello()' }, base .. '/project/test.gd')
local nodot = require('nodot')
local handles = {}
local function wait_for(predicate, description)
  assert(vim.wait(20000, predicate, 50), 'Timed out: ' .. description .. ' ' .. vim.inspect(nodot.status()))
end
local ok, err = xpcall(function()
  vim.lsp.config('*', { capabilities = { experimental = { nodot_test = true } } })
  nodot.setup({ lsp_port = 16005, dap_port = 16006, debug_port = 16007 })
  vim.cmd.edit(base .. '/project/test.gd')
  vim.bo.filetype = 'gdscript'
  -- A server can accept TCP without completing the LSP handshake.
  local stalled = vim.uv.new_tcp()
  handles[#handles + 1] = stalled
  local peers = {}
  assert(stalled:bind('127.0.0.1', 16005))
  assert(stalled:listen(16, function()
    local peer = vim.uv.new_tcp()
    stalled:accept(peer)
    peers[#peers + 1] = peer
    handles[#handles + 1] = peer
    peer:read_start(function() end)
  end))
  nodot.setup({ lsp_port = 16005, dap_port = 16006, debug_port = 16007, timeout_ms = 1000 })
  nodot.connect()
  wait_for(function() return nodot.status().lsp == 'connecting' end, 'pending connection status')
  local pending_client = vim.lsp.get_clients({ name = 'nodot', _uninitialized = true })[1]
  assert(pending_client and not pending_client.initialized)
  nodot.connect()
  wait_for(function() return pending_client:is_stopped() end, 'reconnect closes pending client')
  wait_for(function() return nodot.status().lsp == 'connecting' end, 'replacement pending connection')
  wait_for(function() return nodot.status().lsp == 'disconnected' end, 'initialization timeout')
  wait_for(function() return #vim.lsp.get_clients({ name = 'nodot', _uninitialized = true }) == 0 end, 'timed-out client removal')
  assert(#vim.lsp.get_clients({ name = 'nodot', _uninitialized = true }) == 0, 'timeout must remove stale clients')
  nodot.disconnect()
  stalled:close()
  for _, peer in ipairs(peers) do peer:close() end
  nodot.setup({ lsp_port = 16005, dap_port = 16006, debug_port = 16007 })
  vim.cmd('enew')
  vim.api.nvim_buf_delete(vim.fn.bufnr(base .. '/project/test.gd'), { force = true })
  nodot.connect(base .. '/project')
  assert(nodot.status().lsp == 'waiting' and nodot.status().lsp_enabled, 'connect without a script must wait')
  local notifications, original_notify = {}, vim.notify
  vim.notify = function(message) notifications[#notifications + 1] = message end
  vim.cmd('Nodot status')
  vim.notify = original_notify
  assert(notifications[1]:find('waiting for a GDScript buffer', 1, true), 'status must explain waiting')
  nodot.start(base .. '/project')
  wait_for(function() return nodot.status().state == 'ready' end, 'startup')
  nodot.restart()
  wait_for(function() return nodot.status().state == 'ready' end, 'restart while waiting')
  assert(nodot.status().lsp == 'waiting' and nodot.status().lsp_enabled, 'restart must preserve enabled intent')
  vim.cmd.edit(base .. '/project/test.gd')
  vim.bo.filetype = 'gdscript'
  wait_for(function() return nodot.status().lsp == 'connected' end, 'attach after waiting')
  local first_job = nodot.status().job
  nodot.start()
  assert(nodot.status().job == first_job, 'start must be idempotent')
  nodot.connect()
  wait_for(function() return nodot.status().lsp == 'connected' end, 'LSP initialize')
  assert(#vim.lsp.get_clients({ bufnr = 0, name = 'nodot' }) == 1, 'buffer must attach')
  local script_buf = vim.api.nvim_get_current_buf()
  vim.fn.writefile({ 'extends Node' }, base .. '/project/second.gd')
  vim.cmd.edit(base .. '/project/second.gd')
  vim.bo.filetype = 'gdscript'
  wait_for(function() return #vim.lsp.get_clients({ bufnr = 0, name = 'nodot' }) == 1 end, 'new buffer attachment')
  vim.fn.mkdir(base .. '/other', 'p')
  vim.fn.writefile({ 'config_version=5' }, base .. '/other/project.godot')
  vim.cmd.edit(base .. '/other/unrelated.gd')
  vim.bo.filetype = 'gdscript'
  vim.wait(200, function() return false end)
  assert(#vim.lsp.get_clients({ bufnr = 0, name = 'nodot' }) == 0, 'other projects must not attach')
  vim.api.nvim_set_current_buf(script_buf)
  local original = vim.lsp.get_clients({ bufnr = 0, name = 'nodot' })[1]
  assert(original.config.capabilities.experimental.nodot_test, 'native wildcard settings must merge')
  vim.cmd('lsp restart nodot')
  wait_for(function()
    local current = vim.lsp.get_clients({ bufnr = 0, name = 'nodot' })[1]
    return current and current.id ~= original.id and current.initialized
  end, 'native LSP restart')
  assert(nodot.status().lsp == 'connected', 'nodot must discover the replacement client')
  assert(nodot.status().job == first_job, 'LSP restart must not restart Godot')
  nodot.disconnect()
  wait_for(function() return #vim.lsp.get_clients({ name = 'nodot' }) == 0 end, 'disconnect replacement client')
  assert(not vim.lsp.is_enabled('nodot'))
  vim.lsp.enable('nodot')
  wait_for(function() return nodot.status().lsp == 'connected' end, 'native enable')
  vim.lsp.enable('nodot', false)
  wait_for(function() return nodot.status().lsp == 'disconnected' end, 'native disable')
  nodot.connect()
  wait_for(function() return nodot.status().lsp == 'connected' end, 'reconnect')
  nodot.restart()
  wait_for(function() return nodot.status().state == 'ready' and nodot.status().lsp == 'connected' end, 'restart and reconnect')
  assert(nodot.status().job ~= first_job)
  nodot.stop()
  assert(nodot.status().state == 'stopped' and nodot.status().lsp == 'disconnected')
  nodot.start()
  nodot.stop()
  vim.wait(500, function() return false end)
  assert(nodot.status().state == 'stopped', 'stop must cancel queued startup')
  vim.cmd('Nodot up')
  wait_for(function() return nodot.status().lsp == 'connected' end, 'up from cold start')
  local up_job = assert(nodot.status().job)
  local up_client = assert(vim.lsp.get_clients({ bufnr = script_buf, name = 'nodot' })[1])
  local uri = vim.uri_from_bufnr(script_buf)
  local reply, request_err = up_client:request_sync('textDocument/definition', {
    textDocument = { uri = uri }, position = { line = 4, character = 10 },
  }, 3000, script_buf)
  assert(reply and not reply.err, 'up definition request failed: ' .. vim.inspect(request_err or (reply and reply.err)))
  local definition = reply.result and reply.result[1]
  assert(definition and definition.uri == uri and definition.range.start.line == 1, 'up must resolve hello()')
  vim.cmd('Nodot up')
  assert(nodot.status().job == up_job and not up_client:is_stopped(), 'repeating up must keep the process and client')
  assert(vim.lsp.get_clients({ bufnr = script_buf, name = 'nodot' })[1] == up_client, 'repeating up must keep attachment')
  nodot.disconnect()
  assert(nodot.status().job == up_job and nodot.status().lsp == 'disconnected')
  vim.cmd('Nodot up')
  wait_for(function() return nodot.status().lsp == 'connected' end, 'up reconnects to managed Godot')
  assert(nodot.status().job == up_job, 'up must reuse managed Godot when reconnecting')
  nodot.stop()
  -- An occupied port must never become an owned process.
  local listener = vim.uv.new_tcp()
  handles[#handles + 1] = listener
  assert(listener:bind('127.0.0.1', 16005))
  assert(listener:listen(16, function() end))
  nodot.start()
  wait_for(function() return nodot.status().state == 'stopped' end, 'occupied port refusal')
  assert(not nodot.status().owned)
  listener:close()
  print('PASS: lifecycle, up definition/idempotence/reconnect, native config merging, native restart/enable/disable, cancellation, occupied port')
end, debug.traceback)
if not ok then nodot.logs(); print(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\n')) end
pcall(nodot.stop)
for _, handle in ipairs(handles) do
  if not handle:is_closing() then handle:close() end
end
vim.fn.delete(base, 'rf')
if not ok then error(err) end

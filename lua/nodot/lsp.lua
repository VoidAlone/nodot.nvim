local M = {}
local active_root
local name = 'nodot'
local transports = {}

local function clients()
  return vim.tbl_filter(function(client) return not client:is_stopped() end,
    vim.lsp.get_clients({ name = name }))
end

function M.setup(opts)
  vim.lsp.config(name, {
    cmd = function(dispatchers)
      -- Native get_clients() omits clients that have not initialized on 0.12.
      -- Track the public RPC transports too, so failed connects can be closed.
      local rpc
      local callbacks = vim.tbl_extend('force', dispatchers, {
        on_exit = function(code, signal)
          if rpc then transports[rpc] = nil end
          if dispatchers.on_exit then dispatchers.on_exit(code, signal) end
        end,
      })
      rpc = vim.lsp.rpc.connect('127.0.0.1', opts.lsp_port)(callbacks)
      transports[rpc] = true
      vim.defer_fn(function()
        if not transports[rpc] or rpc.is_closing() then return end
        for _, client in ipairs(clients()) do
          if client.rpc == rpc and client.initialized then return end
        end
        rpc.terminate()
        vim.notify('Godot LSP initialization timed out at 127.0.0.1:' .. opts.lsp_port
          .. '. Check :Nodot logs, then retry :Nodot connect.', vim.log.levels.ERROR,
          { title = 'nodot.nvim' })
      end, opts.timeout_ms)
      return rpc
    end,
    filetypes = { 'gdscript' },
    root_dir = function(bufnr, on_dir)
      local ok, root = pcall(require('nodot.runtime').project, vim.api.nvim_buf_get_name(bufnr))
      if not ok then return end
      local state = require('nodot.runtime').status()
      if state.root and state.root ~= root then return end
      if state.state ~= 'stopped' and state.state ~= 'ready' then return end
      -- One TCP endpoint serves one project. Pin it until explicit disconnect.
      if active_root and active_root ~= root then return end
      active_root = root
      on_dir(root)
    end,
    capabilities = opts.capabilities,
    on_attach = opts.on_attach,
  })
end

function M.disconnect()
  vim.lsp.enable(name, false)
  -- Close our TCP clients immediately, without touching the Godot process.
  for _, client in ipairs(clients()) do client:stop(true) end
  local pending = vim.tbl_keys(transports)
  for _, rpc in ipairs(pending) do
    if not rpc.is_closing() then rpc.terminate() end
    transports[rpc] = nil
  end
  active_root = nil
end

function M.enabled() return vim.lsp.is_enabled(name) end
function M.root() return active_root end

function M.status()
  local pending = false
  for _, client in ipairs(clients()) do
    if client.initialized then return 'connected' end
    pending = true
  end
  for rpc in pairs(transports) do
    if not rpc.is_closing() then pending = true end
  end
  if pending then return 'connecting' end
  if M.enabled() then
    local config = vim.lsp.config[name]
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == ''
        and vim.tbl_contains(config.filetypes or { 'gdscript' }, vim.bo[buf].filetype) then
        local ok, root = pcall(require('nodot.runtime').project, vim.api.nvim_buf_get_name(buf))
        if ok and (not active_root or root == active_root) then return 'disconnected' end
      end
    end
    return 'waiting'
  end
  return 'disconnected'
end

function M.connect(root)
  if active_root and active_root ~= root then error('Disconnect the current LSP before switching projects') end
  M.disconnect()
  active_root = root
  vim.lsp.enable(name)
end

return M

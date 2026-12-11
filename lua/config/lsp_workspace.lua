-- stops dead workspace servers
local M = {}

local fatal = "^Error loading workspace folders %(expected (%d+), got (%d+)%)"
local show_method = "window/showMessage"
local diagnostics_method = "textDocument/publishDiagnostics"
local dead = {}
local dead_ids = {}
local installed = false

local function key(config)
  return tostring(config.name) .. "\0" .. tostring(config.root_dir)
end

local function client_of(client_id)
  if type(client_id) ~= "number" then
    return nil
  end
  return vim.lsp.get_client_by_id(client_id)
end

---@return boolean
--- server must not start
function M.blocks(config)
  return dead[key(config)] == true
end

---@return boolean
--- reports a dead client
function M.is_dead(client_id)
  if dead_ids[client_id] then
    return true
  end
  local client = client_of(client_id)
  return client ~= nil and M.blocks(client.config)
end

---@return integer
--- unblocked roots count
function M.retry()
  local count = 0
  for root in pairs(dead) do
    dead[root] = nil
    count = count + 1
  end
  return count
end

---@return boolean
function M.armed()
  local handlers = vim.lsp.config["*"].handlers or {}
  return installed and handlers[show_method] == M.on_show and vim.lsp.start == M.on_start
end

---@return boolean
function M.signature_armed()
  local config = _G._LSP_SIG_CFG
  return config ~= nil and M.signature_filter ~= nil and config.ignore_error == M.signature_filter
end

--- hooks lsp_signature ignore_error
function M.hook_signature()
  local config = _G._LSP_SIG_CFG
  if config == nil or type(config.ignore_error) ~= "function" or config.ignore_error == M.signature_filter then
    return
  end
  local ignore = config.ignore_error
  M.signature_filter = function(err, ctx, config_)
    return M.is_dead(ctx and ctx.client_id) or ignore(err, ctx, config_)
  end
  config.ignore_error = M.signature_filter
end

local function kill(client, message)
  dead[key(client.config)] = true
  dead_ids[client.id] = true
  client:stop()
  for bufnr in pairs(client.attached_buffers) do
    vim.lsp.buf_detach_client(bufnr, client.id)
  end
  local text = ("LSP[%s] %s"):format(client.name, message)
  vim.notify(text .. "\n" .. client.name .. " is off for this root until :LspRetry or restart", vim.log.levels.ERROR)
end

---@param result lsp.ShowMessageParams
function M.on_show(err, result, ctx, config)
  local client = client_of(ctx.client_id)
  local expected, loaded
  if client and result then
    expected, loaded = tostring(result.message):match(fatal)
  end
  if expected and tonumber(loaded) == 0 then
    if not dead_ids[client.id] then
      kill(client, result.message)
    end
    return
  end
  return M.base_show(err, result, ctx, config)
end

function M.on_start(config, opts)
  if config and M.blocks(config) then
    return
  end
  return M.base_start(config, opts)
end

function M.setup()
  if installed then
    return
  end
  installed = true
  require("vim.lsp")

  local handlers = {}
  for method in pairs(vim.lsp.handlers) do
    handlers[method] = function(err, result, ctx, config)
      if M.is_dead(ctx.client_id) and (err or method == diagnostics_method) then
        return
      end
      local handler = vim.lsp.handlers[method]
      if handler then
        return handler(err, result, ctx, config)
      end
    end
  end
  M.base_show = vim.lsp.handlers[show_method]
  handlers[show_method] = M.on_show
  vim.lsp.config("*", { handlers = handlers })

  M.base_start = vim.lsp.start
  vim.lsp.start = M.on_start

  vim.api.nvim_create_user_command("LspRetry", function()
    local count = M.retry()
    if count == 0 then
      vim.notify("no server is blocked", vim.log.levels.INFO)
      return
    end
    vim.api.nvim_exec_autocmds("FileType", { buffer = 0 })
    vim.notify(count .. " root(s) unblocked, starting LSP", vim.log.levels.INFO)
  end, {})
end

return M

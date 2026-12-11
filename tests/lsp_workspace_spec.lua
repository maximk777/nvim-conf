local workspace = require("config.lsp_workspace")

local fatal_message =
  "Error loading workspace folders (expected 1, got 0)\nfailed to load view for file:///repo/src: toolchain not available"
local root = { name = "gopls", root_dir = "/repo" }
local other_root = { name = "gopls", root_dir = "/other" }
local no_views = { code = 0, message = "no views" }

local clients, notifications, detached
local base_get, base_detach, base_notify
local dead_id = 100

local function fake_client(id, root_dir)
  local client = {
    id = id,
    name = "gopls",
    config = { name = "gopls", root_dir = root_dir },
    offset_encoding = "utf-16",
    attached_buffers = { [3] = true, [4] = true },
    stops = 0,
  }
  function client.stop(self)
    self.stops = self.stops + 1
  end
  return client
end

local function ctx(id, method)
  return { client_id = id, method = method, bufnr = 3 }
end

local function show(id, message)
  vim.lsp.config["*"].handlers["window/showMessage"](nil, { type = 1, message = message }, ctx(id))
end

local function server_handler(method)
  return vim.lsp.config["*"].handlers[method]
end

local function detached_buffers()
  local buffers = vim.tbl_map(function(pair)
    return pair[1]
  end, detached)
  table.sort(buffers)
  return buffers
end

local function count_starts()
  local base = workspace.base_start
  local calls = {}
  workspace.base_start = function(config)
    calls[#calls + 1] = config.root_dir
    return "started"
  end
  return calls, function()
    workspace.base_start = base
  end
end

describe("lsp workspace", function()
  before_each(function()
    clients, notifications, detached = {}, {}, {}
    base_get, base_detach, base_notify = vim.lsp.get_client_by_id, vim.lsp.buf_detach_client, vim.notify
    vim.lsp.get_client_by_id = function(id)
      return clients[id]
    end
    vim.lsp.buf_detach_client = function(bufnr, id)
      detached[#detached + 1] = { bufnr, id }
    end
    vim.notify = function(msg, level)
      notifications[#notifications + 1] = { msg = msg, level = level }
    end
    dead_id = dead_id + 1
    clients[dead_id] = fake_client(dead_id, "/repo")
    clients[9] = fake_client(9, "/other")
    workspace.setup()
  end)

  after_each(function()
    vim.lsp.get_client_by_id, vim.lsp.buf_detach_client, vim.notify = base_get, base_detach, base_notify
    workspace.retry()
  end)

  it("stops a server that loaded no view", function()
    show(dead_id, fatal_message)

    assert.equals(1, clients[dead_id].stops)
    assert.same({ 3, 4 }, detached_buffers())
    assert.same(
      { dead_id, dead_id },
      vim.tbl_map(function(pair)
        return pair[2]
      end, detached)
    )
    assert.equals(1, #notifications)
    assert.equals(vim.log.levels.ERROR, notifications[1].level)
    assert.truthy(notifications[1].msg:find("toolchain not available", 1, true))
    assert.truthy(notifications[1].msg:find("until :LspRetry", 1, true))
    assert.is_true(workspace.blocks(root))
    assert.is_true(workspace.is_dead(dead_id))
  end)

  it("blocks only that server and root", function()
    show(dead_id, fatal_message)

    assert.is_false(workspace.blocks(other_root))
    assert.is_false(workspace.blocks({ name = "rust_analyzer", root_dir = "/repo" }))
    assert.is_false(workspace.is_dead(9))
    assert.is_false(workspace.is_dead(nil))
  end)

  it("reports a dead root once", function()
    show(dead_id, fatal_message)
    show(dead_id, fatal_message)

    assert.equals(1, clients[dead_id].stops)
    assert.equals(1, #notifications)
  end)

  it("passes other messages to the default handler", function()
    show(dead_id, "Error loading workspace folders (expected 2, got 1)")
    show(dead_id, "some other failure")

    assert.equals(0, clients[dead_id].stops)
    assert.equals(0, #detached)
    assert.equals(2, #notifications)
    assert.truthy(notifications[1].msg:find("expected 2, got 1", 1, true))
    assert.truthy(notifications[2].msg:find("LSP[gopls] some other failure", 1, true))
    assert.is_false(workspace.blocks(root))
  end)

  it("keeps a dead root from restarting", function()
    local calls, restore = count_starts()

    assert.equals("started", vim.lsp.start(root))
    show(dead_id, fatal_message)
    assert.is_nil(vim.lsp.start(root))
    assert.same({ "/repo" }, calls)

    assert.equals("started", vim.lsp.start(other_root))
    assert.equals("started", vim.lsp.start({ cmd = { "server" } }))
    assert.same({ "/repo", "/other" }, calls)

    restore()
  end)

  it("keeps the guard when the global handler is removed", function()
    local base = vim.lsp.handlers["window/showMessage"]
    assert.equals(workspace.on_show, server_handler("window/showMessage"))
    assert.is_true(workspace.armed())

    vim.lsp.handlers["window/showMessage"] = nil
    assert.is_true(workspace.armed())

    show(dead_id, "some other failure")
    assert.truthy(notifications[1].msg:find("LSP[gopls] some other failure", 1, true))

    show(dead_id, fatal_message)
    assert.equals(1, clients[dead_id].stops)
    assert.is_true(workspace.blocks(root))

    vim.lsp.handlers["window/showMessage"] = base
  end)

  it("keeps a stopped client dead after retry", function()
    local highlight = server_handler("textDocument/documentHighlight")

    show(dead_id, fatal_message)
    workspace.retry()
    assert.is_false(workspace.blocks(root))
    assert.is_true(workspace.is_dead(dead_id))

    highlight(no_views, nil, ctx(dead_id))
    assert.equals(1, #notifications)

    show(dead_id, fatal_message)
    assert.equals(1, clients[dead_id].stops)
    assert.equals(1, #notifications)
  end)

  it("unblocks the root on retry", function()
    show(dead_id, fatal_message)

    assert.equals(1, workspace.retry())
    assert.is_false(workspace.blocks(root))
    assert.equals(0, workspace.retry())
  end)

  it("unblocks the roots through :LspRetry", function()
    local group = vim.api.nvim_create_augroup("LspWorkspaceSpec", { clear = true })
    local fired = 0
    vim.api.nvim_create_autocmd("FileType", {
      group = group,
      callback = function()
        fired = fired + 1
      end,
    })

    vim.cmd("LspRetry")
    assert.equals(0, fired)
    assert.equals(1, #notifications)
    assert.equals(vim.log.levels.INFO, notifications[1].level)

    show(dead_id, fatal_message)
    vim.cmd("LspRetry")
    assert.equals(1, fired)
    assert.is_false(workspace.blocks(root))
    assert.equals(3, #notifications)
    assert.equals(vim.log.levels.INFO, notifications[3].level)
  end)

  it("drops errors of a dead client", function()
    local highlight = server_handler("textDocument/documentHighlight")

    show(dead_id, fatal_message)
    assert.equals(1, #notifications)

    highlight(no_views, nil, ctx(9))
    assert.equals(2, #notifications)
    assert.truthy(notifications[2].msg:find("gopls: 0: no views", 1, true))

    highlight(no_views, nil, ctx(dead_id))
    assert.equals(2, #notifications)
  end)

  it("drops diagnostics of a dead client", function()
    local publish = server_handler("textDocument/publishDiagnostics")
    local uri = "file://" .. vim.fn.tempname()
    local range = {
      start = { line = 0, character = 0 },
      ["end"] = { line = 0, character = 1 },
    }
    local buffer

    publish(nil, { uri = uri, diagnostics = { { range = range, message = "kept" } } }, ctx(9))
    buffer = vim.fn.bufnr(vim.uri_to_fname(uri))
    assert.equals(1, #vim.diagnostic.get(buffer))

    show(dead_id, fatal_message)
    publish(nil, { uri = uri, diagnostics = { { range = range, message = "late" } } }, ctx(dead_id))
    assert.equals("kept", vim.diagnostic.get(buffer)[1].user_data.lsp.message)

    vim.diagnostic.reset(vim.lsp.diagnostic.get_namespace(9), buffer)
    vim.api.nvim_buf_delete(buffer, { force = true })
  end)

  it("hands live responses to the handler of the moment", function()
    local method = "textDocument/documentSymbol"
    local base = vim.lsp.handlers[method]
    local calls = {}
    vim.lsp.handlers[method] = function(_, _, ctx)
      calls[#calls + 1] = ctx.client_id
      return "delegated"
    end

    assert.equals("delegated", server_handler(method)(nil, {}, ctx(9)))
    assert.same({ 9 }, calls)

    vim.lsp.handlers[method] = base
  end)

  it("hooks lsp_signature ignore_error", function()
    local saved = _G._LSP_SIG_CFG
    local calls = 0
    _G._LSP_SIG_CFG = {
      ignore_error = function()
        calls = calls + 1
        return "base"
      end,
    }

    workspace.hook_signature()
    workspace.hook_signature()
    assert.is_true(workspace.signature_armed())

    show(dead_id, fatal_message)
    assert.is_true(_G._LSP_SIG_CFG.ignore_error(no_views, ctx(dead_id)))
    assert.equals("base", _G._LSP_SIG_CFG.ignore_error(no_views, ctx(9)))
    assert.equals(1, calls)

    _G._LSP_SIG_CFG = nil
    workspace.hook_signature()
    assert.is_false(workspace.signature_armed())
    local filter = workspace.signature_filter
    workspace.signature_filter = nil
    _G._LSP_SIG_CFG = { ignore_error = nil }
    assert.is_false(workspace.signature_armed())
    workspace.signature_filter = filter
    _G._LSP_SIG_CFG = saved
  end)
end)

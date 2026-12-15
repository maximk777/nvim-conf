local errorlog = require("config.errorlog")

describe("errorlog", function()
  local path

  before_each(function()
    path = vim.fn.tempname() .. "-errors.log"
    errorlog.setup({ path = path, interactive_only = false })
  end)

  after_each(function()
    errorlog.reset()
    os.remove(path)
  end)

  local function read()
    local f = io.open(path, "r")
    if not f then
      return ""
    end
    local content = f:read("*a")
    f:close()
    return content
  end

  it("appends error notifications with level, title and source", function()
    errorlog.log(vim.log.levels.ERROR, "boom", "tests")

    local content = read()
    assert.truthy(content:find("=== %d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d ERROR %[tests%] at .+:%d+ ==="))
    assert.truthy(content:find("boom"))
  end)

  it("suppresses duplicate notifications within a session", function()
    errorlog.log(vim.log.levels.WARN, "same thing", nil)
    errorlog.log(vim.log.levels.WARN, "same thing", nil)

    assert.equals(1, select(2, read():gsub("same thing", "")))
  end)

  it("keeps distinct messages", function()
    errorlog.log(vim.log.levels.ERROR, "first", nil)
    errorlog.log(vim.log.levels.ERROR, "second", nil)

    local content = read()
    assert.truthy(content:find("first"))
    assert.truthy(content:find("second"))
  end)

  it("ignores notifications below WARN", function()
    errorlog.log(vim.log.levels.INFO, "just so you know", nil)

    assert.equals(0, select(2, read():gsub("just so you know", "")))
  end)

  it("writes a session header on setup", function()
    assert.truthy(read():find("=== session %d%d%d%d%-%d%d%-%d%d"))
  end)

  it("stays silent until a UI attaches", function()
    local quiet = vim.fn.tempname() .. "-quiet.log"
    errorlog.setup({ path = quiet })
    errorlog.log(vim.log.levels.ERROR, "early bird", nil)

    local f = io.open(quiet, "r")
    if f then
      f:close()
    end
    assert.falsy(f)

    errorlog.enable()

    f = assert(io.open(quiet, "r"))
    local content = f:read("*a")
    f:close()
    assert.truthy(content:find("=== session"))
    assert.truthy(content:find("early bird"))
    os.remove(quiet)
  end)

  it("follows a notify replacement", function()
    local wrapped = errorlog.wrapped
    vim.notify = function() end

    errorlog.tick()

    assert.not_equals(wrapped, vim.notify)
    vim.notify("after takeover", vim.log.levels.ERROR, { title = "tests" })
    assert.truthy(read():find("after takeover"))
  end)

  it("does not wrap the LazyVim replay queue", function()
    local root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/lazyvim/util", "p")
    local file = root .. "/lazyvim/util/init.lua"
    vim.fn.writefile({ "return function() end" }, file)
    local queue = assert(loadfile(file))()
    vim.notify = queue

    errorlog.tick()

    assert.equals(queue, vim.notify)
    vim.notify = errorlog.wrapped
    vim.fn.delete(root, "rf")
  end)

  it("reads noice notifications through its manager", function()
    local added = {}
    package.loaded["noice.message.manager"] = {
      add = function(message)
        added[#added + 1] = message
      end,
    }
    local noice_notify = function() end
    package.loaded["noice.source.notify"] = { notify = noice_notify }
    vim.notify = noice_notify

    errorlog.tick()

    assert.equals(noice_notify, vim.notify)
    local manager = package.loaded["noice.message.manager"]
    manager.add({
      event = "notify",
      level = "error",
      opts = { title = "noice" },
      content = function()
        return "broken thing"
      end,
    })
    manager.add({
      event = "notify",
      level = "info",
      content = function()
        return "just so you know"
      end,
    })

    local content = read()
    assert.equals(2, #added)
    assert.truthy(content:find("ERROR %[noice%]"))
    assert.truthy(content:find("broken thing"))
    assert.falsy(content:find("just so you know", 1, true))

    package.loaded["noice.message.manager"] = nil
    package.loaded["noice.source.notify"] = nil
  end)

  it("lets NVIM_ERRORLOG redirect the log", function()
    local redirected = vim.fn.tempname() .. "-env.log"
    local saved = vim.env.NVIM_ERRORLOG
    vim.env.NVIM_ERRORLOG = redirected

    errorlog.setup({ path = nil, interactive_only = false })

    vim.env.NVIM_ERRORLOG = saved
    assert.equals(redirected, errorlog.path)
    os.remove(redirected)
  end)

  it("flushes message history carrying an error", function()
    vim.api.nvim_err_writeln("E999: errorlog-history-marker")
    errorlog.flush_messages()

    assert.truthy(read():find("E999: errorlog%-history%-marker"))
  end)

  it("keeps error text that carries no error code", function()
    errorlog.flush_messages()
    vim.api.nvim_echo({ { "errorlog-plain-error" } }, true, { err = true })
    errorlog.flush_messages()

    assert.truthy(read():find("errorlog%-plain%-error"))
  end)

  it("drops windows that carry no error", function()
    errorlog.flush_messages()
    vim.cmd("echomsg 'errorlog-noise-marker'")
    errorlog.flush_messages()

    assert.equals(0, select(2, read():gsub("errorlog%-noise%-marker", "")))
  end)

  it("appends only the delta on subsequent flushes", function()
    errorlog.flush_messages()
    vim.api.nvim_err_writeln("E999: errorlog-first-marker")
    errorlog.flush_messages()
    vim.api.nvim_err_writeln("E999: errorlog-second-marker")
    errorlog.flush_messages()

    local content = read()
    assert.equals(1, select(2, content:gsub("errorlog%-first%-marker", "")))
    assert.equals(1, select(2, content:gsub("errorlog%-second%-marker", "")))
  end)

  it("keeps errors and drops chatter", function()
    local text = table.concat({
      "",
      '"internal/router/router.go" 334L, 12000B',
      "",
      "41 lines yanked",
      "",
      '(mini.ai) No textobject "aа" found covering region within 500 lines',
      "",
      "1 change; before #5  1 second ago",
    }, "\n")

    assert.equals('(mini.ai) No textobject "aа" found covering region within 500 lines', errorlog.filter(text))
  end)

  it("keeps tracebacks attached to their error", function()
    local text = table.concat({
      'E5108: Lua: [string "vim/_core/editor"]:353: nvim_exec2(): Index out of bounds',
      "stack traceback:",
      "\t[C]: in function 'nvim_exec2'",
      "",
      "3 lines yanked",
    }, "\n")

    local kept = errorlog.filter(text)
    assert.truthy(kept:find("E5108", 1, true))
    assert.truthy(kept:find("[C]: in function 'nvim_exec2'", 1, true))
    assert.falsy(kept:find("3 lines yanked", 1, true))
  end)

  it("separates blocks with one blank line", function()
    local text = "E1: first\n\tcontinues\n\nnoise\nE2: second\n"

    assert.equals("E1: first\n\tcontinues\n\nE2: second", errorlog.filter(text))
  end)

  it("resets memory without touching the file", function()
    errorlog.log(vim.log.levels.ERROR, "kept", nil)

    errorlog.reset()

    assert.truthy(read():find("kept"))
    errorlog.log(vim.log.levels.ERROR, "kept", nil)
    assert.equals(2, select(2, read():gsub("\nkept\n", "")))
  end)

  it("clears without a path", function()
    local saved = errorlog.path
    errorlog.path = nil
    errorlog.clear()
    errorlog.path = saved
  end)

  it("never removes an idle default log, only on request", function()
    local guard = vim.fn.tempname() .. "-guard.log"
    local original = errorlog.default_path
    errorlog.default_path = function()
      return guard
    end
    errorlog.setup({ path = guard })
    local f = io.open(guard, "w")
    f:write("precious\n")
    f:close()

    errorlog.clear()
    local kept, err = io.open(guard, "r")
    if kept then
      kept:close()
    end
    assert.truthy(kept, err)

    errorlog.clear({ force = true })
    local removed = io.open(guard, "r")
    if removed then
      removed:close()
    end
    assert.falsy(removed)

    errorlog.default_path = original
    os.remove(guard)
  end)
end)

local doctor = require("util.doctor")

local function scratch()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return dir, function()
    vim.fn.delete(dir, "rf")
  end
end

local function write(dir, name, text)
  local file = io.open(dir .. "/" .. name, "w")
  file:write(text)
  file:close()
end

describe("doctor", function()
  it("lists parsers older than their pins", function()
    local dir, clean = scratch()
    write(dir, "go.revision", "111\n")
    write(dir, "lua.revision", "222\n")
    write(dir, "notes.txt", "junk")
    local pins = {
      go = { install_info = { revision = "333" } },
      lua = { install_info = { revision = "222" } },
      rust = { install_info = { revision = "999" } },
    }

    local stale, total = doctor.stale_parsers({ parser_info_dir = dir, pins = pins })

    assert.same({ "go" }, stale)
    assert.equals(2, total)
    clean()
  end)

  it("decodes swap file names", function()
    assert.equals("/Users/max/proj/a/b.go", doctor.decode_swap_name("%Users%max%proj%a%b.go.swp"))
    assert.equals("/tmp/100% done.go", doctor.decode_swap_name("%tmp%100%25 done.go.swp"))
  end)

  it("lists leftover swap files only", function()
    local dir, clean = scratch()
    write(dir, "%a%b.go.swp", "")
    write(dir, "undo.tmp", "")

    assert.same({ "/a/b.go" }, doctor.swap_files({ swap_dir = dir }))
    clean()
  end)

  it("finds embedded nvim whose host is gone", function()
    local ps = table.concat({
      "84170     1 nvim --embed .",
      " 9012   840 nvim --embed --headless",
      " 9013     1 nvim file.go",
      " 9014     1 gopls",
    }, "\n")

    assert.same({ { pid = 84170, command = "nvim --embed ." } }, doctor.parse_orphans(ps))
  end)

  it("checks the parsers of a given directory", function()
    local dir, clean = scratch()

    local broken, checked = doctor.broken_queries({ parser_dir = dir })

    assert.same({}, broken)
    assert.equals(0, checked)
    clean()
  end)

  it("formats failures with their details", function()
    local lines = doctor.format({
      { name = "fine", ok = true, detail = "48 parsers" },
      { name = "quiet", ok = true },
      { name = "broken", ok = false, detail = "first\nsecond" },
    })

    assert.truthy(lines[1]:match("^ConfigDoctor %d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$"))
    assert.equals("ok    fine: 48 parsers", lines[3])
    assert.equals("ok    quiet", lines[4])
    assert.equals("FAIL  broken", lines[5])
    assert.equals("        first", lines[6])
    assert.equals("        second", lines[7])
    assert.equals("1 failed. See docs/RUNBOOK.md.", lines[#lines])
  end)

  it("keeps the failure text out of passed checks", function()
    local failures = {
      "not on PATH",
      "stale, run",
      "lost its hook",
      "is missing",
      "wrapper is gone",
      "is not executable",
      "JAVA_HOME",
    }

    for _, result in ipairs(doctor.checks()) do
      if result.ok then
        for _, phrase in ipairs(failures) do
          assert.falsy(
            result.detail and result.detail:find(phrase, 1, true),
            result.name .. ": " .. tostring(result.detail)
          )
        end
      end
    end
  end)

  it("reports the plugin guards as idle without the plugins", function()
    local by_name = {}
    for _, result in ipairs(doctor.checks()) do
      by_name[result.name] = result
    end

    for _, name in ipairs({
      "which-key pointer guard armed",
      "which-key triggers stay ASCII",
      "langmapper keeps real mappings",
      "gr never falls to the builtin",
      "lsp_signature ignores dead clients",
    }) do
      assert.is_true(by_name[name].ok, name)
      assert.truthy(by_name[name].detail:find("not loaded yet", 1, true), name)
    end
  end)

  it("fails the guard checks when a loaded plugin lost its wrapper", function()
    package.loaded["which-key.state"] = {}
    package.loaded["which-key.triggers"] = {}
    package.loaded["langmapper.utils"] = {}
    package.loaded["config.keymaps"] = true

    local by_name = {}
    for _, result in ipairs(doctor.checks()) do
      by_name[result.name] = result
    end

    assert.is_false(by_name["which-key pointer guard armed"].ok)
    assert.is_false(by_name["which-key triggers stay ASCII"].ok)
    assert.is_false(by_name["langmapper keeps real mappings"].ok)
    assert.is_false(by_name["gr never falls to the builtin"].ok)
    assert.truthy(by_name["gr never falls to the builtin"].detail:find("gr mapping is missing", 1, true))

    package.loaded["which-key.state"] = nil
    package.loaded["which-key.triggers"] = nil
    package.loaded["langmapper.utils"] = nil
    package.loaded["config.keymaps"] = nil
  end)

  it("checks the LSP workspace guard", function()
    local workspace = require("config.lsp_workspace")
    local start = vim.lsp.start
    local function guard()
      for _, result in ipairs(doctor.checks()) do
        if result.name == "LSP dead-workspace guard armed" then
          return result
        end
      end
    end

    vim.lsp.start = function() end
    assert.is_false(guard().ok)
    assert.truthy(guard().detail:find("wrapper is gone", 1, true))

    vim.lsp.start = start
    workspace.setup()
    assert.is_true(guard().ok)

    local saved_signature, saved_config = package.loaded["lsp_signature"], _G._LSP_SIG_CFG
    package.loaded["lsp_signature"] = {}
    local function signature()
      for _, result in ipairs(doctor.checks()) do
        if result.name == "lsp_signature ignores dead clients" then
          return result
        end
      end
    end

    assert.is_false(signature().ok)
    assert.truthy(signature().detail:find("ignore_error wrapper is gone", 1, true))

    _G._LSP_SIG_CFG = {
      ignore_error = function()
        return false
      end,
    }
    workspace.hook_signature()
    assert.is_true(signature().ok)

    package.loaded["lsp_signature"], _G._LSP_SIG_CFG = saved_signature, saved_config
  end)
end)

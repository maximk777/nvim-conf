local ra = require("util.rust_analyzer")

local function runner_from(responses)
  local seen = {}
  return function(command, cwd)
    seen[#seen + 1] = { command = command, cwd = cwd }
    local key = table.concat(command, " ")
    local response = responses[key]
    if not response then
      return 1, ""
    end
    return response[1], response[2]
  end, seen
end

describe("rust-analyzer resolution", function()
  it("prefers the binary of the project's own toolchain", function()
    local runner, seen = runner_from({
      ["rustup which rust-analyzer"] = { 0, "/rustup/toolchains/1.96.0/bin/rust-analyzer" },
    })

    local found = ra.resolve("/repo", { runner = runner })

    assert.same({ path = "/rustup/toolchains/1.96.0/bin/rust-analyzer", source = "toolchain" }, found)
    assert.same({ "rustup", "which", "rust-analyzer" }, seen[1].command)
    assert.equals("/repo", seen[1].cwd)
  end)

  it("falls back to stable when the pinned toolchain lacks the component", function()
    local runner = runner_from({
      ["rustup which --toolchain stable rust-analyzer"] = { 0, "/rustup/toolchains/stable/bin/rust-analyzer" },
    })

    local found = ra.resolve("/repo", { runner = runner })

    assert.same({ path = "/rustup/toolchains/stable/bin/rust-analyzer", source = "stable" }, found)
    assert.is_not_nil(ra.message("stable"))
  end)

  it("falls back to PATH only when rustup has nothing", function()
    local runner = runner_from({})

    local found = ra.resolve("/repo", {
      runner = runner,
      exepath = function()
        return "/opt/homebrew/bin/rust-analyzer"
      end,
    })

    assert.same({ path = "/opt/homebrew/bin/rust-analyzer", source = "path" }, found)
    assert.is_not_nil(ra.message("path"))
  end)

  it("reports nothing found rather than guessing", function()
    local found = ra.resolve("/repo", {
      runner = runner_from({}),
      exepath = function()
        return ""
      end,
    })

    assert.is_nil(found)
  end)

  it("treats an empty rustup answer as a miss", function()
    local runner = runner_from({
      ["rustup which rust-analyzer"] = { 0, "" },
      ["rustup which --toolchain stable rust-analyzer"] = { 0, "/rustup/toolchains/stable/bin/rust-analyzer" },
    })

    local found = ra.resolve("/repo", { runner = runner })

    assert.equals("stable", found.source)
  end)

  it("stays quiet when the toolchain's own binary was used", function()
    assert.is_nil(ra.message("toolchain"))
  end)
end)

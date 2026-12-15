local java = require("util.java")

local REGISTRY = "sh"
local KEG = "/opt/homebrew/opt/openjdk@21"
local KEG_HOME = "/opt/homebrew/Cellar/openjdk@21/21.0.11/libexec/openjdk.jdk/Contents/Home"
local MS_HOME = "/jdks/ms-21/Contents/Home"

local function world(javas, releases, answers)
  local seen = {}
  return {
    registry = REGISTRY,
    realpath = function(path)
      return javas[path]
    end,
    readfile = function(path)
      return releases[path]
    end,
    runner = function(command)
      seen[#seen + 1] = table.concat(command, " ")
      local answer = answers[table.concat(command, " ")]
      if not answer then
        return 1, ""
      end
      return answer[1], answer[2]
    end,
    asked = seen,
  }
end

describe("java lookup", function()
  it("resolves the Homebrew keg to the real JDK home", function()
    local deps = world({ [KEG .. "/bin/java"] = KEG_HOME .. "/bin/java" }, {
      [KEG_HOME .. "/release"] = 'JAVA_VERSION="21.0.11"',
    }, {})

    assert.equals(KEG_HOME, java.find_home(21, deps))
    assert.equals(0, #deps.asked)
  end)

  it("falls back to the macOS registry", function()
    local deps = world({ [MS_HOME .. "/bin/java"] = MS_HOME .. "/bin/java" }, {
      [MS_HOME .. "/release"] = 'JAVA_VERSION="21.0.9"',
    }, { [REGISTRY .. " -v 21"] = { 0, "/jdks/ms-21/Contents/Home \n" } })

    assert.equals(MS_HOME, java.find_home(21, deps))
    assert.same({ REGISTRY .. " -v 21" }, deps.asked)
  end)

  it("skips a registry answer of another major", function()
    local deps = world({ ["/jdks/latest/bin/java"] = "/jdks/latest/bin/java" }, {
      ["/jdks/latest/release"] = 'JAVA_VERSION="25.0.2"',
    }, { [REGISTRY .. " -v 21"] = { 0, "/jdks/latest" } })

    assert.is_nil(java.find_home(21, deps))
  end)

  it("ignores a keg path that lost its java", function()
    local deps = world({}, {}, {})

    assert.is_nil(java.find_home(21, deps))
  end)

  it("reads legacy 1.x version strings", function()
    local deps = world({}, { ["/jdk8/release"] = 'JAVA_VERSION="1.8.0_292"' }, {})

    assert.equals(8, java.major_version("/jdk8", deps))
  end)

  it("reports nothing found rather than guessing", function()
    local deps = world({}, {}, {})

    assert.is_nil(java.cmd_env(21, deps))
  end)
end)

local lsp = require("util.lsp")

local function encoded(value)
  return vim.json.encode(value)
end

describe("lsp init options", function()
  it("sends empty init options as an object", function()
    local params = { initializationOptions = {} }

    lsp.object_init_options(params)

    assert.equals("{}", encoded(params.initializationOptions))
  end)

  it("leaves filled and missing options alone", function()
    local filled = { initializationOptions = { a = 1 } }
    lsp.object_init_options(filled)
    assert.same({ a = 1 }, filled.initializationOptions)

    local missing = {}
    lsp.object_init_options(missing)
    assert.is_nil(missing.initializationOptions)
  end)

  it("points the storage path at the project root", function()
    local params = {}

    lsp.storage_path_options(params, { root_dir = "/repo" })

    assert.same({ storagePath = "/repo" }, params.initializationOptions)
  end)

  it("sends an object when no root was found", function()
    local params = {}

    lsp.storage_path_options(params, {})

    assert.equals("{}", encoded(params.initializationOptions))
  end)
end)

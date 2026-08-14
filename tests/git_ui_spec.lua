local config = vim.fn.stdpath("config")

local function plugin(specs, name)
  for _, spec in ipairs(specs) do
    if spec[1] == name then
      return spec
    end
  end
  error("plugin spec not found: " .. name)
end

local function key(spec, lhs)
  for _, mapping in ipairs(spec.keys or {}) do
    if mapping[1] == lhs then
      return mapping
    end
  end
  error("keymap not found: " .. lhs)
end

describe("focused Git UI", function()
  local git_specs = dofile(config .. "/lua/plugins/git.lua")
  local snacks_spec = dofile(config .. "/lua/plugins/snacks.lua")[1]

  it("registers the expected top-level mappings", function()
    assert.equals("Blame File", key(plugin(git_specs, "FabijanZulj/blame.nvim"), "<leader>gb").desc)
    assert.equals("File History", key(plugin(git_specs, "folke/snacks.nvim"), "<leader>gh").desc)
    assert.equals("Git Status", key(plugin(git_specs, "folke/snacks.nvim"), "<leader>gs").desc)
    assert.equals("Branch History", key(plugin(git_specs, "sindrets/diffview.nvim"), "<leader>gH").desc)
  end)

  it("loads and configures blame.nvim", function()
    local spec = plugin(git_specs, "FabijanZulj/blame.nvim")
    vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/blame.nvim")

    assert.has_no.errors(function()
      require("blame").setup(spec.opts)
    end)
  end)

  it("provides current-file history and Git Status pickers", function()
    vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/snacks.nvim")
    local snacks = require("snacks")

    assert.is_function(snacks.picker.git_log_file)
    assert.is_function(snacks.picker.git_status)
  end)

  it("overrides Git Status discard without replacing select-all or stage", function()
    local picker = snacks_spec.opts.picker
    local keys = picker.sources.git_status.win.input.keys

    assert.is_function(picker.actions.discard_git_changes)
    assert.equals("discard_git_changes", keys["<C-r>"][1])
    assert.is_nil(keys["<C-a>"])
    assert.is_nil(keys["<Tab>"])
  end)
end)

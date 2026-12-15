vim.g.mapleader = " "

local compat = require("util.langmapper_compat")

local function has_plugin(name)
  local dir = vim.fn.stdpath("data") .. "/lazy/" .. name
  if vim.fn.isdirectory(dir) == 0 then
    pending(name .. " is not installed")
    return false
  end
  vim.opt.rtp:append(dir)
  return true
end

local function with_langmapper()
  require("langmapper").setup({ map_all_ctrl = false })
  compat.setup({ translated_wins = { " /" } })
end

local function rhs(lhs)
  return vim.fn.maparg(lhs, "n")
end

local function clear()
  for _, lhs in ipairs({ "<leader>,", "<leader>б", "<leader>?", "<leader>/", "<leader>.", "<leader>ю" }) do
    pcall(vim.keymap.del, "n", lhs)
  end
end

describe("langmapper_compat", function()
  it("tells real mappings from translations", function()
    assert.is_false(compat.is_real(nil))
    assert.is_false(compat.is_real({}))
    assert.is_false(compat.is_real({ desc = 'Grep LM (translate "<leader>?")' }))
    assert.is_true(compat.is_real({ desc = "Grep" }))
    assert.is_true(compat.is_real({ rhs = "x" }))
    assert.is_true(compat.is_real({ desc = "which-key-trigger" }))
  end)

  it("keeps the real mapping when a translation wants its lhs", function()
    if not has_plugin("langmapper.nvim") then
      return
    end
    with_langmapper()
    vim.keymap.set("n", "<leader>,", "switch", { desc = "Switch Buffer" })
    vim.keymap.set("n", "<leader>?", "keymaps", { desc = "Buffer Keymaps" })

    assert.equals("switch", rhs("<leader>,"))
    assert.equals("switch", rhs("<leader>б"))
    assert.equals("keymaps", rhs("<leader>?"))
    assert.equals("Switch Buffer", vim.fn.maparg("<leader>,", "n", false, true).desc)
    assert.is_true(compat.is_installed())
    clear()
  end)

  it("gives the translated slot to the winner", function()
    if not has_plugin("langmapper.nvim") then
      return
    end
    with_langmapper()
    vim.keymap.set("n", "<leader>/", "grep", { desc = "Grep (Root Dir)" })
    vim.keymap.set("n", "<leader>.", "scratch", { desc = "Toggle Scratch Buffer" })
    assert.equals("scratch", rhs("<leader>."))
    assert.is_false(compat.winners_in_place())

    compat.apply()

    assert.equals("grep", rhs("<leader>."))
    assert.equals("grep", rhs("<leader>ю"))
    assert.equals("Grep (Root Dir) (key of <leader>/)", vim.fn.maparg("<leader>.", "n", false, true).desc)
    assert.equals(
      'Grep (Root Dir) (key of <leader>/) LM (translate " .")',
      vim.fn.maparg("<leader>ю", "n", false, true).desc
    )
    assert.is_true(compat.winners_in_place())
    clear()
  end)

  it("skips a translation over a real mapping", function()
    if not has_plugin("langmapper.nvim") then
      return
    end
    with_langmapper()
    vim.keymap.set("n", "<leader>.", "scratch", { desc = "Toggle Scratch Buffer" })
    vim.keymap.set("n", "<leader>/", "grep", { desc = "Grep (Root Dir)" })
    assert.equals("scratch", rhs("<leader>."))

    compat.apply()

    assert.equals("grep", rhs("<leader>."))
    clear()
  end)
end)

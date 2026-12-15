local function has_plugin(name)
  local dir = vim.fn.stdpath("data") .. "/lazy/" .. name
  if vim.fn.isdirectory(dir) == 0 then
    pending(name .. " is not installed")
    return false
  end
  vim.opt.rtp:append(dir)
  return true
end

local function load()
  local layout = require("util.ru_layout")
  vim.opt.langmap = layout.langmap
  layout.wrap_getcharstr()
  require("langmapper").setup({ map_all_ctrl = false })
  require("util.langmapper_compat").setup({})
  require("util.which_key_compat").setup()
  require("which-key").setup({ triggers = { { "<auto>", mode = "n" } } })
  vim.api.nvim_input("<Esc>")
  vim.cmd("WhichKey n")
end

local function attach()
  local WK = require("which-key.buf")
  local Triggers = require("which-key.triggers")
  local buffer = vim.api.nvim_get_current_buf()
  WK.clear({ buf = buffer })
  local mode = WK.get({ mode = "n", buf = buffer })
  Triggers.suspended[mode] = nil
  Triggers.attach(mode)
end

local function run_trigger(lhs, event)
  local callback = vim.fn.maparg(lhs, "n", false, true).callback
  vim.defer_fn(function()
    if event.mouse then
      vim.api.nvim_input_mouse("left", "press", "", 0, 0, 3)
    else
      vim.api.nvim_input(event.keys)
    end
  end, 50)
  callback()
  vim.api.nvim_feedkeys("", "xt", false)
end

describe("which-key with langmapper", function()
  after_each(function()
    if package.loaded["which-key.buf"] then
      require("which-key.view").hide()
      require("which-key.buf").clear()
    end
  end)

  it("brings go-to typed in Russian to the mapping", function()
    if not (has_plugin("langmapper.nvim") and has_plugin("which-key.nvim")) then
      return
    end
    load()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "getClientsBalanceByWallets" })
    local hits = {}
    vim.keymap.set("n", "gr", function()
      hits[#hits + 1] = "gr"
    end, { buffer = 0, nowait = true, desc = "References" })
    vim.keymap.set("n", "gd", function()
      hits[#hits + 1] = "gd"
    end, { buffer = 0, desc = "Goto Definition" })
    attach()

    local own = vim.tbl_filter(function(trigger)
      return trigger.keys == "п"
    end, vim.tbl_values(require("which-key.triggers")._triggers))
    assert.equals(0, #own)
    assert.equals('which-key-trigger LM (translate "g")', vim.fn.maparg("п", "n", false, true).desc)

    run_trigger("п", { keys = "к" })
    assert.same({ "gr" }, hits)

    attach()
    run_trigger("п", { keys = "в" })
    assert.same({ "gr", "gd" }, hits)
  end)

  it("closes the menu on a mouse click and leaves the buffer alone", function()
    if not (has_plugin("langmapper.nvim") and has_plugin("which-key.nvim")) then
      return
    end
    load()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "getClientsBalanceByWallets" })
    attach()

    run_trigger("g", { mouse = true })

    assert.equals("getClientsBalanceByWallets", vim.api.nvim_get_current_line())
    assert.equals(1, #vim.api.nvim_list_wins())
    assert.equals("", vim.fn.keytrans(vim.fn.getcharstr(1)))
  end)
end)

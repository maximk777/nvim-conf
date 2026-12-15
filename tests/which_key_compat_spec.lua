local compat = require("util.which_key_compat")

local function has_plugin(name)
  local dir = vim.fn.stdpath("data") .. "/lazy/" .. name
  if vim.fn.isdirectory(dir) == 0 then
    pending(name .. " is not installed")
    return false
  end
  vim.opt.rtp:append(dir)
  return true
end

describe("which_key_compat", function()
  it("tells pointer events from keys", function()
    assert.is_true(compat.is_pointer_event("<LeftMouse>"))
    assert.is_true(compat.is_pointer_event("<C-LeftMouse>"))
    assert.is_true(compat.is_pointer_event("<LeftRelease>"))
    assert.is_true(compat.is_pointer_event("<ScrollWheelDown>"))
    assert.is_true(compat.is_pointer_event("<LeftDrag>"))
    assert.is_false(compat.is_pointer_event("r"))
    assert.is_false(compat.is_pointer_event("<Left>"))
    assert.is_false(compat.is_pointer_event("<Esc>"))
  end)

  it("keeps ASCII triggers only", function()
    local nodes = { { keys = "g" }, { keys = "п" }, { keys = "<C-W>" }, { keys = "х " } }
    assert.same({ nodes[1], nodes[3] }, compat.ascii_triggers(nodes))
  end)

  it("drops a pointer event read by which-key", function()
    if not has_plugin("which-key.nvim") then
      return
    end
    compat.setup()
    local State = require("which-key.state")

    assert.is_true(compat.pointer_guard_armed())
    assert.is_true(compat.triggers_are_ascii())

    vim.defer_fn(function()
      vim.api.nvim_input_mouse("left", "press", "", 0, 0, 1)
    end, 50)
    local ok, char = State.getchar()
    assert.is_false(ok)
    assert.equals("<LeftMouse>", vim.fn.keytrans(char))

    vim.defer_fn(function()
      vim.api.nvim_input("r")
    end, 50)
    local plain_ok, plain = State.getchar()
    assert.is_true(plain_ok)
    assert.equals("r", vim.fn.keytrans(plain))
  end)

  it("registers no trigger on a Cyrillic prefix", function()
    if not has_plugin("which-key.nvim") then
      return
    end
    compat.setup()
    local Buf = require("which-key.buf").Buf
    local Triggers = require("which-key.triggers")
    local mode = { buf = Buf.new(0), mode = "n", triggers = { { keys = "g" }, { keys = "п" } } }

    Triggers.update(mode)
    assert.equals("which-key-trigger", vim.fn.maparg("g", "n", false, true).desc)
    assert.equals("", vim.fn.maparg("п", "n"))

    Triggers.detach(mode)
    assert.equals("", vim.fn.maparg("g", "n"))
  end)
end)

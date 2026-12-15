local commands = require("config.commands")

describe("commands", function()
  it("registers the shifted aliases", function()
    commands.setup()

    for _, name in ipairs({ "Q", "Qa", "QA", "W", "Wa", "WA", "Wq", "WQ", "Wqa", "WQA", "X" }) do
      assert.equals(2, vim.fn.exists(":" .. name))
    end
  end)

  it("routes an alias to the real command", function()
    local file = vim.fn.tempname()
    vim.cmd.enew()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "alias" })

    vim.cmd("W " .. file)

    assert.equals("alias", table.concat(vim.fn.readfile(file), "\n"))
    os.remove(file)
  end)
end)

-- shifted command aliases
local M = {}

local aliases = {
  Q = "q",
  Qa = "qa",
  QA = "qa",
  W = "w",
  Wa = "wa",
  WA = "wa",
  Wq = "wq",
  WQ = "wq",
  Wqa = "wqa",
  WQA = "wqa",
  X = "x",
}

function M.setup()
  for typo, real in pairs(aliases) do
    vim.api.nvim_create_user_command(typo, function(opts)
      vim.cmd({ cmd = real, args = opts.fargs, bang = opts.bang })
    end, {
      nargs = "*",
      bang = true,
      complete = real:sub(1, 1) == "w" and "file" or nil,
      desc = "Alias for :" .. real,
    })
  end

  vim.api.nvim_create_user_command("ConfigDoctor", function()
    local doctor = require("util.doctor")
    doctor.run(doctor.show)
  end, { desc = "Check the known failure classes" })
end

return M

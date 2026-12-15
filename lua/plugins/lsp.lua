return {
  -- an empty table would reach servers as []
  {
    "neovim/nvim-lspconfig",
    init = function()
      vim.lsp.config("*", {
        before_init = require("util.lsp").object_init_options,
      })
    end,
  },
}

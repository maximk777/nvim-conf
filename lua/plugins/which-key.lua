-- which-key compat wrappers
return {
  "folke/which-key.nvim",
  config = function(_, opts)
    require("which-key").setup(opts)
    require("util.which_key_compat").setup()
  end,
}

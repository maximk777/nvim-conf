-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

-- Parsers follow nvim-treesitter updates
vim.api.nvim_create_autocmd("User", {
  pattern = "LazyUpdate",
  callback = function()
    require("lazyvim.util").treesitter.build(function()
      require("nvim-treesitter").update(nil, { summary = true })
    end)
  end,
})

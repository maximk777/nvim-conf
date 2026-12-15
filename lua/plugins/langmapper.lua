-- Russian (ЙЦУКЕН) layout in Normal mode: plugin keymaps react like the Latin layout
return {
  "Wansmer/langmapper.nvim",
  lazy = false,
  priority = 1,
  config = function()
    require("langmapper").setup({})
    require("util.langmapper_compat").setup({ translated_wins = { " /" } })
    -- translate already registered mappings (built-in + vimscript), lazy-loaded ones
    -- are handled by the hacked keymap functions from setup()
    require("langmapper").automapping({ global = true, buffer = true })
    vim.api.nvim_create_autocmd("User", {
      pattern = "VeryLazy",
      callback = function()
        vim.schedule(require("util.langmapper_compat").apply)
      end,
    })
  end,
}

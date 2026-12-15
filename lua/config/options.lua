-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lazyvim/config/options.lua
-- Add any additional options here

local opt = vim.opt

opt.scrolloff = 8

-- Disable all snacks.nvim animations
vim.g.snacks_animate = false

-- Disable autoformat on save (use <leader>cf for manual formatting)
vim.g.autoformat = false

-- swap off, undo persists
opt.swapfile = false

-- Mason bin on PATH
local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
if (vim.uv or vim.loop).fs_stat(mason_bin) then
  local sep = vim.fn.has("win32") == 1 and ";" or ":"
  vim.env.PATH = mason_bin .. sep .. vim.env.PATH
end

local layout = require("util.ru_layout")

-- Normal mode langmap
opt.langmap = layout.langmap

-- translated getcharstr prompts
layout.wrap_getcharstr()

-- ":" cmdline typed in Russian becomes Latin ("/" and "?" keep Russian text)
-- Toggle with :RuCmdToggle
vim.g.ru_cmdline_translate = true

for _, pair in ipairs(layout.pairs) do
  vim.keymap.set("c", pair.ru, function()
    if vim.g.ru_cmdline_translate and vim.fn.getcmdtype() == ":" then
      return pair.en
    end
    return pair.ru
  end, { expr = true, replace_keycodes = true })
end

vim.api.nvim_create_user_command("RuCmdToggle", function()
  vim.g.ru_cmdline_translate = not vim.g.ru_cmdline_translate
  print("ru cmdline translate: " .. tostring(vim.g.ru_cmdline_translate))
end, {})

-- Use basedpyright (strict, fast pyright fork) as the Python LSP
vim.g.lazyvim_python_lsp = "basedpyright"

-- Go uses tabs (gofumpt convention)
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "go", "gomod", "gowork", "gotmpl" },
  callback = function()
    vim.bo.tabstop = 4
    vim.bo.shiftwidth = 4
    vim.bo.expandtab = false
  end,
})

-- Rust uses 4-space indentation (rustfmt convention)
vim.api.nvim_create_autocmd("FileType", {
  pattern = "rust",
  callback = function()
    vim.bo.tabstop = 4
    vim.bo.shiftwidth = 4
  end,
})

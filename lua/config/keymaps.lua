-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local map = vim.keymap.set

-- Center screen after search
map("n", "n", "nzzzv", { desc = "Next Search Result (Centered)" })
map("n", "N", "Nzzzv", { desc = "Prev Search Result (Centered)" })

-- Center screen after half-page jumps
map("n", "<C-d>", "<C-d>zz", { desc = "Half Page Down (Centered)" })
map("n", "<C-u>", "<C-u>zz", { desc = "Half Page Up (Centered)" })

-- Indent / outdent with Tab / Shift-Tab
map("n", "<Tab>", ">>", { desc = "Indent Line" })
map("n", "<S-Tab>", "<<", { desc = "Outdent Line" })
map("v", "<Tab>", ">gv", { desc = "Indent Selection" })
map("v", "<S-Tab>", "<gv", { desc = "Outdent Selection" })

-- LSP definition, else tags
local function goto_definition(fallback)
  return function()
    if #vim.lsp.get_clients({ bufnr = 0, method = "textDocument/definition" }) > 0 then
      vim.lsp.buf.definition()
      return
    end
    local keys = vim.api.nvim_replace_termcodes(fallback, true, true, true)
    vim.api.nvim_feedkeys(keys, "n", false)
  end
end

map("n", "<C-]>", goto_definition("<C-]>"), { desc = "Goto Definition (LSP or tag)" })
map("n", "g<C-]>", goto_definition("g<C-]>"), { desc = "Goto Definition (LSP or tag)" })

-- References fallback without a language server
map("n", "gr", function()
  vim.notify("No language server attached to this buffer", vim.log.levels.INFO)
end, { nowait = true, desc = "References (no language server)" })

-- Scratch buffer, the `.` key after <leader> belongs to grep
map("n", "<leader>p", function()
  Snacks.scratch()
end, { desc = "Toggle Scratch Buffer" })

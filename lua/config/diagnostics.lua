-- guards underline handler against stale diagnostics (neovim#40838)
local M = {}

function M.setup()
  local underline = vim.diagnostic.handlers.underline
  local orig_show = underline.show
  underline.show = function(namespace, bufnr, diagnostics, opts)
    local ok, line_count = pcall(vim.api.nvim_buf_line_count, bufnr)
    if not ok then
      return
    end
    local valid = {}
    for _, d in ipairs(diagnostics) do
      if d.lnum < line_count then
        if (d.end_lnum or d.lnum) < line_count then
          valid[#valid + 1] = d
        else
          local clamped = vim.deepcopy(d)
          clamped.end_lnum = line_count - 1
          valid[#valid + 1] = clamped
        end
      end
    end
    return orig_show(namespace, bufnr, valid, opts)
  end
end

return M

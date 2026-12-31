require("config.errorlog").setup()
require("config.diagnostics").setup()
require("config.commands").setup()
require("config.lsp_workspace").setup()
require("util.lsp_snippet").setup()

-- bootstrap lazy.nvim, LazyVim and your plugins
require("config.lazy")

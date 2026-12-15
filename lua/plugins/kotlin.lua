-- pinned JDK for KLS
return {
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      local java = require("util.java")
      java.pin("kotlin_language_server", java.kls_major)
      opts.servers = opts.servers or {}
      local server = opts.servers.kotlin_language_server or {}
      opts.servers.kotlin_language_server = vim.tbl_deep_extend("force", server, {
        cmd_env = java.cmd_env(java.kls_major),
        before_init = require("util.lsp").storage_path_options,
      })
      return opts
    end,
  },
}

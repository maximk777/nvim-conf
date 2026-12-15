-- keeps LSP init options a JSON object
local M = {}

--- empty init options become {}
---@param params lsp.InitializeParams
function M.object_init_options(params)
  local options = params.initializationOptions
  if type(options) == "table" and next(options) == nil then
    params.initializationOptions = vim.empty_dict()
  end
end

---@param params lsp.InitializeParams
---@param config vim.lsp.Config
function M.storage_path_options(params, config)
  params.initializationOptions = config.root_dir and { storagePath = config.root_dir } or vim.empty_dict()
end

return M

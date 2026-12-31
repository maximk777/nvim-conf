-- rewrites gopls argument placeholders
local M = {}

local completion = "textDocument/completion"
local snippet_format = 2
local kinds = { [2] = true, [3] = true }
local keywords = {}
for word in
  ("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var"):gmatch(
    "%S+"
  )
do
  keywords[word] = true
end

local function placeholder_text(body)
  local name = body:match("^([%a_][%w_]*) .+$")
  if not name or keywords[name] then
    return ""
  end
  return name
end

local function closing_brace(s, from)
  local i = from
  while i <= #s do
    local char = s:sub(i, i)
    if char == "\\" then
      i = i + 2
    elseif char == "}" then
      return i
    else
      i = i + 1
    end
  end
  return nil
end

local function rewrite_snippet(s)
  local out, i = {}, 1
  while i <= #s do
    if s:sub(i, i + 1) == "${" then
      local close = closing_brace(s, i + 2)
      if not close then
        out[#out + 1] = s:sub(i)
        break
      end
      local index, body = s:sub(i + 2, close - 1):match("^(%d+):(.*)$")
      if not index or body:find("${", 1, true) then
        out[#out + 1] = s:sub(i, close)
      else
        out[#out + 1] = "${" .. index .. ":" .. placeholder_text(body) .. "}"
      end
      i = close + 1
    elseif s:sub(i, i) == "\\" and i < #s then
      out[#out + 1] = s:sub(i, i + 1)
      i = i + 2
    else
      out[#out + 1] = s:sub(i, i)
      i = i + 1
    end
  end
  return table.concat(out)
end

local function rewrite_item(item)
  if not kinds[item.kind] or item.insertTextFormat ~= snippet_format then
    return
  end
  if item.insertText ~= nil then
    item.insertText = rewrite_snippet(item.insertText)
  end
  if item.textEdit ~= nil and item.textEdit.newText ~= nil then
    item.textEdit.newText = rewrite_snippet(item.textEdit.newText)
  end
end

---@param result lsp.CompletionList|lsp.CompletionItem[]?
---@return lsp.CompletionList|lsp.CompletionItem[]?
function M.rewrite(result)
  local items = result
  if type(result) == "table" and result.items ~= nil then
    items = result.items
  end
  if type(items) ~= "table" then
    return result
  end
  for _, item in ipairs(items) do
    if type(item) == "table" then
      rewrite_item(item)
    end
  end
  return result
end

---@param request fun(self: vim.lsp.Client, method: string, params?: table, handler?: lsp.Handler, bufnr?: integer): boolean, integer?
---@return fun(self: vim.lsp.Client, method: string, params?: table, handler?: lsp.Handler, bufnr?: integer): boolean, integer?
function M.wrap(request)
  return function(self, method, params, handler, bufnr)
    if method == completion then
      handler = handler or self:_resolve_handler(method)
      if handler ~= nil then
        local inner = handler
        handler = function(err, result, ctx, config)
          if err == nil then
            result = M.rewrite(result)
          end
          return inner(err, result, ctx, config)
        end
      end
    end
    return request(self, method, params, handler, bufnr)
  end
end

function M.setup()
  if M.base ~= nil then
    return
  end
  require("vim.lsp")
  M.base = vim.lsp.client.request
  M.wrapped = M.wrap(M.base)
  vim.lsp.client.request = M.wrapped
end

---@return boolean
function M.armed()
  return M.base ~= nil and vim.lsp.client.request == M.wrapped
end

return M

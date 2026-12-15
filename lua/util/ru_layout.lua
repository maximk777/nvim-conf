-- Russian layout tables
local M = {}

-- stylua: ignore start
local en = [[`qwertyuiop[]asdfghjkl;'zxcvbnm,.]]
local ru = [[ёйцукенгшщзхъфывапролджэячсмитьбю]]
local en_shift = [[~QWERTYUIOP{}ASDFGHJKL:"ZXCVBNM<>]]
local ru_shift = [[ЁЙЦУКЕНГШЩЗХЪФЫВАПРОЛДЖЭЯЧСМИТЬБЮ]]
-- stylua: ignore end

local function chars(str)
  return vim.fn.split(str, [[\zs]])
end

local function zip(ru_row, en_row)
  local ru_chars, en_chars = chars(ru_row), chars(en_row)
  assert(#ru_chars == #en_chars, "layout rows differ in length")
  local pairs_ = {}
  for index = 1, #ru_chars do
    pairs_[#pairs_ + 1] = { ru = ru_chars[index], en = en_chars[index] }
  end
  return pairs_
end

M.pairs = vim.list_extend(zip(ru, en), zip(ru_shift, en_shift))

local translation = {}
for _, pair in ipairs(M.pairs) do
  translation[pair.ru] = pair.en
end

--- @param char string
--- @return string
function M.translate(char)
  return translation[char] or char
end

local function escape(str)
  return vim.fn.escape(str, [[;,."|\]])
end

M.langmap = vim.fn.join({
  escape(ru_shift) .. ";" .. escape(en_shift),
  escape(ru) .. ";" .. escape(en),
}, ",")

local function translate_prompt(original)
  return function(...)
    return M.translate(original(...))
  end
end

--- translates getcharstr prompts
function M.wrap_getcharstr()
  if vim.fn.getcharstr == M.getcharstr then
    return
  end
  M.getcharstr = translate_prompt(vim.fn.getcharstr)
  vim.fn.getcharstr = M.getcharstr
end

return M

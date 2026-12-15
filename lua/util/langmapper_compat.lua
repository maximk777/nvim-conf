-- HACK: wraps langmapper internals in memory, see docs/RUNBOOK.md
local M = {}

local translated_mark = "LM ("

---@param info table? maparg() dict
---@return boolean
function M.is_real(info)
  return type(info) == "table"
    and not vim.tbl_isempty(info)
    and not tostring(info.desc or ""):find(translated_mark, 1, true)
end

local function owned(lhs, mode)
  for letter in mode:gmatch("%a") do
    if M.is_real(vim.fn.maparg(lhs, letter, false, true)) then
      return true
    end
  end
  return false
end

local function layouts()
  return require("langmapper.config").config.use_layouts
end

local function slot_desc(info, lhs)
  local base = tostring(info.desc or "")
  return (base ~= "" and base .. " " or "") .. "(key of " .. lhs:gsub("^ ", "<leader>") .. ")"
end

M.translated_wins = {}
local map_for_layouts

---@return boolean
function M.is_installed()
  local utils = package.loaded["langmapper.utils"]
  return map_for_layouts ~= nil and utils ~= nil and utils._map_for_layouts == map_for_layouts
end

---@return boolean
function M.winners_in_place()
  if #M.translated_wins == 0 then
    return true
  end
  local utils = require("langmapper.utils")
  for _, lhs in ipairs(M.translated_wins) do
    local info = vim.fn.maparg(lhs, "n", false, true)
    if not M.is_real(info) then
      return false
    end
    for _, lang in ipairs(layouts()) do
      local slot = utils.translate_keycode(lhs, lang)
      if slot ~= lhs and vim.fn.maparg(slot, "n", false, true).desc ~= slot_desc(info, lhs) then
        return false
      end
    end
  end
  return true
end

---@param opts? { translated_wins?: string[] } lhs keeping their slot
function M.setup(opts)
  local utils = require("langmapper.utils")
  M.translated_wins = (opts or {}).translated_wins or {}
  if map_for_layouts ~= nil and utils._map_for_layouts == map_for_layouts then
    return
  end
  local orig = utils._map_for_layouts
  map_for_layouts = function(mode, lhs, rhs, map_opts, map_cb)
    return orig(mode, lhs, rhs, map_opts, function(m, tr_lhs, tr_rhs, tr_opts)
      if owned(tr_lhs, m) then
        return
      end
      return map_cb(m, tr_lhs, tr_rhs, tr_opts)
    end)
  end
  utils._map_for_layouts = map_for_layouts
end

--- applies the slot winners
function M.apply()
  local utils = require("langmapper.utils")
  for _, lhs in ipairs(M.translated_wins) do
    local info = vim.fn.maparg(lhs, "n", false, true)
    if M.is_real(info) then
      for _, lang in ipairs(layouts()) do
        local slot = utils.translate_keycode(lhs, lang)
        if slot ~= lhs then
          if not vim.tbl_isempty(vim.fn.maparg(slot, "n", false, true)) then
            vim.keymap.del("n", slot)
          end
          vim.keymap.set("n", slot, info.callback or info.rhs, {
            desc = slot_desc(info, lhs),
            nowait = info.nowait == 1 or nil,
          })
        end
      end
    end
  end
end

return M

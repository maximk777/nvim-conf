-- HACK: wraps which-key 3.17.0 internals in memory, see docs/RUNBOOK.md
local M = {}

local pointer_kinds = { "Mouse", "ScrollWheel", "Release", "Drag" }
local special_lead = 0x80
local non_ascii = "[\128-\255]"

---@param key string keytrans() name
---@return boolean
function M.is_pointer_event(key)
  for _, kind in ipairs(pointer_kinds) do
    if key:find(kind, 1, true) then
      return true
    end
  end
  return false
end

---@param nodes table[] trigger nodes
---@return table[]
function M.ascii_triggers(nodes)
  return vim.tbl_filter(function(node)
    return not node.keys:find(non_ascii)
  end, nodes)
end

local getchar
local update

---@return boolean
function M.pointer_guard_armed()
  local State = package.loaded["which-key.state"]
  return getchar ~= nil and State ~= nil and State.getchar == getchar
end

---@return boolean, integer count
function M.triggers_are_ascii()
  local Triggers = package.loaded["which-key.triggers"]
  if update == nil or Triggers == nil or Triggers.update ~= update then
    return false, 0
  end
  local count = 0
  for _, trigger in pairs(Triggers._triggers) do
    count = count + 1
    if trigger.keys:find(non_ascii) then
      return false, count
    end
  end
  return true, count
end

function M.setup()
  local Triggers = require("which-key.triggers")
  local State = require("which-key.state")

  local orig_update = Triggers.update
  update = function(mode, triggers)
    return orig_update(mode, triggers or M.ascii_triggers(mode.triggers))
  end
  Triggers.update = update

  local orig_getchar = State.getchar
  getchar = function()
    local ok, char = orig_getchar()
    if ok and type(char) == "string" and char:byte(1) == special_lead and M.is_pointer_event(vim.fn.keytrans(char)) then
      return false, char
    end
    return ok, char
  end
  State.getchar = getchar
end

return M

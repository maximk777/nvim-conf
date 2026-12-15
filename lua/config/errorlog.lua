-- persists nvim errors to a file
local M = {}

local uv = vim.uv or vim.loop
local levels = { [0] = "TRACE", "DEBUG", "INFO", "WARN", "ERROR" }
local named_levels = {}
for number, name in pairs(levels) do
  named_levels[name] = number
end

local max_bytes = 512 * 1024
local flush_interval_ms = 5000
local max_pending = 200
local min_level = vim.log.levels.WARN

-- lines that are errors
local signals = {
  "^E%d+:",
  "^W%d+:",
  "^ERROR",
  "^WARNING",
  "^Error",
  "^stack traceback:",
  "^vim%.[%w_]+ callback:",
  "^Lua callback:",
  "^RPC%[",
  "^LSP%[",
  "^%(%w[%.%w_-]*%)",
}

M.path = nil
M.wrapped = nil
M.timer = nil
M.enabled = false

local interactive_only = true
local seen = {}
local last_dump = nil
local last_err = nil
local pending = {}

local function default_path()
  return vim.fn.stdpath("state") .. "/nvim-errors.log"
end

M.default_path = default_path

local function has_ui()
  return #vim.api.nvim_list_uis() > 0
end

local function rotate()
  local stat = uv.fs_stat(M.path)
  if stat and stat.size > max_bytes then
    uv.fs_rename(M.path, M.path .. ".1")
  end
end

local function append(text)
  rotate()
  local fd = uv.fs_open(M.path, "a", 420)
  if not fd then
    return
  end
  uv.fs_write(fd, text)
  uv.fs_close(fd)
end

local function session_header()
  return os.date("\n=== session %Y-%m-%d %H:%M:%S nvim " .. vim.version().major .. "." .. vim.version().minor)
    .. " ===\n"
end

local function enable()
  M.enabled = true
  append(session_header())
  for _, text in ipairs(pending) do
    append(text)
  end
  pending = {}
end

M.enable = enable

local function stash(text)
  pending[#pending + 1] = text
  if #pending > max_pending then
    table.remove(pending, 1)
  end
end

local function is_signal(line)
  for _, pattern in ipairs(signals) do
    if line:find(pattern) then
      return true
    end
  end
  return false
end

local function filter(text)
  local kept = {}
  local block = false
  for line in (text .. "\n"):gmatch("(.-)\n") do
    if is_signal(line) then
      if #kept > 0 and not block then
        kept[#kept + 1] = ""
      end
      kept[#kept + 1] = line
      block = true
    elseif block and line ~= "" then
      kept[#kept + 1] = line
    else
      block = false
    end
  end
  return table.concat(kept, "\n")
end

M.filter = filter

local function message_text(msg)
  if type(msg) == "table" then
    return vim.tbl_islist(msg) and table.concat(vim.tbl_map(tostring, msg), "\n") or vim.inspect(msg)
  end
  return tostring(msg)
end

local function normalize_level(level)
  if type(level) == "number" then
    return level
  end
  return named_levels[tostring(level):upper()] or vim.log.levels.ERROR
end

local function source()
  for level = 3, 8 do
    local info = debug.getinfo(level, "Sl")
    if not info then
      return "?"
    end
    if not info.short_src:find("config[/\\]errorlog%.lua$") then
      return info.short_src .. ":" .. tostring(info.currentline)
    end
  end
  return "?"
end

local function head(level, msg, title)
  return table.concat({
    "=== ",
    os.date("%Y-%m-%d %H:%M:%S "),
    levels[level] or "LOG",
    title and " [" .. tostring(title) .. "]" or "",
    " at ",
    source(),
    " ===",
  })
end

--- @param level integer|string?
--- @param msg string|table
--- @param title string?
function M.log(level, msg, title)
  level = normalize_level(level or vim.log.levels.ERROR)
  if not M.path or level < min_level then
    return
  end
  msg = message_text(msg)
  local key = (title or "") .. "\0" .. msg
  if seen[key] then
    return
  end
  seen[key] = true
  local text = head(level, msg, title) .. "\n" .. msg .. "\n"
  if M.enabled then
    append(text)
  else
    stash(text)
  end
end

--- flushes error deltas
function M.flush_messages()
  if not M.path or not M.enabled then
    return
  end
  local ok, out = pcall(vim.api.nvim_exec2, "messages", { output = true })
  if not ok then
    return
  end
  local cur = (out and out.output) or ""
  local delta, full = "", false
  if cur ~= "" and cur ~= last_dump then
    if last_dump and cur:sub(1, #last_dump) == last_dump then
      delta = cur:sub(#last_dump + 1)
    else
      delta, full = cur, true
    end
  end
  local err = tostring(vim.v.errmsg) .. "\0" .. tostring(vim.v.warning)
  local text = err ~= last_err and delta or filter(delta)
  last_dump = cur
  last_err = err
  if text ~= "" then
    append(os.date("=== %Y-%m-%d %H:%M:%S ") .. (full and "messages (full)" or "messages") .. " ===\n" .. text .. "\n")
  end
end

local function noice_owns_notify()
  local source = package.loaded["noice.source.notify"]
  return source ~= nil and vim.notify == source.notify
end

--- hooks the noice message manager
local function hook_noice()
  local manager = package.loaded["noice.message.manager"]
  if not manager or manager.add == M.noice_add then
    return
  end
  local base = manager.add
  M.noice_add = function(message)
    if message.event == "notify" then
      M.log(message.level, message:content(), message.opts and message.opts.title)
    end
    return base(message)
  end
  manager.add = M.noice_add
end

--- detects the LazyVim queue
local function is_lazyvim_queue(fn)
  return type(fn) == "function" and debug.getinfo(fn, "S").source:find("lazyvim/util/init%.lua$") ~= nil
end

local function wrap_notify()
  if noice_owns_notify() or vim.notify == M.wrapped or is_lazyvim_queue(vim.notify) then
    return
  end
  local base = vim.notify
  M.wrapped = function(msg, level, opts)
    M.log(level, msg, opts and opts.title)
    return base(msg, level, opts)
  end
  vim.notify = M.wrapped
end

--- @return boolean
function M.hooked()
  local manager = package.loaded["noice.message.manager"]
  return vim.notify == M.wrapped or (manager ~= nil and manager.add == M.noice_add)
end

--- re-arms hooks, flushes
function M.tick()
  hook_noice()
  wrap_notify()
  if not M.enabled and (not interactive_only or has_ui()) then
    enable()
  end
  M.flush_messages()
end

--- forgets in-memory state
function M.reset()
  seen = {}
  last_dump = nil
  last_err = nil
  pending = {}
end

--- @param opts? { force: boolean }
function M.clear(opts)
  M.reset()
  local removable = M.path ~= nil and (M.enabled or M.path ~= M.default_path() or (opts and opts.force))
  if removable then
    os.remove(M.path)
  end
end

local function guard(fn)
  local ok, err = pcall(fn)
  if not ok then
    pcall(append, os.date("=== %Y-%m-%d %H:%M:%S errorlog failure ===\n") .. tostring(err) .. "\n")
  end
end

function M.setup(opts)
  opts = opts or {}
  M.path = opts.path or vim.env.NVIM_ERRORLOG or default_path()
  interactive_only = opts.interactive_only ~= false
  M.enabled = false
  M.reset()

  if M.timer then
    M.timer:stop()
    M.timer:close()
  end
  M.timer = uv.new_timer()
  M.timer:start(flush_interval_ms, flush_interval_ms, function()
    vim.schedule(function()
      guard(M.tick)
    end)
  end)

  local group = vim.api.nvim_create_augroup("ErrorLog", { clear = true })
  vim.api.nvim_create_autocmd({ "VimEnter", "UIEnter" }, {
    group = group,
    callback = function()
      M.tick()
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "VeryLazy",
    callback = wrap_notify,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    once = true,
    callback = function()
      if M.timer then
        M.timer:stop()
        M.timer:close()
        M.timer = nil
      end
      guard(M.flush_messages)
    end,
  })

  wrap_notify()
  if not interactive_only then
    enable()
  end
end

vim.api.nvim_create_user_command("ErrorLog", function()
  vim.cmd.split(vim.fn.fnameescape(M.path))
end, {})

vim.api.nvim_create_user_command("ErrorLogClear", function()
  M.clear({ force = true })
end, {})

vim.lsp.log.set_level("WARN")

return M

-- checks known failure classes
local M = {}

local query_kinds = { "highlights", "injections", "locals", "folds" }

local function read(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return text
end

local function list(dir)
  if vim.fn.isdirectory(dir) == 0 then
    return {}
  end
  return vim.fn.readdir(dir)
end

---@return string[]?, integer stale parsers, nil without pins
function M.stale_parsers(deps)
  deps = deps or {}
  local pins = deps.pins
  if not pins then
    local ok, parsers = pcall(require, "nvim-treesitter.parsers")
    if not ok then
      return nil, 0
    end
    pins = parsers
  end
  local dir = deps.parser_info_dir or (vim.fn.stdpath("data") .. "/site/parser-info")
  local stale, total = {}, 0
  for _, file in ipairs(list(dir)) do
    local lang = file:match("^(.*)%.revision$")
    if lang then
      total = total + 1
      local pin = vim.tbl_get(pins, lang, "install_info", "revision")
      if pin and pin ~= vim.trim(read(dir .. "/" .. file) or "") then
        stale[#stale + 1] = lang
      end
    end
  end
  table.sort(stale)
  return stale, total
end

---@return string[] broken parsers or queries, integer parsers checked
function M.broken_queries(deps)
  deps = deps or {}
  local dir = deps.parser_dir or (vim.fn.stdpath("data") .. "/site/parser")
  local broken, checked = {}, 0
  for _, file in ipairs(list(dir)) do
    local lang = file:match("^(.*)%.so$")
    if lang then
      checked = checked + 1
      local ok, err = pcall(vim.treesitter.language.add, lang, { path = dir .. "/" .. file })
      if not ok then
        broken[#broken + 1] = lang .. ": " .. tostring(err)
      else
        for _, kind in ipairs(query_kinds) do
          local compiled, query_err = pcall(vim.treesitter.query.get, lang, kind)
          if not compiled then
            broken[#broken + 1] = lang .. "/" .. kind .. ": " .. tostring(query_err)
          end
        end
      end
    end
  end
  return broken, checked
end

---@return string decoded path
function M.decode_swap_name(name)
  local path = name:gsub("%%(%x%x)", function(hex)
    local code = tonumber(hex, 16)
    local char = string.char(code)
    local escaped = code >= 0x20 and not char:match("^%w$")
    if escaped then
      return code == 0x25 and "\0" or char
    end
    return nil
  end)
  return (path:gsub("%%", "/"):gsub("%z", "%%"):gsub("%.swp$", ""))
end

---@return string[] paths of leftover swap files
function M.swap_files(deps)
  local dir = (deps or {}).swap_dir or (vim.fn.stdpath("state") .. "/swap")
  local files = {}
  for _, file in ipairs(list(dir)) do
    if file:match("%.swp$") then
      files[#files + 1] = M.decode_swap_name(file)
    end
  end
  return files
end

---@param ps string output of `ps -axo pid=,ppid=,command=`
---@return { pid: integer, command: string }[]
function M.parse_orphans(ps)
  local found = {}
  for line in ps:gmatch("[^\n]+") do
    local pid, ppid, command = line:match("^%s*(%d+)%s+(%d+)%s+(.-)%s*$")
    if pid and ppid == "1" and command:find("^nvim %-%-embed") then
      found[#found + 1] = { pid = tonumber(pid), command = command }
    end
  end
  return found
end

---@return string[] problems of enabled servers
function M.lsp_problems(deps)
  deps = deps or {}
  local java = require("util.java")
  local problems = {}
  for _, file in ipairs(deps.lsp_files or vim.api.nvim_get_runtime_file("lsp/*.lua", true)) do
    local name = vim.fn.fnamemodify(file, ":t:r")
    local config = vim.lsp.is_enabled(name) and vim.lsp.config[name] or nil
    if config then
      local bin = type(config.cmd) == "table" and config.cmd[1] or nil
      if bin and vim.fn.executable(bin) == 0 then
        problems[#problems + 1] = ("%s: %s is not executable"):format(name, bin)
      end
      local home = vim.tbl_get(config, "cmd_env", "JAVA_HOME")
      if home then
        local major = java.is_jdk(home) and java.major_version(home) or nil
        local want = java.pinned[name]
        if not major then
          problems[#problems + 1] = ("%s: JAVA_HOME is not a JDK: %s"):format(name, home)
        elseif want and want ~= major then
          problems[#problems + 1] = ("%s: JDK %d configured, %d pinned"):format(name, major, want)
        end
      end
    end
  end
  return problems
end

---@param failure string? shown when the check failed
---@param note string? shown when the check passed
local function add(results, name, ok, failure, note)
  local detail
  if ok then
    detail = note
  else
    detail = failure
  end
  results[#results + 1] = { name = name, ok = ok, detail = detail }
end

---@param loaded boolean
---@param check fun(): boolean, string?
---@param idle string
local function guarded(results, name, loaded, check, failure, idle)
  if not loaded then
    return add(results, name, true, nil, idle)
  end
  local ok, note = check()
  add(results, name, ok, failure, note)
end

local function sync_checks()
  local results = {}

  local stale, total = M.stale_parsers()
  if stale == nil then
    add(results, "treesitter parsers match pins", true, nil, "nvim-treesitter is not loaded yet")
  else
    add(
      results,
      "treesitter parsers match pins",
      #stale == 0,
      "stale, run :TSUpdate: " .. table.concat(stale, ", "),
      total .. " parsers"
    )
  end

  local broken, checked = M.broken_queries()
  add(results, "parser queries compile", #broken == 0, table.concat(broken, "\n"), checked .. " parsers")

  local missing = vim.tbl_filter(function(tool)
    return vim.fn.executable(tool) == 0
  end, { "tree-sitter", "cc" })
  add(results, "tree-sitter CLI and C compiler visible", #missing == 0, "not on PATH: " .. table.concat(missing, ", "))

  local swap = M.swap_files()
  add(results, "no leftover swap files", #swap == 0, table.concat(swap, "\n"))

  local errorlog = package.loaded["config.errorlog"]
  local armed = errorlog ~= nil and errorlog.enabled and errorlog.hooked()
  add(results, "error logger armed", armed, "config.errorlog is disabled or lost its hook")

  local layout = require("util.ru_layout")
  add(
    results,
    "Russian layout surfaces",
    vim.o.langmap ~= "" and vim.fn.getcharstr == layout.getcharstr and package.loaded["langmapper"] ~= nil,
    "langmap, the getcharstr wrapper or langmapper is missing"
  )

  local which_key = require("util.which_key_compat")
  guarded(results, "which-key pointer guard armed", package.loaded["which-key.state"] ~= nil, function()
    return which_key.pointer_guard_armed(), "pointer events close the menu"
  end, "which-key getchar wrapper is gone, see docs/RUNBOOK.md", "which-key is not loaded yet")
  guarded(
    results,
    "which-key triggers stay ASCII",
    package.loaded["which-key.triggers"] ~= nil,
    function()
      local ok, count = which_key.triggers_are_ascii()
      return ok, count .. " triggers"
    end,
    "which-key triggers wrapper is gone or a Cyrillic trigger is registered, see docs/RUNBOOK.md",
    "which-key is not loaded yet"
  )
  local langmapper = require("util.langmapper_compat")
  guarded(
    results,
    "langmapper keeps real mappings",
    package.loaded["langmapper.utils"] ~= nil,
    function()
      return langmapper.is_installed() and langmapper.winners_in_place(), #langmapper.translated_wins .. " slots kept"
    end,
    "langmapper wrapper is gone or a translation took a real mapping, see docs/RUNBOOK.md",
    "langmapper is not loaded yet"
  )
  guarded(results, "gr never falls to the builtin", package.loaded["config.keymaps"] ~= nil, function()
    return not vim.tbl_isempty(vim.fn.maparg("gr", "n", false, true)), vim.fn.maparg("gr", "n", false, true).desc
  end, "global gr mapping is missing, see docs/RUNBOOK.md", "config.keymaps is not loaded yet")

  local problems = M.lsp_problems()
  add(results, "LSP servers can start", #problems == 0, table.concat(problems, "\n"))

  local workspace = require("config.lsp_workspace")
  add(
    results,
    "LSP dead-workspace guard armed",
    workspace.armed(),
    "window/showMessage or vim.lsp.start wrapper is gone, see docs/RUNBOOK.md"
  )
  guarded(results, "lsp_signature ignores dead clients", package.loaded["lsp_signature"] ~= nil, function()
    return workspace.signature_armed(), "dead client errors are ignored"
  end, "lsp_signature ignore_error wrapper is gone, see docs/RUNBOOK.md", "lsp_signature is not loaded yet")

  return results
end

M.checks = sync_checks

---@param callback fun(results: { name: string, ok: boolean, detail: string? }[])
function M.run(callback)
  local results = sync_checks()
  if vim.fn.has("unix") == 0 then
    return callback(results)
  end
  vim.system({ "ps", "-axo", "pid=,ppid=,command=" }, { text = true }, function(out)
    local orphans = M.parse_orphans(out.stdout or "")
    local detail = vim.tbl_map(function(orphan)
      return ("pid %d: %s"):format(orphan.pid, orphan.command)
    end, orphans)
    add(results, "no orphan embedded nvim", #orphans == 0, table.concat(detail, "\n"))
    vim.schedule(function()
      callback(results)
    end)
  end)
end

---@return string[]
function M.format(results)
  local fails, lines = 0, { "ConfigDoctor " .. os.date("%Y-%m-%d %H:%M:%S"), "" }
  for _, result in ipairs(results) do
    if result.ok then
      lines[#lines + 1] = "ok    " .. result.name .. (result.detail and (": " .. result.detail) or "")
    else
      fails = fails + 1
      lines[#lines + 1] = "FAIL  " .. result.name
      for item in (result.detail or ""):gmatch("[^\n]+") do
        lines[#lines + 1] = "        " .. item
      end
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = fails == 0 and "All checks passed." or (fails .. " failed. See docs/RUNBOOK.md.")
  return lines
end

function M.show(results)
  local fails = vim.tbl_count(vim.tbl_filter(function(result)
    return not result.ok
  end, results))
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.format(results))
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  vim.cmd("botright sbuffer " .. buf)
  vim.notify(
    fails == 0 and "all checks passed" or (fails .. " checks failed"),
    fails == 0 and vim.log.levels.INFO or vim.log.levels.ERROR,
    { title = "ConfigDoctor" }
  )
end

return M

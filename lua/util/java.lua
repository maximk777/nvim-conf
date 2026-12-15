-- pinned JDK lookup
local M = {}

-- KLS verified JDK major
M.kls_major = 21

local function default_runner(command)
  local result = vim.system(command, { text = true }):wait()
  return result.code, vim.trim(result.stdout or "")
end

local function default_readfile(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return text
end

local function default_realpath(path)
  return (vim.uv or vim.loop).fs_realpath(path)
end

--- @param home string
--- @return integer?
function M.major_version(home, deps)
  deps = deps or {}
  local text = (deps.readfile or default_readfile)(home .. "/release")
  if not text then
    return nil
  end
  local first, second = text:match('JAVA_VERSION="(%d+)%.(%d+)')
  if first == "1" then
    return tonumber(second)
  end
  return tonumber(first or text:match('JAVA_VERSION="(%d+)'))
end

local function resolve(prefix, deps)
  local java = (deps.realpath or default_realpath)(prefix .. "/bin/java")
  return java and vim.fs.dirname(vim.fs.dirname(java)) or nil
end

local function kegs(major, deps)
  local prefix = deps.homebrew_prefix or vim.env.HOMEBREW_PREFIX or "/opt/homebrew"
  local version = tostring(major)
  return { prefix .. "/opt/openjdk@" .. version, "/usr/local/opt/openjdk@" .. version }
end

local function registry_home(major, deps)
  local registry = deps.registry or "/usr/libexec/java_home"
  if vim.fn.executable(registry) == 0 then
    return nil
  end
  local ok, code, out = pcall((deps.runner or default_runner), { registry, "-v", tostring(major) })
  if ok and code == 0 and vim.trim(out) ~= "" then
    return vim.trim(out)
  end
  return nil
end

local function first_match(prefixes, major, deps)
  deps = deps or {}
  for _, prefix in ipairs(prefixes) do
    local home = resolve(prefix, deps)
    if home and M.major_version(home, deps) == major then
      return home
    end
  end
  return nil
end

--- @param major integer
--- @return string? JDK home
function M.find_home(major, deps)
  deps = deps or {}
  local home = first_match(kegs(major, deps), major, deps)
  if not home then
    local found = registry_home(major, deps)
    home = found and first_match({ found }, major, deps) or nil
  end
  return home
end

--- @param major integer
--- @return { JAVA_HOME: string }?
function M.cmd_env(major, deps)
  local home = M.find_home(major, deps)
  return home and { JAVA_HOME = home } or nil
end

--- @return { [string]: integer }
M.pinned = {}

--- remembers which JDK major a server was configured with
---@param name string
---@param major integer
function M.pin(name, major)
  M.pinned[name] = major
end

--- @param home string
--- @return boolean
function M.is_jdk(home)
  return home ~= nil and (vim.uv or vim.loop).fs_stat(home .. "/bin/java") ~= nil and M.major_version(home) ~= nil
end

return M

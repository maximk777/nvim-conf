local M = {}

local function plural(count, one, many)
  return count == 1 and one or many
end

function M.build(items)
  if #items == 0 then
    error("No Git changes selected")
  end

  local cwd = items[1].cwd
  local tracked, tracked_paths, untracked = {}, {}, {}
  for _, item in ipairs(items) do
    if item.cwd ~= cwd then
      error("Selected changes belong to different repositories")
    end
    if item.status == "??" then
      untracked[#untracked + 1] = item.file
    else
      tracked[#tracked + 1] = item.file
      tracked_paths[#tracked_paths + 1] = item.file
      if item.rename then
        tracked_paths[#tracked_paths + 1] = item.rename
      end
    end
  end

  local commands = {}
  if #tracked > 0 then
    commands[#commands + 1] =
      vim.list_extend({ "git", "restore", "--source=HEAD", "--staged", "--worktree", "--" }, tracked_paths)
  end
  if #untracked > 0 then
    commands[#commands + 1] = vim.list_extend({ "git", "clean", "-fd", "--" }, vim.deepcopy(untracked))
  end

  local parts = {}
  if #tracked > 0 then
    parts[#parts + 1] = ("discard %d %s"):format(#tracked, plural(#tracked, "tracked change", "tracked changes"))
  end
  if #untracked > 0 then
    parts[#parts + 1] = ("delete %d %s"):format(#untracked, plural(#untracked, "untracked path", "untracked paths"))
  end

  return {
    cwd = cwd,
    tracked = tracked,
    untracked = untracked,
    commands = commands,
    message = (table.concat(parts, " and "):gsub("^%l", string.upper)) .. "?",
  }
end

local function default_confirm(message, yes)
  Snacks.picker.util.confirm(message, yes)
end

local function default_runner(command, cwd, done)
  vim.system(command, { cwd = cwd, text = true }, function(result)
    local stderr = result.stderr or ""
    local output = stderr ~= "" and stderr or result.stdout or ""
    done(result.code == 0, vim.trim(output))
  end)
end

function M.run(items, callback, deps)
  deps = deps or {}
  local ok, plan = pcall(M.build, items)
  if not ok then
    callback(false, plan)
    return
  end

  local confirm = deps.confirm or default_confirm
  local runner = deps.runner or default_runner
  confirm(plan.message, function()
    local index = 1
    local function run_next()
      local command = plan.commands[index]
      if not command then
        callback(true)
        return
      end
      runner(command, plan.cwd, function(success, message)
        if not success then
          callback(false, message ~= "" and message or "Git discard failed")
          return
        end
        index = index + 1
        run_next()
      end)
    end
    run_next()
  end)
end

return M

local discard = require("util.git_discard")

describe("git discard plan", function()
  it("separates tracked and untracked paths", function()
    local plan = discard.build({
      { cwd = "/repo", file = "tracked.lua", status = " M" },
      { cwd = "/repo", file = "new.lua", status = "??" },
    })

    assert.same({ "tracked.lua" }, plan.tracked)
    assert.same({ "new.lua" }, plan.untracked)
  end)

  it("builds argument-array commands for all change types", function()
    local plan = discard.build({
      { cwd = "/repo", file = "staged.lua", status = "M " },
      { cwd = "/repo", file = "both.lua", status = "MM" },
      { cwd = "/repo", file = "new-name.lua", rename = "old-name.lua", status = "R " },
      { cwd = "/repo", file = "new dir/new.lua", status = "??" },
    })

    assert.same({
      "git",
      "restore",
      "--source=HEAD",
      "--staged",
      "--worktree",
      "--",
      "staged.lua",
      "both.lua",
      "new-name.lua",
      "old-name.lua",
    }, plan.commands[1])
    assert.same({
      "git",
      "clean",
      "-fd",
      "--",
      "new dir/new.lua",
    }, plan.commands[2])
  end)

  it("describes destructive counts explicitly", function()
    local plan = discard.build({
      { cwd = "/repo", file = "tracked.lua", status = " M" },
      { cwd = "/repo", file = "new.lua", status = "??" },
    })

    assert.equals("Discard 1 tracked change and delete 1 untracked path?", plan.message)
  end)

  it("rejects an empty or mixed-repository selection", function()
    assert.has_error(function()
      discard.build({})
    end, "No Git changes selected")
    assert.has_error(function()
      discard.build({
        { cwd = "/one", file = "a", status = " M" },
        { cwd = "/two", file = "b", status = " M" },
      })
    end, "Selected changes belong to different repositories")
  end)
end)

describe("git discard execution", function()
  local items = {
    { cwd = "/repo", file = "tracked.lua", status = " M" },
    { cwd = "/repo", file = "new.lua", status = "??" },
  }

  it("runs restore before clean", function()
    local seen = {}
    discard.run(items, function(ok)
      assert.is_true(ok)
    end, {
      confirm = function(_, yes)
        yes()
      end,
      runner = function(command, cwd, done)
        seen[#seen + 1] = { command = command, cwd = cwd }
        done(true, "")
      end,
    })

    assert.equals("restore", seen[1].command[2])
    assert.equals("clean", seen[2].command[2])
  end)

  it("stops after the first failed command", function()
    local calls, result = 0, nil
    discard.run(items, function(ok, message)
      result = { ok, message }
    end, {
      confirm = function(_, yes)
        yes()
      end,
      runner = function(_, _, done)
        calls = calls + 1
        done(false, "restore failed")
      end,
    })

    assert.equals(1, calls)
    assert.same({ false, "restore failed" }, result)
  end)

  it("runs nothing when confirmation is cancelled", function()
    local calls = 0
    discard.run(items, function()
      error("callback must not run on cancellation")
    end, {
      confirm = function()
        -- Deliberately do not invoke the yes callback.
      end,
      runner = function()
        calls = calls + 1
      end,
    })
    assert.equals(0, calls)
  end)
end)

describe("git discard integration", function()
  local root

  local function git(...)
    local result = vim.system({ "git", ... }, { cwd = root, text = true }):wait()
    assert.equals(0, result.code, result.stderr)
    return result.stdout
  end

  local function write(path, lines)
    local absolute = root .. "/" .. path
    vim.fn.mkdir(vim.fn.fnamemodify(absolute, ":h"), "p")
    vim.fn.writefile(lines, absolute)
  end

  local function run(items)
    local finished = false
    discard.run(items, function(ok, message)
      assert.is_true(ok, message)
      finished = true
    end, {
      confirm = function(_, yes)
        yes()
      end,
    })
    assert.is_true(
      vim.wait(5000, function()
        return finished
      end),
      "discard operation timed out"
    )
  end

  before_each(function()
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    git("init", "-b", "main")
    git("config", "user.name", "Git Discard Test")
    git("config", "user.email", "git-discard@example.test")
    write(".gitignore", { "ignored.log" })
    write("tracked.lua", { "original tracked" })
    write("tracked file.txt", { "original staged" })
    git("add", ".")
    git("commit", "-m", "initial")
  end)

  after_each(function()
    vim.fn.delete(root, "rf")
  end)

  it("discards all tracked and untracked changes while preserving ignored files", function()
    write("tracked.lua", { "changed tracked" })
    write("tracked file.txt", { "changed staged" })
    git("add", "tracked file.txt")
    write("staged new.txt", { "staged new file" })
    git("add", "staged new.txt")
    write("new dir/new.txt", { "untracked" })
    write("ignored.log", { "ignored" })

    run({
      { cwd = root, file = "tracked.lua", status = " M" },
      { cwd = root, file = "tracked file.txt", status = "M " },
      { cwd = root, file = "staged new.txt", status = "A " },
      { cwd = root, file = "new dir/new.txt", status = "??" },
    })

    assert.same({ "original tracked" }, vim.fn.readfile(root .. "/tracked.lua"))
    assert.same({ "original staged" }, vim.fn.readfile(root .. "/tracked file.txt"))
    assert.equals(0, vim.fn.filereadable(root .. "/staged new.txt"))
    assert.equals(0, vim.fn.filereadable(root .. "/new dir/new.txt"))
    assert.equals(1, vim.fn.filereadable(root .. "/ignored.log"))
    assert.equals("", git("status", "--porcelain"))
  end)

  it("discards only the selected tracked file", function()
    write("tracked.lua", { "changed selected" })
    write("tracked file.txt", { "changed preserved" })

    run({
      { cwd = root, file = "tracked.lua", status = " M" },
    })

    assert.same({ "original tracked" }, vim.fn.readfile(root .. "/tracked.lua"))
    assert.same({ "changed preserved" }, vim.fn.readfile(root .. "/tracked file.txt"))
  end)
end)

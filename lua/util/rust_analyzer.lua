-- lua/util/rust_analyzer.lua — выбор rust-analyzer под тулчейн конкретного проекта.
--
-- ~/.cargo/bin/rust-analyzer — это шим rustup. Если у активного тулчейна нет
-- компоненты rust-analyzer (а её нет ни в minimal-, ни в default-профиле), шим
-- не падает, а молча берёт первый rust-analyzer из PATH — обычно homebrew-овский.
-- Чужой сервер не совпадает с cargo этого тулчейна: `cargo metadata` падает на
-- незнакомом флаге, rust-analyzer откатывается на --no-deps, остаётся без
-- зависимостей и без sysroot — и проект становится весь красный при абсолютно
-- чистом `cargo check`.
--
-- Поэтому путь спрашиваем у `rustup which`: в отличие от шима он возвращает
-- ненулевой код, и промах видно.

local M = {}

local function default_runner(command, cwd)
  local result = vim.system(command, { cwd = cwd, text = true }):wait()
  return result.code, vim.trim(result.stdout or "")
end

local function rustup_which(runner, cwd, toolchain)
  local command = { "rustup", "which" }
  if toolchain then
    command[#command + 1] = "--toolchain"
    command[#command + 1] = toolchain
  end
  command[#command + 1] = "rust-analyzer"

  local ok, code, path = pcall(runner, command, cwd)
  if not ok or code ~= 0 or not path or path == "" then
    return nil
  end
  return path
end

--- Где искать тулчейн: каталог файла важнее :pwd, иначе пин в подпроекте
--- проигрывает тому, откуда запущен nvim.
function M.project_dir(bufname)
  bufname = bufname or vim.api.nvim_buf_get_name(0)
  if bufname ~= "" and vim.uv.fs_stat(bufname) then
    return vim.fs.dirname(bufname)
  end
  return vim.fn.getcwd()
end

--- @return { path: string, source: "toolchain"|"stable"|"path" }|nil
function M.resolve(cwd, deps)
  deps = deps or {}
  local runner = deps.runner or default_runner
  local exepath = deps.exepath or vim.fn.exepath

  local path = rustup_which(runner, cwd)
  if path then
    return { path = path, source = "toolchain" }
  end

  -- stable у rustup есть всегда и он не старее самого свежего stable cargo,
  -- так что рассинхрона «сервер древнее, чем cargo» тут быть не может.
  path = rustup_which(runner, cwd, "stable")
  if path then
    return { path = path, source = "stable" }
  end

  path = exepath("rust-analyzer")
  if path ~= "" then
    return { path = path, source = "path" }
  end
  return nil
end

function M.message(source)
  if source == "stable" then
    return "У тулчейна проекта нет компоненты rust-analyzer — взят stable.\n"
      .. "Совпадающий ставится так:\n    rustup component add rust-analyzer"
  end
  if source == "path" then
    return "rust-analyzer взят из PATH мимо rustup — он может не совпадать с cargo проекта.\n"
      .. "Правильный ставится так:\n    rustup component add rust-analyzer"
  end
  return nil
end

local warned = {}

--- Аргументы запуска сервера для rustaceanvim (server.cmd).
function M.cmd()
  local cwd = M.project_dir()
  local found = M.resolve(cwd)

  if not found then
    vim.notify(
      "rust-analyzer не найден ни в rustup, ни в PATH:\n    rustup component add rust-analyzer",
      vim.log.levels.ERROR,
      { title = "rustaceanvim" }
    )
    return { "rust-analyzer" }
  end

  local message = M.message(found.source)
  if message and not warned[cwd] then
    warned[cwd] = true
    vim.notify(message, vim.log.levels.WARN, { title = "rustaceanvim" })
  end

  local argv = { found.path }
  local ok, internal = pcall(require, "rustaceanvim.config.internal")
  local logfile = ok and vim.tbl_get(internal, "server", "logfile")
  if logfile then
    vim.list_extend(argv, { "--log-file", logfile })
  end
  return argv
end

return M

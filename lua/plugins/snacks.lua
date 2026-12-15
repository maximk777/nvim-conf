-- lua/plugins/snacks.lua — explorer and bigfile config
return {
  {
    "folke/snacks.nvim",
    opts = {
      bigfile = { line_length = 262144 },
      picker = {
        actions = {
          discard_git_changes = function(picker)
            local items = picker:selected({ fallback = true })
            require("util.git_discard").run(items, function(ok, message)
              vim.schedule(function()
                if not ok then
                  Snacks.notify.error(message, { title = "Git Discard" })
                  return
                end
                picker:refresh()
                vim.cmd.checktime()
                Snacks.notify.info("Selected Git changes discarded", { title = "Git Discard" })
              end)
            end)
          end,
          -- Скопировать путь относительно корня проекта (cwd)
          copy_relative_path = function(picker)
            local items = picker:selected({ fallback = true })
            if #items == 0 then
              return
            end
            local paths = vim.tbl_map(function(item)
              return vim.fn.fnamemodify(item.file, ":.")
            end, items)
            vim.fn.setreg("+", table.concat(paths, "\n"), "l")
            Snacks.notify.info("Yanked relative path:\n" .. table.concat(paths, "\n"))
          end,
          -- Скопировать абсолютный путь
          copy_absolute_path = function(picker)
            local items = picker:selected({ fallback = true })
            if #items == 0 then
              return
            end
            local paths = vim.tbl_map(function(item)
              return item.file
            end, items)
            vim.fn.setreg("+", table.concat(paths, "\n"), "l")
            Snacks.notify.info("Yanked absolute path:\n" .. table.concat(paths, "\n"))
          end,
        },
        sources = {
          git_status = {
            win = {
              input = {
                keys = {
                  ["<C-r>"] = { "discard_git_changes", mode = { "n", "i" }, nowait = true },
                },
              },
            },
          },
          explorer = {
            hidden = true,
            ignored = true,
            diagnostics = false,
            win = {
              list = {
                keys = {
                  -- Y — относительный путь (от корня проекта)
                  ["Y"] = "copy_relative_path",
                  -- gy — абсолютный путь
                  ["gy"] = "copy_absolute_path",
                  -- y остаётся дефолтным (explorer_yank → абсолютный путь)
                },
              },
            },
          },
        },
      },
    },
  },
}

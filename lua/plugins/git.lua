-- lua/plugins/git.lua — focused Git workflow plus diffview for detailed comparisons
return {
  {
    "FabijanZulj/blame.nvim",
    cmd = "BlameToggle",
    keys = {
      { "<leader>gb", "<cmd>BlameToggle window<cr>", desc = "Blame File" },
    },
    opts = {
      date_format = "%Y-%m-%d",
      focus_blame = false,
      merge_consecutive = false,
    },
  },
  {
    "folke/snacks.nvim",
    keys = {
      {
        "<leader>gh",
        function()
          Snacks.picker.git_log_file()
        end,
        desc = "File History",
      },
      {
        "<leader>gs",
        function()
          Snacks.picker.git_status()
        end,
        desc = "Git Status",
      },
    },
  },
  {
    "sindrets/diffview.nvim",
    cmd = { "DiffviewOpen", "DiffviewFileHistory", "DiffviewClose" },
    keys = {
      {
        "<leader>gv",
        function()
          vim.cmd("DiffviewOpen -- " .. vim.fn.expand("%"))
        end,
        desc = "Diff Current File",
      },
      { "<leader>gV", "<cmd>DiffviewOpen<cr>", desc = "Diff All Changes" },
      { "<leader>gH", "<cmd>DiffviewFileHistory<cr>", desc = "Branch History" },
    },
    opts = {
      view = {
        merge_tool = {
          layout = "diff3_mixed",
        },
      },
    },
  },
}

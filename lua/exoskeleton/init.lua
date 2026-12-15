local api = vim.api

local function project_directory(buf)
  return vim.b[buf].exoskeleton_cwd or vim.fs.root(buf, ".git") or vim.fn.getcwd()
end

api.nvim_create_user_command("ExoskeletonStatus", function()
  require("exoskeleton.request").status()
end, { desc = "Show Exoskeleton activity and recent outcomes" })

api.nvim_create_user_command("ExoskeletonAsk", function(opts)
  local buf = api.nvim_get_current_buf()
  require("exoskeleton.ask").command(buf, project_directory(buf), opts)
end, { nargs = "*", range = true, desc = "Ask OpenCode about your code" })

vim.keymap.set("n", "<leader>aa", "<cmd>ExoskeletonAsk<CR>", { desc = "Ask Exoskeleton" })
vim.keymap.set("x", "<leader>aa", function()
  local buf = api.nvim_get_current_buf()
  require("exoskeleton.ask").visual(buf, project_directory(buf))
end, { desc = "Ask Exoskeleton about selection" })

api.nvim_create_user_command("ExoskeletonFind", function(opts)
  require("exoskeleton.find")(project_directory(api.nvim_get_current_buf()), opts.args)
end, { nargs = "*", desc = "Find source locations with OpenCode" })

vim.keymap.set("n", "<leader>af", "<cmd>ExoskeletonFind<CR>", { desc = "Find with Exoskeleton" })

api.nvim_create_user_command("ExoskeletonGuide", function(opts)
  local buf = api.nvim_get_current_buf()
  require("exoskeleton.guide").start(buf, project_directory(buf), opts.args)
end, { nargs = "*", desc = "Get a step-by-step guide" })

vim.keymap.set("n", "<leader>ag", "<cmd>ExoskeletonGuide<CR>", { desc = "Start Exoskeleton guide" })
vim.keymap.set("n", "<leader>an", function()
  require("exoskeleton.guide").move(1)
end, { desc = "Next guide step" })
vim.keymap.set("n", "<leader>ap", function()
  require("exoskeleton.guide").move(-1)
end, { desc = "Previous guide step" })
vim.keymap.set("n", "<leader>as", function()
  require("exoskeleton.guide").syntax()
end, { desc = "Show guide syntax example" })
vim.keymap.set("n", "<leader>ad", function()
  require("exoskeleton.guide").dismiss()
end, { desc = "Dismiss Exoskeleton guide" })

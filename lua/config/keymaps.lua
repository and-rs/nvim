local map = require("config.map").set

map("n", "<leader>uc", function()
  local ns = vim.api.nvim_create_namespace("nvim.multicursor")
  vim.api.nvim_buf_clear_namespace(0, ns, 0, -1)
end, "Clear multiple cursors")

map("n", "<leader>uP", function()
  vim.ui.input({ prompt = "Update plugin: " }, function(name)
    if name and name ~= "" then
      vim.cmd.packupdate({ args = { name } })
    end
  end)
end, "Update one plugin")

map({ "n", "x" }, "<leader>us", function()
  vim.treesitter.select("parent", vim.v.count1)
end, "Select parent syntax node")
map("x", "<leader>uS", function()
  vim.treesitter.select("child", vim.v.count1)
end, "Select child syntax node")

map("n", "<leader>R", "<cmd>restart<CR>", "Restart Neovim UI")

-- search visual selection (very nice)
map(
  "v",
  "<leader>/",
  [[y:let@/='\V'.escape(@",'/\\')<CR>]],
  "Search visual selection",
  { silent = true }
)

-- quickfix navigation
map("n", "<leader>q", function()
  require("quicker").toggle()
end, "Toggle quickfix list")
map("n", "]q", "<cmd>cnext<CR>", "Next quickfix item")
map("n", "[q", "<cmd>cprev<CR>", "Prev quickfix item")

-- better up and down
-- map(
--   { "n", "x" },
--   "j",
--   'v:count || mode(1)[0:1] == "no" ? "j" : "gj"',
--   "Move down",
--   { expr = true, silent = true }
-- )
-- map(
--   { "n", "x" },
--   "k",
--   'v:count || mode(1)[0:1] == "no" ? "k" : "gk"',
--   "Move up",
--   { expr = true, silent = true }
-- )

-- move lines up, down, right, left
map("v", "J", ":m '>+1<CR>gv=gv", "Move line down", { silent = true })
map("v", "K", ":m '<-2<CR>gv=gv", "Move line up", { silent = true })
map("v", "<", "<gv<C-o>'<", "Inner indent")
map("v", ">", ">gv<C-o>'<", "Outer indent")

-- idk what this is
map({ "n", "v", "i" }, "<C-l>", "<nop>")

-- terminal 'unbinds'
map({ "c", "i", "t" }, "<C-j>", "<nop>")
map({ "c", "i", "t" }, "<C-k>", "<nop>")

-- terminal remaps
map({ "c", "i", "t" }, "<C-e>", "<End>")
map({ "c", "i" }, "<C-a>", "<Home>")
map("c", "<C-d>", "<Del>")
map("c", "<C-f>", "<Right>")
map("c", "<C-b>", "<Left>")

map("i", "<C-f>", function()
  local line = vim.api.nvim_get_current_line()
  if vim.fn.col(".") <= #line and line:match("^%s*$") then
    return "<End><C-f>"
  end
  return "<C-f>"
end, "Reindent current line", { expr = true })

-- keep cursor centered
map("n", "J", "mzJ`z", "Move current line up")
map("n", "n", "nzzzv", "Next result in search /")
map("n", "N", "Nzzzv", "Previous result in search /")

-- horizontal scrolling
map("n", "H", "4zh", "Scroll left")
map("n", "L", "4zl", "Scroll right")

-- next greatest remap ever : asbjornHaland (yanking and pasting)
map("v", "<leader>y", [["+y]], "Yank to clipboard")
map("n", "<leader>yy", [["+yy]], "Yank line to clipboard")
map("n", "<leader>Y", [["+yg_]], "Yank to end of line to clipboard")
map({ "n", "v", "x" }, "<leader>p", '"+p', "Paste from clipboard")

-- open tabs & windows via picker, not manually
-- it makes it intentional
-- window management
map("n", "<leader>wn", "<C-w>w", "Select next window")
map("n", "<leader>we", "<C-w>=", "Make splits equal size")
map("n", "<leader>wr", "<C-w>r", "Rotate splits")
map("n", "<leader>wh", "<C-w>H", "Send split to the right")
map("n", "<leader>wj", "<C-w>J", "Send split to the botton")
map("n", "<leader>wk", "<C-w>K", "Send split to the top")
map("n", "<leader>wl", "<C-w>L", "Send split to the left")
map("n", "<leader>wx", "<cmd>close<CR>", "Close current split")
map("n", "<leader>wo", "<cmd>on | diffoff<CR>", "Close all other windows")
-- tab management
map("n", "<leader>tx", "<cmd>tabclose<CR>", "Close current tab")
local keys = { "a", "s", "d", "f" }
for i, key in ipairs(keys) do
  map("n", "m" .. key, i .. "gt", "Goto tab #" .. i)
end

local wrap_with_markdown = function(content)
  local path = vim.fn.expand("%:.")
  local filetype = vim.bo.filetype == "typescriptreact" and "jsx" or vim.bo.filetype
  if not content:match("\n$") then
    content = content .. "\n"
  end
  local result = table.concat({ "- ", path, "\n```", filetype, "\n", content, "```" })
  vim.fn.setreg("+", result)
end

map("n", "<leader>mf", function()
  vim.cmd('normal! ggVG"ny')
  local content = vim.fn.getreg("n")
  wrap_with_markdown(content)
  vim.notify("Entire file copied with MD formatting")
end, "Yank file and wrap in md fence")

map("v", "<leader>ms", function()
  vim.cmd('normal! "ny')
  local content = vim.fn.getreg("n")
  wrap_with_markdown(content)
  vim.notify("Selection copied with MD formatting")
end, "Yank selection and wrap in markdown")

map("n", "<leader>ww", function()
  if vim.o.wrap == false then
    vim.o.wrap = true
    vim.notify("Word wrap enabled")
  else
    vim.o.wrap = false
    vim.notify("Word wrap disabled")
  end
end, "Set line wrap")

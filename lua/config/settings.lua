vim.loader.enable()
vim.opt.mouse = ""
vim.g.mapleader = " "
vim.opt.background = "dark"
vim.opt.winborder = "rounded"
vim.opt.guicursor = vim.opt.guicursor + "t:block-blinkon0"

vim.opt.scrolloff = 999
vim.o.scrolloffpad = 999
vim.opt.sidescrolloff = 20

-- no folds in diff
-- vim.o.diffopt = "context:9999"

-- no mode on the cmd line, only shown on lualine
vim.opt.showmode = false

-- wrap
vim.opt.wrap = false
vim.opt.breakat = " "
vim.opt.linebreak = true

vim.opt.signcolumn = "yes"

-- Save undo history
vim.opt.undofile = true

-- always number line
vim.opt.nu = true

-- incremental search
vim.opt.hlsearch = true
vim.opt.incsearch = true

-- term colors
vim.opt.termguicolors = true

-- fast updat
vim.opt.updatetime = 50

-- better indentation
vim.opt.tabstop = 2
vim.opt.softtabstop = 2
vim.opt.shiftwidth = 2
vim.opt.expandtab = true
vim.opt.smartindent = true
vim.opt.autoindent = true

-- Fix markdown indentation settings
vim.g.markdown_recommended_style = 0

-- Enable break indent
vim.opt.breakindent = true

-- Split direction
vim.opt.splitright = true
vim.opt.splitbelow = true

-- indent symbols
-- tab cannot be less than 2
vim.opt.list = true

vim.opt.fillchars = { eob = " " }
vim.opt.listchars = {
  tab = "» ",
  trail = "·",
  nbsp = "␣",
  extends = "…",
  precedes = "…",
  space = " ",
}

-- per project shada
local shada_dir = vim.fn.stdpath("state") .. "/shada/"
vim.fs.mkdir(shada_dir, { parents = true })
local project_id = vim.fs.slug(vim.fn.getcwd(), { maxlen = 40 })
vim.opt.shadafile = shada_dir .. project_id .. ".shada"

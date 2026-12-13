vim.pack.add({ "https://github.com/nvim-lualine/lualine.nvim" })

local state = {}

local function get_state()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local base = vim.fn.fnamemodify(vim.fn.getcwd(), ":p")
  local bufname = vim.api.nvim_buf_get_name(0)
  local buftype = vim.bo.buftype
  local total = vim.api.nvim_buf_line_count(0)
  local key = table.concat({ base, bufname, buftype, cursor[1], cursor[2], total }, "\0")
  if state.key == key then
    return state
  end
  if base ~= "/" then
    base = base:gsub("/+$", "")
  end
  local outside = false
  if bufname ~= "" and buftype == "" then
    local path = vim.fn.fnamemodify(bufname, ":p")
    outside = path ~= base and (base == "/" or path:sub(1, #base + 1) ~= base .. "/")
  end
  state = {
    key = key,
    cwd = vim.fn.fnamemodify(base, ":~"),
    outside = outside,
    row = cursor[1],
    col = vim.fn.charcol("."),
    total = total,
  }
  return state
end

local function location()
  local s = get_state()
  if vim.o.columns > 75 then
    return s.row .. ":" .. s.col
  else
    return ""
  end
end

local function is_outside_cwd()
  return get_state().outside
end

local function cwd()
  return get_state().cwd
end

local function progress()
  local s = get_state()
  if vim.o.columns > 75 then
    if s.row == 1 then
      return "Top"
    elseif s.row == s.total then
      return "Bot"
    else
      return string.format("%2d%%%%", math.floor(s.row / s.total * 100))
    end
  else
    return ""
  end
end

local theme = require("config.theme")

local function get_colors()
  if not theme.sourced then
    return nil
  end
  local p = theme.palette
  return {
    bg = p.black,
    red = p.red,
    blue = p.blue,
    cyan = p.cyan,
    green = p.green,
    orange = p.yellow,
    violet = p.magenta,
  }
end

local function get_theme(colors)
  return {
    normal = {
      a = { fg = colors.cyan, bg = colors.bg },
      b = { fg = colors.cyan, bg = colors.bg },
      c = { fg = colors.cyan, bg = colors.bg },
    },
    insert = {
      a = { fg = colors.green, bg = colors.bg },
      b = { fg = colors.green, bg = colors.bg },
      c = { fg = colors.green, bg = colors.bg },
    },
    visual = {
      a = { fg = colors.violet, bg = colors.bg },
      b = { fg = colors.violet, bg = colors.bg },
      c = { fg = colors.violet, bg = colors.bg },
    },
    replace = {
      a = { fg = colors.blue, bg = colors.bg },
      b = { fg = colors.blue, bg = colors.bg },
      c = { fg = colors.blue, bg = colors.bg },
    },
    terminal = {
      a = { fg = colors.violet, bg = colors.bg },
      b = { fg = colors.violet, bg = colors.bg },
      c = { fg = colors.violet, bg = colors.bg },
    },
  }
end

local function setup_lualine()
  local colors = get_colors()

  require("lualine").setup({
    options = {
      icons_enabled = true,
      globalstatus = true,
      component_separators = { left = " ┃ ", right = " ┃ " },
      section_separators = "",
      theme = colors and get_theme(colors) or "auto",
    },

    inactive_sections = {
      lualine_a = {},
      lualine_b = {},
      lualine_c = {},
      lualine_x = {},
      lualine_y = {},
      lualine_z = {},
    },
    sections = {
      lualine_a = {
        "separator",
        { "mode", padding = { right = 0, left = 2 } },
        cwd,
        {
          function()
            return is_outside_cwd() and "[OUT]" or ""
          end,
          color = colors and { fg = colors.red },
          padding = { left = 1, right = 0 },
          separator = "",
        },
        {
          function()
            return is_outside_cwd() and "/" or ""
          end,
          padding = { left = 0, right = 0 },
          separator = "",
        },
        {
          "filename",
          path = 4,
          new_file_status = true,
          padding = { right = 2 },
          symbols = {
            modified = "*",
            readonly = "×",
            unnamed = "No name",
            newfile = "New file",
          },
        },
      },
      lualine_b = {},
      lualine_c = {},
      lualine_x = {},
      lualine_y = {},
      lualine_z = {
        { location, padding = { left = 2 } },
        progress,
        {
          "diff",
          colored = colors ~= nil,
          diff_color = colors and {
            added = { fg = colors.green },
            modified = { fg = colors.blue },
            removed = { fg = colors.red },
          } or nil,
          separator = "@",
          symbols = { added = "+", modified = "~", removed = "-" },
          padding = { right = 1, left = 1 },
        },
        {
          "branch",
          icon = "",
        },
        {
          "vim.bo.filetype",
          padding = { right = 2, left = 1 },
        },
      },
    },

    extensions = {
      "fzf",
    },
  })

  require("lualine").refresh()
end

setup_lualine()

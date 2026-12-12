local color = require("config.coloring")
local statuscolumn_group = vim.api.nvim_create_augroup("StatusColumn", { clear = true })
local eob_ns = vim.api.nvim_create_namespace("statuscolumn_eob")
vim.opt.cursorline = true

vim.api.nvim_create_autocmd({ "VimEnter", "ColorScheme" }, {
  group = color.augroup,
  pattern = "*",
  callback = function()
    local theme = require("config.theme")
    if not theme.sourced then
      return
    end
    local p = theme.palette
    local cursor_bg = p.black
    color.set("CursorLineSign", {
      bg = cursor_bg,
    })
    color.set("CursorLineNr", {
      fg = p.cyan,
      bg = cursor_bg,
      bold = true,
    })
    color.set("CursorLine", {
      bg = cursor_bg,
    })
    color.set("Folded", {
      fg = p.selection,
      bg = color.adjust_hex(p.selection, 0.7),
    })

    color.set("SignColumn", {
      fg = p.surface2,
      bg = p.black,
    })
    color.set("LineNr", {
      fg = color.adjust_hex(p.surface5, 0.8),
      bg = p.black,
    })
    color.set("Border", {
      fg = p.surface2,
      bg = p.black,
    })
    color.set("EobBar", {
      fg = p.surface2,
      bg = "NONE",
    })
    color.set("EobBarActive", {
      fg = p.cyan,
      bg = "NONE",
    })
  end,
})

local side_border = "🮇"
local bottom_border = "▔"

local function eob_format(width, active)
  return "%#(%#"
    .. (active and "EobBarActive" or "EobBar")
    .. "#"
    .. string.rep(bottom_border, 2 + width + 1)
    .. "%#) "
end

local function formats(width)
  local prefix = "%s%#(%" .. width .. "(%#"
  return {
    width = width,
    -- The number highlight must precede %= so the group's padding shares it.
    normal = prefix .. "LineNr#%=",
    cursor = prefix .. "CursorLineNr#%=",
    normal_end = "%)%#Border#" .. side_border .. "%#) ",
    cursor_end = "%)%#CursorLineNr#" .. side_border .. "%#) ",
    visual_end = "%)%#CursorLineNr#" .. side_border .. "%#)%#Normal# ",
    wrapped = "%#(%#LineNr#%="
      .. string.rep(" ", width - 1)
      .. "↳%#Border#"
      .. side_border
      .. "%#) ",
    eob = eob_format(width, false),
  }
end

local default_formats = formats(4)
local window_formats = {}

local function refresh_eob()
  local cur = vim.api.nvim_get_current_win()
  for win, f in pairs(window_formats) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      local active = win == cur
        and vim.api.nvim_win_get_cursor(win)[1] == vim.api.nvim_buf_line_count(buf)
      local eob = eob_format(f.width, active)
      if eob ~= f.eob then
        f.eob = eob
      end
    end
  end
end

local function number_width(buf)
  return math.max(4, #tostring(vim.api.nvim_buf_line_count(buf)))
end

local function render()
  local f = window_formats[vim.g.statusline_winid] or default_formats
  local virtnum = vim.v.virtnum
  if virtnum < 0 then
    return f.eob
  end
  if virtnum > 0 then
    return f.wrapped
  end
  local number = vim.v.lnum
  if vim.v.relnum == 0 then
    local mode = vim.fn.mode()
    if mode == "v" or mode == "V" or mode == "\22" then
      return f.cursor .. number .. f.visual_end
    end
    return f.cursor .. number .. f.cursor_end
  end
  return f.normal .. number .. f.normal_end
end

_G.StatusColumnRender = render
local statuscolumn_expr = "%!v:lua.StatusColumnRender()"

local function update_eob_bar(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if vim.bo[buf].buftype ~= "" then
    vim.api.nvim_buf_clear_namespace(buf, eob_ns, 0, -1)
    return
  end
  vim.api.nvim_buf_set_extmark(buf, eob_ns, vim.api.nvim_buf_line_count(buf) - 1, 0, {
    id = 1,
    virt_lines = { { { "", "EobBar" } } },
  })
end

local function set_formats(win, buf)
  window_formats[win] = formats(number_width(buf))
  -- Re-setting the option triggers statuscolumn width shrink/grow.
  vim.api.nvim_set_option_value("statuscolumn", statuscolumn_expr, { win = win })
end

local function clear_statuscolumn(win)
  local buf = vim.api.nvim_win_get_buf(win)
  local is_cmdwin = vim.api.nvim_buf_get_name(buf):find("%[Command Line%]$") ~= nil
  vim.api.nvim_set_option_value("number", false, { win = win })
  vim.api.nvim_set_option_value("signcolumn", "no", { win = win })
  if not is_cmdwin then
    vim.api.nvim_set_option_value("statuscolumn", "", { win = win })
  end
  vim.api.nvim_set_option_value("relativenumber", false, { win = win })
  window_formats[win] = nil
end

local function is_edit_window(buf, win)
  if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_win_is_valid(win) then
    return false
  end
  if vim.fn.win_gettype(win) ~= "" then
    return false
  end
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  if vim.wo[win].diff or vim.wo[win].previewwindow then
    return false
  end
  if vim.bo[buf].buftype ~= "" then
    return false
  end
  return true
end

vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "FileType", "WinEnter" }, {
  group = statuscolumn_group,
  callback = function(event)
    local buf = event.buf
    local win = event.win

    if vim.fn.win_gettype(win) == "command" then
      return
    end

    if not is_edit_window(buf, win) then
      clear_statuscolumn(win)
      refresh_eob()
      return
    end

    vim.api.nvim_set_option_value("number", true, { win = win })
    vim.api.nvim_set_option_value("relativenumber", true, { win = win })
    vim.api.nvim_set_option_value("signcolumn", "yes:1", { win = win })
    set_formats(win, buf)
    update_eob_bar(buf)
    refresh_eob()
  end,
})

vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
  group = statuscolumn_group,
  callback = function(event)
    update_eob_bar(event.buf)
    local width = number_width(event.buf)
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local f = window_formats[win]
      if f and f.width ~= width and vim.api.nvim_win_get_buf(win) == event.buf then
        set_formats(win, event.buf)
      end
    end
    refresh_eob()
  end,
})

vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
  group = statuscolumn_group,
  callback = refresh_eob,
})

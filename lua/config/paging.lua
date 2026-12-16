-- Lua counterpart of the fork's 'scrolloffpad' CTRL-D fix.
local api = vim.api
local is_edit_window = require("config.edit_window")
local ctrl_d = vim.keycode("<C-d>")
local scroll_options = { scrolloff = 999, scrolloffpad = 999, sidescrolloff = 20 }

local function half_page_down()
  local count = vim.v.count
  local win = api.nvim_get_current_win()
  if not is_edit_window(api.nvim_get_current_buf(), win) then
    -- A buffer-local mapping is also visible when that buffer is shown in a float.
    vim.cmd.normal({ args = { (count > 0 and tostring(count) or "") .. ctrl_d }, bang = true })
    return
  end

  local height = api.nvim_win_get_height(win)
  if count > 0 then
    vim.wo.scroll = math.min(height, count)
  end

  vim.cmd.normal({ args = { ctrl_d }, bang = true })

  local cursor = api.nvim_win_get_cursor(win)
  local last = api.nvim_buf_line_count(0)
  local so = vim.o.scrolloff
  if so <= 0 or vim.o.scrolloffpad <= 0 or cursor[1] <= last - so then
    return
  end

  if last - cursor[1] == 1 then
    api.nvim_win_set_cursor(win, { last, cursor[2] })
    cursor[1] = last
  end

  vim.fn.winrestview({ topline = math.max(1, cursor[1] - math.floor(height / 2)) })
  api.nvim__redraw({ win = win, valid = false, flush = true })
end

local function update_window(win)
  local buf = api.nvim_win_get_buf(win)
  local enabled = is_edit_window(buf, win)
  local options = vim.wo[win][0]
  for option, setting in pairs(scroll_options) do
    local value = options[option]
    if enabled and value == -1 then
      options[option] = setting
    elseif not enabled and value == setting then
      -- Splits and floats showing the same buffer can inherit these overrides.
      options[option] = -1
    end
  end

  if not enabled then
    return
  end
  for _, mapping in ipairs(api.nvim_buf_get_keymap(buf, "n")) do
    if mapping.lhs == "<C-D>" then
      return
    end
  end
  vim.keymap.set("n", "<C-d>", half_page_down, { buffer = buf, desc = "Half-page down, padded at EOF" })
end

local group = api.nvim_create_augroup("Paging", { clear = true })
api.nvim_create_autocmd({ "WinNew", "WinEnter", "BufWinEnter", "FileType" }, {
  group = group,
  callback = function(event)
    update_window(event.win)
  end,
})
api.nvim_create_autocmd("OptionSet", {
  group = group,
  pattern = { "buftype", "diff", "previewwindow" },
  callback = function(event)
    update_window(event.win)
  end,
})

update_window(api.nvim_get_current_win())

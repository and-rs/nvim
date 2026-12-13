-- Lua counterpart of the fork's 'scrolloffpad' CTRL-D fix.
local ctrl_d = vim.keycode("<C-d>")

local function half_page_down()
  local height = vim.api.nvim_win_get_height(0)
  local count = vim.v.count
  if count > 0 then
    vim.wo.scroll = math.min(height, count)
  end

  vim.cmd("normal! " .. ctrl_d)

  local cursor = vim.api.nvim_win_get_cursor(0)
  local last = vim.api.nvim_buf_line_count(0)
  local so = vim.o.scrolloff
  if so <= 0 or vim.o.scrolloffpad <= 0 or cursor[1] <= last - so then
    return
  end

  if last - cursor[1] == 1 then
    vim.api.nvim_win_set_cursor(0, { last, cursor[2] })
    cursor[1] = last
  end

  vim.fn.winrestview({ topline = math.max(1, cursor[1] - math.floor(height / 2)) })
  vim.api.nvim__redraw({ win = vim.api.nvim_get_current_win(), valid = false, flush = true })
end

vim.keymap.set("n", "<C-d>", half_page_down, { desc = "Half-page down, padded at EOF" })

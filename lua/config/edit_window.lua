local api = vim.api

return function(buf, win)
  return api.nvim_buf_is_valid(buf)
    and api.nvim_win_is_valid(win)
    and vim.fn.win_gettype(win) == ""
    and api.nvim_win_get_config(win).relative == ""
    and not vim.wo[win].diff
    and not vim.wo[win].previewwindow
    and vim.bo[buf].buftype == ""
end

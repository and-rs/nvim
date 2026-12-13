local keys = { "A", "S", "D", "F" }

_G.Tabliner = function()
  local api = vim.api
  local items = {}
  local current = api.nvim_tabpage_get_number(0)
  for i, tabpage in ipairs(api.nvim_list_tabpages()) do
    local bufnr = api.nvim_win_get_buf(api.nvim_tabpage_get_win(tabpage))
    local name = api.nvim_buf_get_name(bufnr)
    if api.nvim_get_option_value("filetype", { buf = bufnr }) == "alpha" then
      name = "Alpha"
    elseif name == "" then
      name = "New"
    else
      name = vim.fs.basename(name)
    end
    local hl = i == current and "%#TabLineSel#" or "%#TabLine#"
    local khl = i == current and "%#TabKeySel#" or "%#TabKey#"
    local key = (keys[i] or tostring(i)):upper()
    table.insert(items, hl .. " " .. khl .. key .. hl .. " " .. name .. " ")
  end
  return table.concat(items) .. "%#Normal#%T"
end

vim.opt.tabline = "%!v:lua.Tabliner()"

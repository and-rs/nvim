local api = vim.api
local is_edit_window = require("config.edit_window")
local symbol_style = require("config.symbol_glyphs")
local method = "textDocument/documentSymbol"
local separator = " › "
local winbar = " %<%{%v:lua.require'config.breadcrumbs'.render()%}"
local paths = {}
local cache = {}

local function literal(text)
  return (vim.fn.strtrans(text):gsub("%%", "%%%%"))
end

local function accent(group, text)
  return "%#(%$Breadcrumb" .. group .. "$" .. text .. "%#)"
end

local function update_window(win)
  local buf = api.nvim_win_get_buf(win)
  local name = api.nvim_buf_get_name(buf)
  local current = vim.wo[win].winbar
  if is_edit_window(buf, win) and name ~= "" and not name:match("^%a[%w+.-]*://") then
    if current ~= "" and current ~= winbar then
      return
    end
    if not paths[buf] then
      local root = vim.fs.root(name, ".git") or vim.fn.getcwd(-1, -1)
      local relative = vim.fs.relpath(root, name) or vim.fn.fnamemodify(name, ":~")
      local parts = vim.split(relative, "/", { plain = true, trimempty = true })
      local stem, extension = parts[#parts]:match("^(.+)(%.[^.]+)$")
      for index, part in ipairs(parts) do
        parts[index] = literal(part)
      end
      if extension then
        parts[#parts] = literal(stem) .. accent("Extension", literal(extension))
      end
      paths[buf] = table.concat(parts, separator)
    end
    if current ~= winbar then
      vim.wo[win].winbar = winbar
    end
  elseif current == winbar then
    vim.wo[win].winbar = ""
  end
end

local function refresh(buf)
  if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  local client = vim.lsp.get_clients({ bufnr = buf, method = method })[1]
  if not client then
    if cache[buf] then
      cache[buf] = nil
      vim.cmd.redrawstatus({ bang = true })
    end
    return
  end
  local entry = {}
  cache[buf] = entry
  local tick = api.nvim_buf_get_changedtick(buf)
  local function on_symbols(err, symbols)
    if cache[buf] ~= entry or api.nvim_buf_get_changedtick(buf) ~= tick then
      return
    end
    entry.symbols = not err and type(symbols) == "table" and symbols or nil
    entry.encoding = client.offset_encoding
    entry.tick = tick
    vim.cmd.redrawstatus({ bang = true })
  end
  client:request(method, { textDocument = { uri = vim.uri_from_bufnr(buf) } }, on_symbols, buf)
end

local function before(row, col, position)
  return row < position.line or (row == position.line and col < position.character)
end

local function render()
  local buf = api.nvim_get_current_buf()
  local path = paths[buf]
  if not path then
    return ""
  end
  local entry = cache[buf]
  if not entry or not entry.symbols or entry.tick ~= api.nvim_buf_get_changedtick(buf) then
    return path
  end
  local cursor = api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1
  local col = vim.str_utfindex(api.nvim_get_current_line(), entry.encoding, cursor[2], false)
  local parts = { path }
  local symbols = entry.symbols
  while symbols do
    local scope
    for _, symbol in ipairs(symbols) do
      local range = symbol.range
      if range and not before(row, col, range.start) and before(row, col, range["end"]) then
        scope = symbol
        break
      end
    end
    if not scope then
      break
    end
    local kind = vim.lsp.protocol.SymbolKind[scope.kind] or "Unknown"
    local icon = accent(
      symbol_style.highlights[kind] or "Value",
      symbol_style.icons[kind] or symbol_style.icons.Unknown
    )
    parts[#parts + 1] = icon .. " " .. literal(scope.name)
    symbols = scope.children
  end
  return table.concat(parts, separator)
end

local group = api.nvim_create_augroup("Breadcrumbs", { clear = true })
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
api.nvim_create_autocmd("BufFilePost", {
  group = group,
  callback = function(event)
    paths[event.buf] = nil
    for _, win in ipairs(vim.fn.win_findbuf(event.buf)) do
      update_window(win)
    end
  end,
})
api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
  group = group,
  callback = function(event)
    if cache[event.buf] then
      cache[event.buf] = nil
      vim.cmd.redrawstatus({ bang = true })
    end
    vim.schedule(function()
      refresh(event.buf)
    end)
  end,
})
api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP" }, {
  group = group,
  callback = function(event)
    local entry = cache[event.buf]
    if not entry or entry.queued then
      return
    end
    entry.queued = true
    vim.defer_fn(function()
      if cache[event.buf] == entry then
        entry.queued = false
        refresh(event.buf)
      end
    end, 200)
  end,
})
api.nvim_create_autocmd("BufUnload", {
  group = group,
  callback = function(event)
    cache[event.buf] = nil
    paths[event.buf] = nil
  end,
})

update_window(api.nvim_get_current_win())

return { render = render }

local api = vim.api
local run_request = require("exoskeleton.request").run
local ui = require("exoskeleton.ui")
local namespace = api.nvim_create_namespace("exoskeleton.guide")
local group = api.nvim_create_augroup("ExoskeletonGuide", { clear = true })
local guides = {}
local step_labels = {
  context = "CONTEXT — NO EDIT",
  edit = "EDIT REQUIRED",
  check = "CHECK — NO EDIT",
}
local M = {}

local function notify(message, level)
  ui.notify("Guide", message, level)
end

local function close_syntax(guide)
  if guide.syntax_win and api.nvim_win_is_valid(guide.syntax_win) then
    api.nvim_win_close(guide.syntax_win, false)
  end
  guide.syntax_win = nil
end

local function clear_mark(anchor)
  if anchor and anchor.mark and api.nvim_buf_is_valid(anchor.buf) then
    api.nvim_buf_del_extmark(anchor.buf, namespace, anchor.mark)
  end
end

local function mark_position(anchor)
  if anchor.mark then
    local position = api.nvim_buf_get_extmark_by_id(anchor.buf, namespace, anchor.mark, {})
    if #position > 0 then
      return position
    end
  end
end

local function dismiss(tab)
  local guide = guides[tab]
  if not guide then
    return
  end
  guides[tab] = nil
  if guide.cancel then
    guide.cancel()
  end
  close_syntax(guide)
  clear_mark(guide.display)
  clear_mark(guide.origin)
  for _, step in ipairs(guide.steps or {}) do
    clear_mark(step.target)
  end
end

function M.dismiss()
  dismiss(api.nvim_get_current_tabpage())
end

api.nvim_create_autocmd("TabClosed", {
  group = group,
  callback = function()
    for tab in pairs(guides) do
      if not api.nvim_tabpage_is_valid(tab) then
        dismiss(tab)
      end
    end
  end,
})

local function attach_targets(guide, cwd)
  local root = vim.uv.fs_realpath(cwd)
  local origin = guide.origin.buf
  local origin_path = api.nvim_buf_is_valid(origin)
    and vim.uv.fs_realpath(api.nvim_buf_get_name(origin))
  for _, step in ipairs(guide.steps) do
    local location = step.location
    if root and location ~= vim.NIL then
      local path = vim.uv.fs_realpath(vim.fs.joinpath(cwd, location.file))
      local stat = path and vim.uv.fs_stat(path)
      if stat and stat.type == "file" and vim.fs.relpath(root, path) then
        local buf = path == origin_path and origin or vim.fn.bufadd(path)
        step.target = { buf = buf, line = location.line }
      end
    end
  end
end

local function anchor_steps(guide, buf)
  for _, step in ipairs(guide.steps) do
    local target = step.target
    if
      target
      and (not buf or target.buf == buf)
      and api.nvim_buf_is_loaded(target.buf)
      and not mark_position(target)
      and target.line <= api.nvim_buf_line_count(target.buf)
    then
      target.mark = api.nvim_buf_set_extmark(target.buf, namespace, target.line - 1, 0, {})
    end
  end
end

local function load_position(guide, target)
  local buf = target.buf
  local loaded = api.nvim_buf_is_valid(buf) and pcall(vim.fn.bufload, buf)
  if not loaded or not api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
    return
  end
  anchor_steps(guide, buf)
  return mark_position(target)
end

local function panel_lines(index, count, text, width, tabstop)
  local border = { "│ ", { "NormalFloat", "FloatBorder" } }
  local background = { "", "NormalFloat" }
  local title = ("▸ Guide %d/%d"):format(index, count)
  local lines = { { border, { title, { "NormalFloat", "Title" } }, background } }
  local border_width = vim.fn.strdisplaywidth(border[1])
  local body_width = math.max(1, width - border_width)

  for _, line in ipairs(vim.split(text, "\n", { plain = true })) do
    local chunks = {}
    local used = 0

    local function finish_row()
      lines[#lines + 1] = { border, { table.concat(chunks), "NormalFloat" }, background }
      chunks = {}
      used = 0
    end

    for gap, word in line:gmatch("([ \t]*)([^ \t]*)") do
      if word == "" then
        break
      end

      local padding = 0
      for char in gap:gmatch(".") do
        local column = border_width + used + padding
        padding = padding + (char == "\t" and tabstop - column % tabstop or 1)
      end

      local word_width = vim.fn.strdisplaywidth(word)
      if used > 0 and used + padding + word_width > body_width then
        finish_row()
        padding = 0
      end
      padding = math.min(padding, math.max(0, body_width - word_width))
      if padding > 0 then
        chunks[#chunks + 1] = (" "):rep(padding)
        used = used + padding
      end

      -- Only split a word when it cannot fit on a row by itself.
      local parts = word_width > body_width and vim.fn.split(word, [[\zs]]) or { word }
      for _, part in ipairs(parts) do
        local cells = vim.fn.strdisplaywidth(part)
        if used > 0 and used + cells > body_width then
          finish_row()
        end
        chunks[#chunks + 1] = part
        used = used + cells
      end
    end
    finish_row()
  end
  return lines
end

local function refresh_panel(guide)
  local display = guide.display
  if not display or not api.nvim_buf_is_loaded(display.buf) then
    return
  end

  -- Virtual lines belong to the buffer. Fit the panel in every split showing it.
  local width = math.huge
  for _, win in ipairs(vim.fn.win_findbuf(display.buf)) do
    width = math.min(width, api.nvim_win_get_width(win))
  end
  if width == math.huge or width == display.width then
    return
  end

  local position = mark_position(display)
  if not position then
    return
  end
  local step = guide.steps[guide.index]
  local text = ("%s: %s\nWhy: %s"):format(step_labels[step.kind], step.action, step.why)
  api.nvim_buf_set_extmark(display.buf, namespace, position[1], position[2], {
    id = display.mark,
    virt_lines = panel_lines(guide.index, #guide.steps, text, width, vim.bo[display.buf].tabstop),
    virt_lines_leftcol = true,
  })
  display.width = width
end

api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "WinResized" }, {
  group = group,
  callback = function()
    for _, guide in pairs(guides) do
      refresh_panel(guide)
    end
  end,
})

local function show_step(guide, index)
  local step = guide.steps[index]
  local win = api.nvim_get_current_win()
  local target = step.target
  local position = target and load_position(guide, target)
  if not position then
    target = guide.origin
    position = load_position(guide, target)
    if position and step.location ~= vim.NIL then
      notify(
        "Step " .. index .. " location unavailable; showing it at the start.",
        vim.log.levels.WARN
      )
    end
  end
  if not position then
    notify("The location for step " .. index .. " is no longer available.", vim.log.levels.WARN)
    return
  end
  local buf = target.buf
  if api.nvim_win_get_buf(win) ~= buf then
    local opened, err = pcall(api.nvim_win_set_buf, win, buf)
    if not opened then
      notify(tostring(err), vim.log.levels.WARN)
      return
    end
  end
  vim.bo[buf].buflisted = true
  local row = math.min(position[1], api.nvim_buf_line_count(buf) - 1)
  close_syntax(guide)
  clear_mark(guide.display)

  guide.display = {
    buf = buf,
    mark = api.nvim_buf_set_extmark(buf, namespace, row, 0, {}),
  }
  guide.index = index
  refresh_panel(guide)
  api.nvim_win_set_cursor(win, { row + 1, 0 })
  vim.cmd.normal({ args = { "zvzz" }, bang = true })
  return true
end

local function current_step()
  local guide = guides[api.nvim_get_current_tabpage()]
  if not guide then
    notify("Start a guide first with <leader>ag.")
  elseif not guide.steps then
    notify("Still preparing your guide.")
  else
    return guide
  end
end

function M.move(offset)
  local guide = current_step()
  if not guide then
    return
  end
  local index = guide.index and guide.index + offset or 1
  if index < 1 then
    notify("You’re on the first step.")
  elseif index > #guide.steps then
    notify("You’re on the last step. Dismiss with <leader>ad.")
  else
    show_step(guide, index)
  end
end

function M.syntax()
  local guide = current_step()
  if not guide then
    return
  end
  if not guide.index then
    notify("Open the first step with <leader>an.")
    return
  end
  local example = guide.steps[guide.index].syntax
  if not example then
    notify("No syntax example for this step.")
    return
  end
  close_syntax(guide)
  local _, win =
    vim.lsp.util.open_floating_preview(vim.split(example, "\n", { plain = true }), "markdown", {
      border = "rounded",
      focus = false,
      focusable = false,
      max_width = 76,
      close_events = { "CursorMoved", "CursorMovedI", "InsertEnter", "BufHidden" },
    })
  guide.syntax_win = win
end

function M.start(buf, cwd, query)
  if vim.bo[buf].buftype ~= "" then
    notify("Open a source buffer to start a guide.")
    return
  end
  local tab = api.nvim_get_current_tabpage()
  local win = api.nvim_get_current_win()
  local cursor = api.nvim_win_get_cursor(win)
  local row = cursor[1]
  local filename = api.nvim_buf_get_name(buf)
  local filetype = vim.bo[buf].filetype

  ui.input("Guide", query, function(goal)
    if not api.nvim_tabpage_is_valid(tab) or not api.nvim_buf_is_loaded(buf) then
      return
    end
    dismiss(tab)
    local line = math.max(0, math.min(row, api.nvim_buf_line_count(buf)) - 1)
    local guide = {
      origin = { buf = buf, mark = api.nvim_buf_set_extmark(buf, namespace, line, 0, {}) },
    }
    guides[tab] = guide

    local prompt = ("Editor file: %s\nEditor line: %d\nFiletype: %s\nGoal: %s"):format(
      filename,
      row,
      filetype,
      goal
    )
    local steps
    local function record(event)
      if event.type == "guide" and not steps then
        local ok, payload = pcall(vim.json.decode, event.output)
        if ok and type(payload) == "table" and vim.islist(payload.steps) and #payload.steps > 0 then
          steps = payload.steps
        end
      end
    end

    guide.cancel = run_request("Guide", cwd, prompt, function(failure)
      guide.cancel = nil
      if guides[tab] ~= guide then
        return
      end
      if failure or not steps then
        dismiss(tab)
        return nil, failure or "OpenCode finished without submitting a guide."
      end
      guide.steps = steps
      attach_targets(guide, cwd)
      anchor_steps(guide)
      if
        api.nvim_get_current_win() == win
        and api.nvim_win_get_buf(win) == buf
        and vim.deep_equal(api.nvim_win_get_cursor(win), cursor)
        and show_step(guide, 1)
      then
        return ("Step 1 of %d is ready."):format(#guide.steps)
      end
      return "Guide ready. Open the first step with <leader>an."
    end, { on_event = record })
  end)
end

return M

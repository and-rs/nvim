local api = vim.api
local run_request = require("exoskeleton.request").run
local ui = require("exoskeleton.ui")
local namespace = api.nvim_create_namespace("exoskeleton.guide")
local guides = {}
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
  group = api.nvim_create_augroup("ExoskeletonGuide", { clear = true }),
  callback = function()
    for tab in pairs(guides) do
      if not api.nvim_tabpage_is_valid(tab) then
        dismiss(tab)
      end
    end
  end,
})

local function parse_steps(events, cwd, origin)
  local parts = {}
  for _, event in ipairs(events) do
    if event.type == "text" then
      parts[#parts + 1] = event.part.text
    end
  end
  local text = vim.trim(table.concat(parts))
  if text == "" then
    return nil, "OpenCode returned no guide text."
  end
  text = text:match("^```[^\n]*\n(.-)\n```$") or text
  local ok, payload = pcall(vim.json.decode, text)
  if not ok then
    return nil, "OpenCode returned invalid guide JSON."
  end
  local steps = type(payload) == "table" and payload.steps
  if not vim.islist(steps) or #steps == 0 or #steps > 6 then
    return nil, "The guide must contain between one and six steps."
  end
  local root = vim.uv.fs_realpath(cwd)
  local origin_path = api.nvim_buf_is_valid(origin.buf)
    and vim.uv.fs_realpath(api.nvim_buf_get_name(origin.buf))
  for index, step in ipairs(steps) do
    if
      type(step) ~= "table"
      or type(step.pseudocode) ~= "string"
      or vim.trim(step.pseudocode) == ""
      or type(step.syntax) ~= "string"
      or vim.trim(step.syntax) == ""
    then
      return nil, ("Guide step %d is missing pseudocode or a syntax example."):format(index)
    end
    local location = step.location
    if location ~= nil and location ~= vim.NIL then
      if
        type(location) ~= "table"
        or type(location.file) ~= "string"
        or location.file == ""
        or location.file:find("%c")
        or location.file:sub(1, 1) == "/"
        or type(location.line) ~= "number"
        or location.line < 1
        or location.line % 1 ~= 0
      then
        return nil,
          ("Guide step %d needs a project-relative file and a positive line number."):format(index)
      end
      local path = vim.uv.fs_realpath(vim.fs.joinpath(cwd, location.file))
      local stat = path and vim.uv.fs_stat(path)
      if not root or not stat or stat.type ~= "file" or not vim.fs.relpath(root, path) then
        return nil, ("Guide step %d does not point to an existing project file."):format(index)
      end
      step.path = path
    end
  end
  for _, step in ipairs(steps) do
    if step.path then
      local buf = step.path == origin_path and origin.buf or vim.fn.bufadd(step.path)
      step.target = { buf = buf, line = step.location.line }
    end
  end
  return steps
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

local function show_step(guide, index)
  local step = guide.steps[index]
  local target = step.target or guide.origin
  local win = api.nvim_get_current_win()
  local position = load_position(guide, target)
  if not position and step.target then
    target = guide.origin
    position = load_position(guide, target)
    if position then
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

  local title = ("▸ Guide %d/%d"):format(index, #guide.steps)
  local lines = { { { title, "Title" } } }
  for _, line in ipairs(vim.split(step.pseudocode, "\n", { plain = true })) do
    lines[#lines + 1] = { { "│ ", "Title" }, { line, "Normal" } }
  end
  guide.display = {
    buf = buf,
    mark = api.nvim_buf_set_extmark(buf, namespace, row, 0, {
      virt_lines = lines,
      virt_lines_leftcol = true,
      virt_lines_overflow = "wrap",
    }),
  }
  guide.index = index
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
  close_syntax(guide)
  local example = guide.steps[guide.index].syntax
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

    local prompt = [[
Coach the user through writing their own code. Give one to six small, ordered
steps, each with short pseudocode in plain language and a tiny separate syntax
example using unrelated names or values. Never write the user's implementation.
Use the editor's language when known; otherwise infer it from the goal.
Read the relevant project files to find where each step belongs. Include the
project-relative file path and one-based line number of an existing source line
near the intended edit. For new files or steps without an existing location, set
location to null to use the starting line. Do not invent files or line numbers.
Return only JSON of the form
{"steps":[{"pseudocode":"…","syntax":"…","location":{"file":"src/example.lua","line":12}}]}.
The syntax string may use Markdown fences with escaped newlines.

]] .. ("Editor file: %s\nEditor line: %d\nFiletype: %s\nGoal: %s"):format(
      filename,
      row,
      filetype,
      goal
    )
    guide.cancel = run_request("Guide", cwd, prompt, function(events, failure)
      guide.cancel = nil
      if guides[tab] ~= guide then
        return
      end
      if events then
        guide.steps, failure = parse_steps(events, cwd, guide.origin)
      end
      if not guide.steps then
        dismiss(tab)
        return nil, failure
      end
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
    end)
  end)
end

return M

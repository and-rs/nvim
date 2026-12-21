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
      or type(step.why) ~= "string"
      or vim.trim(step.why) == ""
      or type(step.action) ~= "string"
      or vim.trim(step.action) == ""
    then
      return nil, ("Guide step %d needs a reason and instructions or a note."):format(index)
    end
    if not step_labels[step.kind] then
      return nil, ("Guide step %d needs a kind: context, edit, or check."):format(index)
    end
    -- An unusable optional example should not prevent showing the hint.
    step.syntax = type(step.syntax) == "string" and vim.trim(step.syntax) or nil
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
  local text = ("%s: %s\nWhy: %s"):format(
    step_labels[step.kind],
    vim.trim(step.action),
    vim.trim(step.why)
  )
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
  if not example or example == "" then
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

    local prompt = [[
Read the relevant code, tests, or docs. Help the user take the first small step
they can do and check themselves. Give one to six steps in the order they can
do them. State what is already done and what is still missing. If you cannot
identify a needed edit from the evidence, give a concrete check instead of a guess.

Each step has a kind, an action, and a why:
- context: State useful background or what the code already does. No task or edit.
- edit: Start with the exact spot, then say what to add, replace, or remove.
  Name the function and quote a short piece of the existing line or block the
  user can find. Say where any new variable goes, what it holds, and where it
  is used. If a value comes from a choice in the code, give the value for each
  relevant case, including the fallback, and explain why it makes sense there.
  Show the exact short fragment for a one-line change when it helps. Say "use
  false here" for a value; say "return false" only to exit the function.
  Keep existing calls and arguments unless the edit requires changing them.
  Give one edit at a time; keep lines together if they must change together.
- check: Name one command or thing to inspect and what result to look for.
  Verify a command against the current task runner or docs before naming it.
  Do not ask for a source edit or claim a result you did not observe.
- why: Give the concrete effect of the step in a short sentence.

Use everyday words and short sentences. Use the names that appear in the code,
and keep those same names across steps. Say "case" instead of "arm," and name
each function instead of referring to "the handlers." Explain what each value
the user must work with holds in that step, even if it is already in the code.
For a number, say what it measures and give its units if known. For true or
false, say what happens or does not happen. Quote identifiers as plain text.
Match this level of detail, using these examples only as style references:
- Instead of "bind the payload," say "In Message(text), text is the message
  string inside Message. Use text here."
- Instead of "return a boolean from each branch," say "In show_file, return true
  if you showed the file. If the file is missing, return false because you did
  not show it. Both paths answer the same question: did you show the file?"

Before sending, check the steps against the code and against one another. Keep
the same names and meanings for values. Introduce a new name before using it.
Make sure no step says to both keep and change the same behavior, and no check
expects behavior the preceding edits do not provide. Say plainly when a change
covers only part of the goal.

Use plain text in action and why. Show the exact name, literal, or operator to
type when the instruction would otherwise be ambiguous. Leave the user to put
the change together. Use the optional syntax field only for a small example of
an unfamiliar language feature separate from the user's solution. Only that
field may use Markdown fences.

Use location to open the existing project-relative file and one-based line
where the user should act or look. Use null when the starting line is a better
fit. Do not invent locations.

Return only JSON: {"steps":[{"kind":"edit","why":"…","action":"…","location":null}]}.
A location, when present, is {"file":"path/to/existing/file","line":12}.
Include "syntax" as a string only when an example helps.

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

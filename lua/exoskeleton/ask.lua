local api = vim.api
local request = require("exoskeleton.request")
local ui = require("exoskeleton.ui")
local conversations = {}

local instructions = [[
Explain when the user asks for an explanation. Search the project when that helps.
When the user wants to jump to source locations, call quickfix-locations with up to
eight relevant locations and a short reason for each. Correct rejected locations and
retry. Send an empty list if there are no matches. For a lookup alone, the tool result
is the answer; do not send a prose recap. If the user also wants an explanation, send
it as text alongside the locations.

]]

local function append(buf, text)
  if not api.nvim_buf_is_loaded(buf) then
    return
  end
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, -1, -1, false, vim.split(text, "\n", { plain = true }))
  vim.bo[buf].modifiable = false
end

local function start_answer(conversation, cwd, tab, question)
  local buf = conversation.buf
  if not buf or not api.nvim_buf_is_valid(buf) then
    buf = api.nvim_create_buf(false, true)
    api.nvim_buf_set_name(buf, "Exoskeleton: " .. cwd)
    vim.bo[buf].filetype = "markdown"
    vim.bo[buf].modifiable = false
    vim.b[buf].exoskeleton_cwd = cwd
    conversation.buf = buf
  elseif not api.nvim_buf_is_loaded(buf) then
    vim.fn.bufload(buf)
  end

  local first_line = api.nvim_buf_line_count(buf) + 1
  append(buf, "## " .. question .. "\n")
  if api.nvim_get_current_tabpage() == tab then
    local win = vim.fn.bufwinid(buf)
    if win == -1 then
      win = api.nvim_open_win(buf, false, { split = "right" })
      vim.wo[win].wrap = true
    end
    api.nvim_win_set_cursor(win, { first_line, 0 })
  end
  return buf
end

local function show_locations(tab, question, entries)
  if #entries == 0 then
    return "No matching locations."
  end
  local status = vim.fn.setqflist({}, " ", {
    nr = "$", title = "Exoskeleton: " .. question, items = entries,
  })
  if status ~= 0 then
    return nil, "Could not create a quickfix list."
  end

  local message = ("Quickfix results: %d."):format(#entries)
  if api.nvim_get_current_tabpage() == tab then
    local win = api.nvim_get_current_win()
    if pcall(vim.cmd.copen) then
      if api.nvim_win_is_valid(win) then
        api.nvim_set_current_win(win)
      end
      return message
    end
  end
  return message .. " Open with :copen."
end

local function run(cwd, tab, question, context)
  if not api.nvim_tabpage_is_valid(tab) then
    return
  end
  local conversation = conversations[cwd]
  if conversation and conversation.running then
    ui.notify("Ask", "Already answering in this project.")
    return
  end
  if not conversation or (conversation.buf and not api.nvim_buf_is_valid(conversation.buf)) then
    conversation = {}
    conversations[cwd] = conversation
  end

  local session = conversation.session
  local answer, entries

  local function record(event)
    if type(event.sessionID) == "string" then
      session = event.sessionID
    end
    if event.type == "text" and api.nvim_tabpage_is_valid(tab) then
      local text = event.part.text
      if answer or vim.trim(text) ~= "" then
        answer = answer or start_answer(conversation, cwd, tab, question)
        append(answer, text)
      end
    elseif event.type == "tool_use" and event.part.tool == "quickfix-locations" then
      local state = event.part.state
      if state.status == "completed" then
        local ok, payload = pcall(vim.json.decode, state.output)
        if ok and type(payload) == "table" and vim.islist(payload.entries) then
          entries = payload.entries
        end
      end
    end
  end

  conversation.running = true
  request.run("Ask", cwd, instructions .. "Question: " .. question .. context, function(_, failure)
    conversation.running = false
    if failure then
      if answer and api.nvim_tabpage_is_valid(tab) then
        append(answer, failure .. "\n")
      end
      return nil, failure
    end
    if not api.nvim_tabpage_is_valid(tab) then
      return "Results discarded because the originating tab was closed."
    end
    if not answer and not entries then
      return nil, "OpenCode returned no answer or validated locations."
    end

    conversation.session = session
    local messages = {}
    if answer and api.nvim_buf_is_loaded(answer) then
      append(answer, "")
      messages[#messages + 1] = vim.fn.bufwinid(answer) == -1
          and ("Answer ready. Open with :sbuffer %d."):format(answer)
        or "Answer ready."
    end
    if entries then
      local message, err = show_locations(tab, question, entries)
      if err then
        return nil, err
      end
      messages[#messages + 1] = message
    end
    return #messages > 0 and table.concat(messages, " ") or "Answer buffer closed."
  end, { session = conversation.session, on_event = record })
end

local function ask(buf, cwd, question, selection)
  local tab = api.nvim_get_current_tabpage()
  local context = {}
  if not vim.b[buf].exoskeleton_cwd then
    local name = api.nvim_buf_get_name(buf)
    local row = api.nvim_win_get_cursor(0)[1]
    if name ~= "" and vim.bo[buf].buftype == "" then
      context[#context + 1] = ("Editor location: %s:%d"):format(name, row)
    end
    if selection then
      context[#context + 1] = "Editor selection (may be unsaved):\n"
        .. table.concat(selection, "\n")
    end
    for _, diagnostic in ipairs(vim.diagnostic.get(buf, { lnum = row - 1 })) do
      context[#context + 1] = "Editor diagnostic: " .. diagnostic.message
    end
  end
  local suffix = #context > 0 and "\n\n" .. table.concat(context, "\n\n") or ""

  ui.input("Ask", question, function(input)
    run(cwd, tab, input, suffix)
  end)
end

local M = {}

function M.command(buf, cwd, opts)
  local selection
  if opts.range > 0 then
    selection = api.nvim_buf_get_lines(buf, opts.line1 - 1, opts.line2, false)
  end
  ask(buf, cwd, opts.args, selection)
end

function M.visual(buf, cwd)
  local selection = vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), {
    type = vim.fn.mode(),
    exclusive = vim.o.selection == "exclusive",
  })
  ask(buf, cwd, "", selection)
end

return M

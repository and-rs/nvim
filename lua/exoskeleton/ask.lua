local api = vim.api
local request = require("exoskeleton.request")
local ui = require("exoskeleton.ui")
local conversations = {}

local function append(buf, text)
  if not api.nvim_buf_is_loaded(buf) then
    return
  end
  local last = api.nvim_buf_line_count(buf)
  local following = {}
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if api.nvim_win_get_cursor(win)[1] == last then
      following[#following + 1] = win
    end
  end
  local empty = last == 1 and api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, empty and 0 or -1, -1, false, vim.split(text, "\n", { plain = true }))
  vim.bo[buf].modifiable = false
  for _, win in ipairs(following) do
    if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
      api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(buf), 0 })
    end
  end
end

local function chat_buffer(cwd, buf, label)
  if buf and api.nvim_buf_is_valid(buf) then
    if not api.nvim_buf_is_loaded(buf) then
      vim.fn.bufload(buf)
    end
    return buf
  end
  buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(buf, "Exoskeleton " .. label .. ": " .. cwd)
  vim.bo[buf].bufhidden = "hide"
  vim.b[buf].exoskeleton_cwd = cwd
  vim.keymap.set("n", "q", vim.cmd.close, { buf = buf, desc = "Hide Exoskeleton chat" })
  return buf
end

local function open_chat(transcript, draft)
  local history_win = vim.fn.bufwinid(transcript)
  local draft_win = vim.fn.bufwinid(draft)
  if history_win ~= -1 and draft_win ~= -1 then
    return draft_win
  end

  if history_win == -1 then
    local split = draft_win == -1 and { split = "right" } or { win = draft_win, split = "above" }
    history_win = api.nvim_open_win(transcript, false, split)
    vim.wo[history_win].winbar = " Exoskeleton Ask"
    api.nvim_win_set_cursor(history_win, { api.nvim_buf_line_count(transcript), 0 })
  end
  if draft_win == -1 then
    draft_win = api.nvim_open_win(draft, false, { win = history_win, split = "below", height = 4 })
    vim.wo[draft_win].winfixheight = true
    vim.wo[draft_win].winbar = " Message · Ctrl-S send · q hide"
  end
  for _, win in ipairs({ history_win, draft_win }) do
    vim.wo[win].wrap = true
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
  end

  api.nvim_create_autocmd("WinClosed", {
    pattern = { tostring(history_win), tostring(draft_win) },
    once = true,
    callback = function(event)
      local history_closed = tonumber(event.match) == history_win
      local remaining = history_closed and draft_win or history_win
      local kept = history_closed and draft or transcript
      local closed = history_closed and transcript or draft
      -- Wait for the close to finish; the panel may already have been reopened.
      vim.schedule(function()
        if not api.nvim_win_is_valid(remaining) or api.nvim_win_get_buf(remaining) ~= kept then
          return
        end
        for _, win in ipairs(api.nvim_tabpage_list_wins(api.nvim_win_get_tabpage(remaining))) do
          if api.nvim_win_get_buf(win) == closed then
            return
          end
        end
        pcall(api.nvim_win_close, remaining, false)
      end)
    end,
  })
  return draft_win
end

local function show_locations(tab, transcript, question, entries)
  if #entries == 0 then
    return "No matching locations."
  end
  local status = vim.fn.setqflist({}, " ", {
    nr = "$",
    title = "Exoskeleton: " .. question:match("^[^\n]+"),
    items = entries,
  })
  if status ~= 0 then
    return nil, "Could not create a quickfix list."
  end

  local message = ("Quickfix results: %d."):format(#entries)
  if api.nvim_get_current_tabpage() == tab and vim.fn.bufwinid(transcript) ~= -1 then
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

local function run(conversation, cwd, question, context)
  local tab = api.nvim_get_current_tabpage()
  local transcript = conversation.transcript
  local session = conversation.session
  local answer, entries

  local function record(event)
    if type(event.sessionID) == "string" then
      session = event.sessionID
    end
    if event.type == "text" and vim.trim(event.part.text) ~= "" then
      answer = true
      append(transcript, event.part.text)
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

  local function finish(_, failure)
    conversation.running = false
    if not failure then
      conversation.session = session
      if not answer and not entries then
        failure = "OpenCode returned no answer or validated locations."
      end
    end

    local message
    if not failure and entries then
      message, failure = show_locations(tab, transcript, question, entries)
    end
    if failure or message then
      append(transcript, (answer and "\n" or "") .. (failure or message))
    end
    append(transcript, "")
    return message or "Answer ready.", failure
  end

  conversation.running = true
  append(transcript, "## You\n\n" .. question .. "\n\n## Exoskeleton\n")
  local prompt = "Question: " .. question .. (context or "")
  request.run("Ask", cwd, prompt, finish, { session = session, on_event = record })
end

local function source_context(buf, selection)
  if vim.b[buf].exoskeleton_cwd then
    return
  end
  local context = {}
  local name = api.nvim_buf_get_name(buf)
  local row = api.nvim_win_get_cursor(0)[1]
  if name ~= "" and vim.bo[buf].buftype == "" then
    context[#context + 1] = ("Editor location: %s:%d"):format(name, row)
  end
  if selection then
    context[#context + 1] = "Editor selection (may be unsaved):\n" .. table.concat(selection, "\n")
  end
  for _, diagnostic in ipairs(vim.diagnostic.get(buf, { lnum = row - 1 })) do
    context[#context + 1] = "Editor diagnostic: " .. diagnostic.message
  end
  return #context > 0 and "\n\n" .. table.concat(context, "\n\n") or nil
end

local function draft_text(buf)
  return vim.trim(table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
end

local function can_send(conversation, question)
  if question == "" then
    return false
  end
  if conversation.running then
    ui.notify("Ask", "Already answering in this project.")
    return false
  end
  return true
end

local function ask(buf, cwd, question, selection)
  local context = source_context(buf, selection)
  local conversation = conversations[cwd] or {}
  conversations[cwd] = conversation
  local transcript = chat_buffer(cwd, conversation.transcript, "Chat")
  if transcript ~= conversation.transcript then
    vim.bo[transcript].filetype = "markdown"
    vim.bo[transcript].modifiable = false
    api.nvim_create_autocmd("BufWinEnter", {
      buffer = transcript,
      callback = function()
        vim.wo[0][0].conceallevel = 2
        vim.wo[0][0].concealcursor = "nc"
        vim.opt_local.winhighlight:append({ ["@markup.raw.markdown_inline"] = "String" })
      end,
    })
    conversation.transcript = transcript
  end

  local previous_draft = conversation.draft
  local draft = chat_buffer(cwd, previous_draft, "Message")
  conversation.draft = draft
  if draft ~= previous_draft then
    conversation.context = nil
    vim.keymap.set({ "n", "i" }, "<C-s>", function()
      local text = draft_text(draft)
      if can_send(conversation, text) then
        local pending_context = conversation.context
        conversation.context = nil
        api.nvim_buf_set_lines(draft, 0, -1, false, { "" })
        run(conversation, cwd, text, pending_context)
      end
    end, { buf = draft, desc = "Send Exoskeleton message" })
  end

  local draft_win = open_chat(transcript, draft)
  question = vim.trim(question)
  if question ~= "" then
    if can_send(conversation, question) then
      run(conversation, cwd, question, context)
    end
  else
    if selection or (not conversation.context and draft_text(draft) == "") then
      conversation.context = context
    end
    api.nvim_set_current_win(draft_win)
    vim.cmd.startinsert()
  end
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

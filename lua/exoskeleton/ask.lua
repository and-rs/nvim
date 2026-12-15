local api = vim.api
local request = require("exoskeleton.request")
local ui = require("exoskeleton.ui")
local conversations = {}

local function append(buf, text)
  if not api.nvim_buf_is_loaded(buf) then
    return
  end
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, -1, -1, false, vim.split(text, "\n", { plain = true }))
  vim.bo[buf].modifiable = false
end

local function run(cwd, question, context)
  local conversation = conversations[cwd]
  if conversation and conversation.running then
    ui.notify("Ask", "Already answering in this project.")
    return
  end
  if not conversation or not api.nvim_buf_is_valid(conversation.buf) then
    local buf = api.nvim_create_buf(false, true)
    api.nvim_buf_set_name(buf, "Exoskeleton: " .. cwd)
    vim.bo[buf].filetype = "markdown"
    vim.bo[buf].modifiable = false
    vim.b[buf].exoskeleton_cwd = cwd
    conversation = { buf = buf }
    conversations[cwd] = conversation
  elseif not api.nvim_buf_is_loaded(conversation.buf) then
    vim.fn.bufload(conversation.buf)
  end

  local buf = conversation.buf
  local first_line = api.nvim_buf_line_count(buf) + 1
  append(buf, "## " .. question .. "\n")
  local win = vim.fn.bufwinid(buf)
  if win == -1 then
    win = api.nvim_open_win(buf, false, { split = "right" })
    vim.wo[win].wrap = true
  end
  api.nvim_win_set_cursor(win, { first_line, 0 })

  local session = conversation.session
  local answered = false

  local function record(event)
    if type(event.sessionID) == "string" then
      session = event.sessionID
    end
    if event.type == "text" then
      append(buf, event.part.text)
      answered = true
    end
  end

  conversation.running = true
  request.run("Ask", cwd, question .. context, function(_, failure)
    conversation.running = false
    if not answered then
      failure = failure or "OpenCode returned no answer."
    end
    if failure then
      append(buf, failure .. "\n")
      return nil, failure
    end
    conversation.session = session
    append(buf, "")
    return "Answer ready."
  end, { session = conversation.session, on_event = record })
end

local function ask(buf, cwd, question, selection)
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
    run(cwd, input, suffix)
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

local ui = require("exoskeleton.ui")
local opencode = require("exoskeleton.opencode")
local active = {}
local latest = {}
local M = {}

local function status_line(state, now)
  local seconds = ((state.finished or now) - state.started) / 1e9
  local cwd = vim.fn.fnamemodify(state.cwd, ":~")
  return ("%s · %s · %.1fs · %s"):format(state.feature, cwd, seconds, state.message)
end

function M.status()
  local now = vim.uv.hrtime()
  local running = {}
  for state in pairs(active) do
    running[#running + 1] = status_line(state, now)
  end
  table.sort(running)
  local lines = { "Exoskeleton — " .. (#running > 0 and "running" or "idle") }
  vim.list_extend(lines, running)
  if next(latest) then
    lines[#lines + 1] = "Last outcomes:"
    local features = vim.tbl_keys(latest)
    table.sort(features)
    for _, feature in ipairs(features) do
      lines[#lines + 1] = status_line(latest[feature], now)
    end
  end
  vim.api.nvim_echo({ { table.concat(lines, "\n") } }, true, {})
end

function M.run(feature, cwd, prompt, done, opts)
  opts = opts or {}
  local state = {
    feature = feature,
    cwd = cwd,
    started = vim.uv.hrtime(),
    message = "Waiting for OpenCode…",
  }
  active[state] = true
  local has_fidget, fidget = pcall(require, "fidget.progress")
  local progress = has_fidget
    and fidget.handle.create({
      title = feature,
      message = state.message,
      lsp_client = { name = "Exoskeleton" },
    })
  if not progress then
    ui.notify(feature, state.message)
  end

  local function report(message)
    if state.message ~= message then
      state.message = message
      if progress then
        progress:report({ message = message })
      end
    end
  end

  local function settle(message, outcome)
    active[state] = nil
    state.finished = vim.uv.hrtime()
    state.message = outcome .. ": " .. message
    latest[feature] = state
    if progress then
      progress:report({
        message = outcome == "Failed" and "Failed — see :ExoskeletonStatus" or message,
      })
      if outcome == "Completed" then
        progress:finish()
      else
        progress:cancel()
      end
    end
    if outcome == "Failed" then
      ui.notify(feature, message, vim.log.levels.ERROR)
    elseif not progress then
      ui.notify(feature, message)
    end
  end

  local text = not opts.on_event and {}
  local failure

  local function deliver(transport_failure, session)
    if not active[state] then
      return
    end
    failure = failure or transport_failure
    local response
    if not failure then
      report("Processing the response…")
      response = text and table.concat(text) or nil
    end
    local ok, message, response_error =
      pcall(done, response, failure, not failure and session or nil)
    if not ok then
      settle("Could not process the response: " .. tostring(message), "Failed")
    elseif failure or response_error then
      settle(failure or response_error, "Failed")
    else
      settle(message or "Done.", "Completed")
    end
  end

  local function record(event)
    if not active[state] then
      return
    end
    if event.type == "step_start" then
      report("OpenCode is working…")
    elseif event.type == "tool_start" then
      local tool = event.tool
      if tool == "read" or tool == "glob" or tool == "grep" then
        report("Reading or searching project files…")
      else
        report("Processing tool results…")
      end
    elseif event.type == "quickfix" then
      report("Processing tool results…")
    elseif event.type == "text" then
      report("Receiving the reply…")
    end
    if opts.on_event then
      local ok, err = pcall(opts.on_event, event)
      if not ok then
        failure = "Could not display the response: " .. tostring(err)
      end
    elseif event.type == "text" then
      text[#text + 1] = event.text
    end
  end

  local cancel =
    opencode.run(cwd, "Mode: " .. feature .. "\n\n" .. prompt, opts.session, record, deliver)
  return function()
    if active[state] then
      settle("Request cancelled.", "Cancelled")
      cancel()
    end
  end
end

return M

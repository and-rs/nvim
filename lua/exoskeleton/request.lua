local ui = require("exoskeleton.ui")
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

local function command(session)
  local command = { "opencode", "run", "--agent", "exoskeleton", "--format", "json", "--archived" }
  if session then
    vim.list_extend(command, { "--session", session })
  end
  return command
end

local function decode(line)
  local ok, event = pcall(vim.json.decode, line)
  if not ok or type(event) ~= "table" then
    return
  end
  local part = event.part
  if event.type == "error" then
    local message = event.error
    if type(message) == "table" then
      message = message.message or (type(message.data) == "table" and message.data.message)
    end
    return nil, type(message) == "string" and message or "OpenCode reported an error."
  elseif event.type == "text" then
    if type(part) ~= "table" or type(part.text) ~= "string" then
      return
    end
  elseif event.type == "tool_use" then
    if type(part) ~= "table" or type(part.state) ~= "table" then
      return
    end
  end
  return event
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

  local events = {}
  local pending = ""
  local failure

  local function deliver()
    local response
    if not failure then
      report("Processing the response…")
      response = events
    end
    local ok, message, response_error = pcall(done, response, failure)
    if not ok then
      settle("Could not process the response: " .. tostring(message), "Failed")
    elseif failure or response_error then
      settle(failure or response_error, "Failed")
    else
      settle(message or "Done.", "Completed")
    end
  end

  local function record(line)
    local event, err = decode(line)
    if err then
      failure = err
    elseif event then
      if event.type == "step_start" then
        report("OpenCode is working…")
      elseif event.type == "tool_use" then
        local tool = event.part.tool
        if tool == "read" or tool == "glob" or tool == "grep" then
          report("Reading or searching project files…")
        else
          report("Processing tool results…")
        end
      elseif event.type == "text" then
        report("Receiving the reply…")
      end
      if opts.on_event then
        local ok, err = pcall(opts.on_event, event)
        if not ok then
          failure = "Could not display the response: " .. tostring(err)
        end
      else
        events[#events + 1] = event
      end
    end
  end

  local function stdout(err, chunk)
    if not active[state] then
      return
    end
    failure = err or failure
    if chunk then
      local lines = vim.split(pending .. chunk, "\n", { plain = true })
      pending = table.remove(lines)
      for _, line in ipairs(lines) do
        record(line)
      end
    end
  end

  local function finish(result)
    if not active[state] then
      return
    end
    if pending ~= "" then
      record(pending)
    end
    if result.code == 124 then
      failure = "OpenCode timed out after 2 minutes."
    elseif not failure and result.code ~= 0 then
      local stderr = vim.trim(result.stderr or "")
      failure = stderr ~= "" and stderr or "OpenCode exited with code " .. result.code .. "."
    end
    deliver()
  end

  local started, process = pcall(vim.system, command(opts.session), {
    cwd = cwd,
    stdin = prompt,
    text = true,
    timeout = 120000,
    stdout = vim.schedule_wrap(stdout),
  }, vim.schedule_wrap(finish))
  if not started then
    failure = "Could not start OpenCode: " .. tostring(process)
    deliver()
    return
  end
  return function()
    if active[state] then
      settle("Request cancelled.", "Cancelled")
      process:close()
    end
  end
end

return M

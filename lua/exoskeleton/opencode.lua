local M = {}
local source = vim.fs.abspath(debug.getinfo(1, "S").source:sub(2))
local profile = vim.fs.joinpath(vim.fs.dirname(source), "opencode")
local tool_events = { ["quickfix-locations"] = "quickfix", ["submit-guide"] = "guide" }

local function lines(callback)
  local pending = ""
  return vim.schedule_wrap(function(err, chunk)
    if err or not chunk then
      return
    end
    local parts = vim.split(pending .. chunk, "\n", { plain = true })
    pending = table.remove(parts)
    for _, line in ipairs(parts) do
      callback(line:gsub("\r$", ""))
    end
  end)
end

function M.run(cwd, prompt, session, record, done)
  local password = vim.base64.encode(assert(vim.uv.random(32)))
  local config_home = vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config")
  local server, stream, url, finished, on_exit
  local result_calls = {}

  local function stop()
    if finished then
      return false
    end
    finished = true
    for _, process in pairs({ server = server, stream = stream }) do
      if not process:is_closing() then
        process:kill("sigterm")
      end
    end
    return true
  end

  local function finish(failure)
    if stop() then
      if on_exit then
        vim.api.nvim_del_autocmd(on_exit)
      end
      done(failure, session)
    end
  end

  local function request(path, method, body, callback, stdout)
    -- Keep the local server password and any unsaved editor text out of argv.
    local config = 'user = "opencode:' .. password .. '"\n'
    if body then
      local payload = vim.json.encode(body):gsub("[\\\"]", "\\%0")
      config = config .. 'header = "Content-Type: application/json"\ndata-binary = "' .. payload .. '"\n'
    end
    local ok, process = pcall(vim.system, {
      "curl", "--disable", "--silent", "--show-error", "--fail-with-body", "--no-buffer",
      "--noproxy", "*", "--request", method, "--config", "-", url .. path,
    }, { cwd = cwd, stdin = config, stdout = stdout, text = true, timeout = 120000 }, vim.schedule_wrap(function(result)
      if finished then
        return
      end
      if result.code ~= 0 then
        local message = vim.trim(result.stdout or "")
        local err = vim.trim(result.stderr or "")
        finish(message ~= "" and message or err ~= "" and err or "Local OpenCode request failed.")
      elseif callback then
        callback(result.stdout)
      end
    end))
    if not ok then
      finish(tostring(process))
      return
    end
    return process
  end

  local function submit()
    local path = "/api/session/" .. session
    -- Require the plugin to be loaded before forwarding editor text.
    request(path .. "/command", "POST", { name = "exoskeleton-request", text = prompt })
  end

  local function connected()
    if session then
      submit()
      return
    end
    request("/api/session", "POST", {
      title = "Exoskeleton",
      permissions = { { action = "execute", resource = "*", effect = "deny" } },
    }, function(body)
      local ok, response = pcall(vim.json.decode, body)
      session = ok and type(response) == "table" and type(response.data) == "table" and response.data.id
      if type(session) ~= "string" or not session:match("^ses[%w_%-]+$") then
        finish("OpenCode did not return a session ID.")
        return
      end
      request("/api/session/" .. session, "PATCH", { archived = true }, submit)
    end)
  end

  local subscribed = false
  local function event_line(line)
    if finished or not vim.startswith(line, "data: ") then
      return
    end
    local ok, event = pcall(vim.json.decode, line:sub(7))
    if not ok or type(event) ~= "table" then
      return
    end
    local data = event.data
    if event.type == "server.connected" and not subscribed then
      subscribed = true
      connected()
      return
    end
    if not data or data.sessionID ~= session then
      return
    end
    if event.type == "session.step.started" then
      record({ type = "step_start" })
    elseif event.type == "session.text.ended" then
      record({ type = "text", text = data.text })
    elseif event.type == "session.tool.input.started" then
      result_calls[data.id] = tool_events[data.name]
      record({ type = "tool_start", tool = data.name })
    elseif event.type == "session.tool.success" and result_calls[data.id] then
      local result_type = result_calls[data.id]
      result_calls[data.id] = nil
      for _, content in ipairs(data.content) do
        if content.type == "text" then
          record({ type = result_type, output = content.text })
        end
      end
    elseif event.type == "session.execution.failed" or event.type == "session.execution.interrupted" then
      finish(data.error and data.error.message or "OpenCode interrupted the request.")
    elseif event.type == "session.execution.succeeded" then
      finish()
    end
  end

  local ok, process = pcall(vim.system, { "opencode", "serve", "--hostname", "127.0.0.1", "--port", "0" }, {
    cwd = cwd,
    env = {
      OPENCODE_CONFIG_DIR = profile,
      OPENCODE_CONFIG_CONTENT = "",
      OPENCODE_DISABLE_PROJECT_CONFIG = "1",
      OPENCODE_DISABLE_CLAUDE_CODE = "1",
      OPENCODE_SERVER_USERNAME = "opencode",
      OPENCODE_SERVER_PASSWORD = password,
      EXOSKELETON_QUICKFIX_PLUGIN = vim.fs.joinpath(config_home, "opencode", "plugins", "quickfix"),
    },
    timeout = 120000,
    stdout = lines(function(line)
      if finished or url then
        return
      end
      url = line:match("^server listening on (http://127%.0%.0%.1:%d+)$")
      if url then
        stream = request("/api/event", "GET", nil, function()
          finish("OpenCode closed the event stream.")
        end, lines(event_line))
      end
    end),
  }, vim.schedule_wrap(function(result)
    local message = vim.trim(result.stderr or "")
    finish(result.code == 124 and "OpenCode timed out after 2 minutes."
      or (message ~= "" and message or "The private OpenCode server stopped."))
  end))
  if ok then
    server = process
    on_exit = vim.api.nvim_create_autocmd("VimLeavePre", { once = true, callback = function() stop() end })
  else
    vim.schedule(function() finish(tostring(process)) end)
  end
  return function() finish("Request cancelled.") end
end

return M

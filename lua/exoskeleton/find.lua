local api = vim.api
local run_request = require("exoskeleton.request").run
local ui = require("exoskeleton.ui")
local active

local function results(events)
  local entries
  for _, event in ipairs(events) do
    if event.type == "tool_use" and event.part.tool == "quickfix-locations" then
      local state = event.part.state
      if state.status == "completed" then
        local decoded, payload = pcall(vim.json.decode, state.output)
        if decoded and type(payload) == "table" and vim.islist(payload.entries) then
          entries = payload.entries
        end
      end
    end
  end
  return entries
end

return function(cwd, query)
  local tab = api.nvim_get_current_tabpage()

  ui.input("Find", query, function(question)
    if not api.nvim_tabpage_is_valid(tab) then
      return
    end

    if active then
      active.cancel()
    end
    local request = {}
    active = request
    local prompt = [[
          Search this project for source locations that answer the query below.
          Call quickfix-locations with up to eight locations, ranked most relevant first,
          and a short one-line reason for each. If there are no matches, call it with an
          empty array. Correct any rejected locations and retry. Finish once accepted.

          Query: ]] .. question

    request.cancel = run_request("Find", cwd, prompt, function(events, failure)
      if request ~= active then
        return
      end
      active = nil
      if not api.nvim_tabpage_is_valid(tab) then
        return "Results discarded because the originating tab was closed."
      end

      local entries = events and results(events)
      if not entries then
        return nil, failure or "OpenCode returned no validated locations."
      end
      if #entries == 0 then
        return "No matching locations."
      end

      local status = vim.fn.setqflist(
        {},
        " ",
        { nr = "$", title = "Exoskeleton Find: " .. question, items = entries }
      )
      if status ~= 0 then
        return nil, "Could not create a quickfix list."
      end

      local message = ("Quickfix results: %d."):format(#entries)
      if api.nvim_get_current_tabpage() == tab then
        local win = api.nvim_get_current_win()
        local opened = pcall(vim.cmd.copen)
        if opened and api.nvim_win_is_valid(win) then
          api.nvim_set_current_win(win)
        end
        if opened then
          return message
        end
      end
      return message .. " Open with :copen."
    end)
  end)
end

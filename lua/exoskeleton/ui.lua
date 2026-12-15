local M = {}

function M.input(feature, query, submit)
  local function confirm(input)
    local text = vim.trim(input or "")
    if text ~= "" then
      submit(text)
    end
  end
  if query == "" then
    vim.ui.input({ prompt = "Exoskeleton " .. feature .. ": " }, confirm)
  else
    confirm(query)
  end
end

function M.notify(feature, message, level)
  vim.notify("Exoskeleton " .. feature .. ": " .. message, level or vim.log.levels.INFO)
end

return M

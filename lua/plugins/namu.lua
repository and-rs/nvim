vim.pack.add({ "https://github.com/bassamsdata/namu.nvim" })

local api = vim.api
local symbols = require("config.symbol_glyphs")
local accents = api.nvim_create_namespace("SymbolPickerAccents")
local document_title = " Symbols "
local workspace_title = " Workspace Symbols "

require("namu").setup({
  global = {
    kindIcons = symbols.icons,
    icon = symbols.icons.Unknown,
    current_highlight = { enabled = false },
  },
  namu_symbols = { title = document_title },
  workspace = { title = workspace_title },
})

-- Namu 0.8 does not expose the file icon or symbol prompt hints as options.
require("namu.core.utils").get_file_icon = function()
  return nil, "Normal"
end

local function highlight_results(buf, items, workspace)
  api.nvim_buf_clear_namespace(buf, accents, 0, -1)
  local lines = api.nvim_buf_get_lines(buf, 0, #items, false)
  for index, line in ipairs(lines) do
    local item = items[index]
    local icon = item.icon
    local start = icon and icon ~= "" and line:find(icon .. " ", 1, true)
    if start then
      local color = item.is_placeholder and "Unknown" or symbols.highlights[item.kind] or "Value"
      api.nvim_buf_set_extmark(buf, accents, index - 1, start - 1, {
        end_col = start - 1 + #icon,
        hl_group = "Breadcrumb" .. color,
        priority = 204,
      })
    end
    if workspace and item.value then
      local filename = vim.fs.basename(item.value.file_path)
      local extension = filename:match("^.+(%.[^.]+)$")
      local finish = line:match("():%d+$")
      if extension and finish then
        api.nvim_buf_set_extmark(buf, accents, index - 1, finish - #extension - 1, {
          end_col = finish - 1,
          hl_group = "BreadcrumbExtension",
          priority = 204,
        })
      end
    end
  end
end

local function picker_border(characters)
  return vim.tbl_map(function(character)
    return { character, "NamuPickerBorder" }
  end, characters)
end

local function picker_window()
  local lines, columns = vim.o.lines, vim.o.columns
  local width = math.max(1, math.min(84, columns - 4))
  local height = math.floor(lines / 2)
  local row = math.max(0, math.floor((lines - height) * 0.25) - 1)
  local results_height = math.max(1, math.min(height - 2, lines - vim.o.cmdheight - row - 3))
  return {
    relative = "editor",
    row = row,
    col = math.floor((columns - width - 2) / 2),
    min_width = width,
    max_width = width,
    min_height = results_height,
    max_height = results_height,
    padding = 1,
    auto_size = true,
    auto_resize = false,
    title_prefix = "> ",
    border = picker_border({ "╭", "─", "╮", "│", "╯", "─", "╰", "│" }),
    -- The prompt uses the rounded top and sides. The results start immediately below it.
    override = {
      row = row + 2,
      border = picker_border({ "├", "─", "┤", "│", "╯", "─", "╰", "│" }),
    },
  }
end

local selecta = require("namu.selecta.selecta")
local pick = selecta.pick
local prompt_text = {
  ["󰿘 "] = "LSP",
  [" "] = "Tree-sitter",
  [" type to search"] = "Type to search",
}
selecta.pick = function(items, opts, resume_state)
  local title = opts and opts.title
  if resume_state and type(title) == "table" then
    title = title[1] and title[1][1]
  end
  local workspace = title == workspace_title
  if title ~= document_title and not workspace then
    return pick(items, opts, resume_state)
  end

  opts.window = vim.tbl_deep_extend("force", opts.window, picker_window())
  if not resume_state then
    local info = opts.initial_prompt_info
    if info then
      info.text = prompt_text[info.text] or info.text
    end
    opts.title = { { title, "NamuPickerBorder" } }
    local render = opts.hooks.on_render
    opts.hooks.on_render = function(buf, results, render_opts)
      render(buf, results, render_opts)
      highlight_results(buf, results, workspace)
    end
    opts.hooks.on_window_create = function(win)
      vim.wo[win].winhighlight = "CursorLine:NamuCurrentItem"
      vim.wo[win].wrap = false
    end
    if workspace then
      opts.loading_indicator = { icon = "ζ", text = "Loading results..." }
      for _, item in ipairs(items) do
        if item.is_placeholder then
          item.icon = "ζ"
        end
      end
    end
  end
  return pick(items, opts, resume_state)
end

vim.keymap.set("n", "<leader>ss", "<cmd>Namu symbols<CR>", { desc = "Document symbols" })
vim.keymap.set("n", "<leader>sS", "<cmd>Namu workspace<CR>", { desc = "Workspace symbols" })

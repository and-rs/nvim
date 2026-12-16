local treesitter = require("plugins.treesitter")

local group = vim.api.nvim_create_augroup("FiletypeIndentation", { clear = true })
local required_triggers = { "o", "O", "!^F" }

local function append_undo(buf, variable, command)
  local undo = vim.b[buf][variable]
  vim.b[buf][variable] = undo and (undo .. " | " .. command) or command
end

vim.api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = { "cpp", "nu", "qmljs", "c3" },
  desc = "Use two-column hard tabs",
  callback = function(event)
    local bo = vim.bo[event.buf]
    bo.expandtab = false
    bo.softtabstop = 0
    bo.tabstop = 2
    bo.shiftwidth = 2
    append_undo(event.buf, "undo_ftplugin", "setlocal expandtab< softtabstop< tabstop< shiftwidth<")
    if event.match == "nu" and vim.b[event.buf].undo_indent then
      -- Nu's indent script resets style options. Run its cleanup before the next ftplugin sets them.
      append_undo(
        event.buf,
        "undo_ftplugin",
        "execute b:undo_indent | unlet! b:undo_indent b:did_indent"
      )
    end
  end,
})

local function has_treesitter_indent(filetype)
  if not treesitter.has_parser(filetype) then
    return false
  end

  local language = vim.treesitter.language.get_lang(filetype)
  local ok, query = pcall(vim.treesitter.query.get, language, "indents")
  return ok and query ~= nil
end

vim.api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = treesitter.filetypes,
  desc = "Enable automatic and on-demand indentation",
  callback = function(event)
    local bo = vim.bo[event.buf]
    if event.match == "qmljs" then
      vim.cmd.runtime("indent/qml.vim")
    end

    local has_native_indent = bo.indentexpr ~= "" or bo.cindent
    local prefer_treesitter = event.match == "rust" or event.match == "c3"
    if (prefer_treesitter or not has_native_indent) and has_treesitter_indent(event.match) then
      bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
      append_undo(event.buf, "undo_indent", "setlocal indentexpr<")
    elseif not has_native_indent then
      if event.match == "c3" then
        bo.cindent = true
        append_undo(event.buf, "undo_indent", "setlocal cindent<")
      else
        bo.indentexpr = "max([0, indent(prevnonblank(v:lnum - 1))])"
        bo.indentkeys = table.concat(required_triggers, ",")
        append_undo(event.buf, "undo_indent", "setlocal indentexpr< indentkeys<")
        return
      end
    end

    local option = bo.indentexpr ~= "" and "indentkeys" or "cinkeys"
    local triggers = vim.split(bo[option], ",", { plain = true, trimempty = true })
    local original_count = #triggers
    for _, trigger in ipairs(required_triggers) do
      if not vim.list_contains(triggers, trigger) then
        triggers[#triggers + 1] = trigger
      end
    end
    if #triggers ~= original_count then
      bo[option] = table.concat(triggers, ",")
      append_undo(event.buf, "undo_indent", "setlocal " .. option .. "<")
    end
  end,
})

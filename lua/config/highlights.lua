local color = require("config.coloring")
local theme = require("config.theme")

---@param specs table<string, vim.api.keyset.highlight>
local function apply_specs(specs)
  for group, spec in pairs(specs) do
    color.set(group, spec)
  end
end

local p = theme.palette

local function apply()
  color.set("LspReferenceTarget", { link = "Visual" })
  color.set("WinBarNC", { link = "WinBar" })

  if not theme.sourced then
    return
  end

  local light = vim.o.background == "light"
  local visual_bg = light and p.surface3 or color.get("Visual").bg

  ---@type table<string, vim.api.keyset.highlight>
  local specs = {
    BreadcrumbExtension = { fg = p.cyan },
    BreadcrumbFunction = { fg = p.blue },
    BreadcrumbMember = { fg = p.cyan },
    BreadcrumbMethod = { fg = p.magenta },
    BreadcrumbScope = { fg = p.green },
    BreadcrumbType = { fg = p.yellow },
    BreadcrumbUnknown = { fg = p.surface5 },
    BreadcrumbValue = { fg = p.red },
    NamuPickerBorder = { fg = p.surface5 },
    NamuCurrentItem = { bg = p.surface2 },
    NamuFilter = { fg = p.blue },
    NamuMatch = { fg = p.cyan },
    DiagnosticUnnecessary = { underline = true },
    DiagnosticUnderlineError = { underline = false, undercurl = true },
    DiagnosticVirtualTextInfo = {
      fg = p.cyan,
      bg = color.adjust_hex(p.cyan, 0.2),
    },
    DiagnosticVirtualTextHint = {
      fg = p.cyan,
      bg = color.adjust_hex(p.cyan, 0.2),
    },
    DiagnosticVirtualTextWarn = {
      fg = p.yellow,
      bg = color.adjust_hex(p.yellow, 0.2),
    },
    DiagnosticVirtualTextError = {
      fg = p.red,
      bg = color.adjust_hex(p.red, 0.2),
    },

    TabKey = {
      fg = p.blue,
      bg = p.surface2,
      underline = true,
    },
    TabLine = {
      fg = p.blue,
      bg = p.surface2,
    },

    TabKeySel = {
      fg = p.surface2,
      bg = p.blue,
      underline = true,
      bold = true,
    },
    TabLineSel = {
      fg = p.surface2,
      bg = p.blue,
      bold = true,
    },

    YaziFloat = { link = "NormalFloat" },
    YaziFloatBorder = { link = "FloatBorder" },

    Substitute = { bg = p.green, fg = p.bg },
    Search = {
      bg = p.blue,
      fg = p.bg,
      underline = true,
    },
    IncSearch = {
      bg = p.magenta,
      fg = p.bg,
      bold = true,
      underline = true,
    },
    MatchParen = {
      bg = p.bg,
      fg = p.fg,
      bold = true,
      underline = true,
    },

    MsgArea = {
      fg = p.cyan,
    },
    Pmenu = {
      fg = p.cyan,
      bg = p.bg,
    },
    PmenuSel = {
      fg = p.cyan,
      bg = p.bg,
      bold = true,
    },
    PmenuMatch = {
      fg = p.cyan,
      bg = p.bg,
      bold = true,
    },

    ["@markup.raw.markdown_inline"] = {
      bg = p.surface2,
    },

    EndOfBuffer = { bg = "" },
    Select = { bg = p.bg },
    YankHighlight = {
      fg = p.surface2,
      bg = color.adjust_hex(p.cyan, 0.8),
    },
    GitsignsCurrentLineBlame = { fg = p.surface4 },

    -- remove to disable transparency
    NormalNC = {
      fg = p.white,
      bg = "",
    },
    NormalFloat = {
      fg = p.white,
      bg = p.surface1,
    },
    NormalSB = {
      fg = p.white,
      bg = "",
    },
    Normal = {
      fg = p.white,
      bg = "",
    },
    -- transparency

    Whitespace = {
      fg = p.surface3,
    },

    Visual = {
      fg = light and p.fg or color.adjust_hex(p.blue, 1.1),
      bg = visual_bg,
      bold = true,
    },
    VisualNonText = {
      fg = p.surface4,
      bg = visual_bg,
    },
  }

  apply_specs(specs)
end

apply()

vim.api.nvim_create_autocmd({ "VimEnter", "ColorScheme" }, {
  group = color.augroup,
  callback = apply,
})

vim.api.nvim_create_autocmd("OptionSet", {
  group = color.augroup,
  pattern = "background",
  callback = apply,
})

vim.api.nvim_create_autocmd({ "TextYankPost", "TextPutPost" }, {
  group = color.augroup,
  callback = function()
    vim.hl.hl_op({
      higroup = theme.sourced and "YankHighlight" or "IncSearch",
    })
  end,
})

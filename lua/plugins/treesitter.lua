vim.pack.add({ "https://github.com/nvim-treesitter/nvim-treesitter" })

vim.treesitter.language.register("bash", "env")
vim.treesitter.language.register("tsx", { "typescriptreact", "javascriptreact" })

vim.filetype.add({
  extension = {
    sh = "bash",
    mdx = "markdown",
    qml = "qmljs",
    jinja = "jinja",
    j2 = "j2",
    azcli = "bash",
    env = "env",
    tmpl = "gotmpl",
  },
  filename = {
    ["dainemo.conf"] = "tmux",
    [".env"] = "env",
    ["project.json"] = "jsonc",
  },
  pattern = {
    ["%.env%.[%w_.-]+"] = "env",
    ["SYSTEM.md"] = "xml",
    ["build.md"] = "xml",
    ["teach.md"] = "xml",
    ["plan.md"] = "xml",
  },
})

vim.treesitter.query.add_directive("inject-tmpl-language!", function(_, _, source, _, metadata)
  if type(source) ~= "number" then
    return
  end
  local filename = vim.api.nvim_buf_get_name(source):gsub("%.tmpl$", "")
  local filetype = vim.filetype.match({ filename = filename, buf = source })
  local language = filetype and vim.treesitter.language.get_lang(filetype)
  if language and language ~= "gotmpl" then
    metadata["injection.language"] = language
  end
end, {})

require("nvim-treesitter").setup({
  install_dir = vim.fn.stdpath("data") .. "/site",
  highlight = {
    enable = true,
  },
})

local parser_languages = {
  "c3",
  "xml",
  "bicep",
  "rust",
  "c",
  "cpp",
  "ocaml",
  "qmljs",
  "json",
  "javascript",
  "typescript",
  "tsx",
  "html",
  "css",
  "svelte",
  "gitignore",
  "query",
  "hurl",
  "markdown",
  "markdown_inline",
  "dockerfile",
  "yaml",
  "toml",
  "kdl",
  "nu",
  "bash",
  "jinja",
  "python",
  "vim",
  "vimdoc",
  "luadoc",
  "proto",
  "nix",
  "lua",
  "zig",
  "go",
  "gotmpl",
}

vim.api.nvim_create_autocmd({ "BufWinEnter", "FileType" }, {
  pattern = { "sql" },
  command = "syntax off",
})

local filetypes = vim.list_extend(vim.deepcopy(parser_languages), {
  "typescriptreact",
  "javascriptreact",
})

local M = {
  filetypes = filetypes,
}

function M.has_parser(filetype)
  local language = vim.treesitter.language.get_lang(filetype)
  if not language then
    return false
  end
  local ok, loaded = pcall(vim.treesitter.language.add, language)
  return ok and loaded == true
end

vim.schedule(function()
  vim.api.nvim_create_autocmd("FileType", {
    pattern = filetypes,
    callback = function(event)
      vim.treesitter.start(event.buf)
    end,
  })
end)

vim.schedule(function()
  require("nvim-treesitter").install(parser_languages)
end)

return M

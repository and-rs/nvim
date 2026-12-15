# Exoskeleton development guide

Target this config's Neovim 0.13. Use the installed `:help` to check API signatures before adopting examples from older plugins or Neovim's development branch.
- Use bob, like `bob run 0.13.0`

## Use native Neovim APIs

- **Processes:** Use `vim.system()` with an argument list and an explicit `cwd`. Use callbacks for streaming; stdout chunks can split lines or contain several records. Don't block the editor with `:wait()` in a command or mapping. See `:help vim.system()`.
- **Async control flow:** For sequential async work, use `vim.async.run()` and `vim.async.await()` or `vim.async.wrap()`. A single callback doesn't need a coroutine. Use `vim.schedule()` or `vim.schedule_wrap()` before touching editor state from a fast callback. See `:help vim.async` and `:help api-fast`.
- **Editor context:** Use `vim.ui.input()` for questions, `vim.fn.getregion()` for visual selections, and `vim.diagnostic.get()` for diagnostics. Capture the originating buffer, cursor, and unsaved selection before starting async work.
- **Display:** Use a scratch buffer for answers, a titled `vim.fn.setqflist()` list for code locations, and namespaced extmarks with `virt_lines` for pseudocode. Keep hints out of the source buffer's text. Before rendering a late result, check that its target is still valid and that the request hasn't been superseded.
- **Lua style:** Use named locals and explicit argument lists. Avoid global `unpack()` and `vim.loop`; use `vim.uv` when libuv is needed. Use `vim.json` for JSON. Don't add compatibility wrappers for older Neovim versions.

## Keep the human writing

OpenCode may explain code, search, return source locations, and supply pseudocode. Neovim decides where to display the results. Use a dedicated read-only OpenCode agent with explicit permissions. Don't add a way to apply model output to source files or buffers.

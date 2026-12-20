--- Environment detection for `ss` blocks.
---
--- Recognised containers:
---   * LaTeX:   \begin{discourse-ss}[mode=bracket] ... \end{discourse-ss}
---              (\begin{ss} ... \end{ss} accepted as a legacy/spec alias)
---   * Markdown: fenced ```ss blocks (options may follow the info string)
---   * Markdown: nested bullet lists ("- ", "* ", "1. ") — stripped by the
---     parser, so no container handling is needed here.
---
--- Pure line-based scanning lives in scan_lines/parse_options/block_at so it
--- can be unit-tested without a running Neovim; resolve() is the thin vim
--- wrapper used by preview/picker code.
---
--- Limitations (by design): no nesting — the first matching closing delimiter
--- closes the block; an unclosed opener runs to end of buffer.

local M = {}

---@class discourse.env.Block
---@field kind "latex"|"markdown"|"buffer" container that produced this block
---@field start_line integer 1-based line of the opening delimiter
---@field end_line integer 1-based line of the closing delimiter (inclusive)
---@field closed boolean false when the opener had no matching close
---@field opts table<string, string|boolean> option flags from the opener
---@field inner string[] lines strictly between the delimiters

--- Parse an options string such as "mode=bracket" or "mode=bracket, foo=bar".
--- Surrounding/embedded square brackets are stripped; bare tokens without
--- `=` become boolean flags.
---@param opts_str string|nil
---@return table<string, string|boolean>
function M.parse_options(opts_str)
  local opts = {}
  if not opts_str or opts_str == "" then
    return opts
  end

  opts_str = opts_str:gsub("%[", ""):gsub("%]", "")
  for token in opts_str:gmatch("[^%s,]+") do
    local key, value = token:match("^([%w_]+)=(.*)$")
    if key then
      opts[key] = value
    else
      opts[token] = true
    end
  end
  return opts
end

--- Scan a list of lines for all ss blocks (LaTeX envs and Markdown fences).
---@param lines string[]
---@return discourse.env.Block[]
function M.scan_lines(lines)
  local blocks = {}
  local n = #lines
  local i = 1

  while i <= n do
    local line = lines[i]
    local rest, kind

    -- LaTeX container: \begin{discourse-ss}, with \begin{ss} as a legacy
    -- alias. Lua patterns have no alternation operator, so the environment
    -- name is captured generically and compared in code.
    local env_name, latex_rest = line:match("^%s*\\begin{([%w%-]+)}(.*)$")
    if env_name and (env_name == "ss" or env_name == "discourse-ss") then
      rest, kind = latex_rest, "latex"
    else
      local fence_rest = line:match("^%s*```ss%s*(.*)$")
      if fence_rest then
        rest, kind = fence_rest, "markdown"
      end
    end

    if rest then
      local close_line
      for j = i + 1, n do
        local closes
        if kind == "latex" then
          local cname = lines[j]:match("^%s*\\end{([%w%-]+)}")
          closes = cname == "ss" or cname == "discourse-ss"
        else
          closes = lines[j]:match("^%s*```%s*$") ~= nil
        end
        if closes then
          close_line = j
          break
        end
      end

      ---@type discourse.env.Block
      local block = {
        kind = kind,
        start_line = i,
        end_line = close_line or n,
        closed = close_line ~= nil,
        opts = M.parse_options(rest),
        inner = {},
      }
      -- Closed blocks exclude the closing delimiter line; unclosed blocks
      -- run to end of buffer, so every line after the opener is inner.
      local inner_last = block.closed and block.end_line - 1 or block.end_line
      for j = block.start_line + 1, inner_last do
        block.inner[#block.inner + 1] = lines[j]
      end
      blocks[#blocks + 1] = block

      i = block.end_line + 1
    else
      i = i + 1
    end
  end

  return blocks
end

--- First block containing `row` (1-based), or nil.
---@param lines string[]
---@param row integer
---@return discourse.env.Block|nil
function M.block_at(lines, row)
  for _, block in ipairs(M.scan_lines(lines)) do
    if row >= block.start_line and row <= block.end_line then
      return block
    end
  end
  return nil
end

--- Synthetic whole-buffer block — the fallback context for `.ss` files and
--- buffers with no enclosing ss block (AGENTS.md: "allow operating on the
--- full buffer" when not inside a block).
---@param lines string[]
---@return discourse.env.Block
function M.whole_buffer(lines)
  local inner = {}
  for idx = 1, #lines do
    inner[#inner + 1] = lines[idx]
  end
  return {
    kind = "buffer",
    start_line = 1,
    end_line = #lines,
    closed = true,
    opts = {},
    inner = inner,
  }
end

--- Resolve the active block for the current editing context.
--- Precedence: block under the cursor > whole-buffer fallback (never nil).
---@param bufnr integer|nil defaults to the current buffer
---@return discourse.env.Block
function M.resolve(bufnr)
  if not bufnr or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  local row = 1
  if bufnr == vim.api.nvim_get_current_buf() then
    row = vim.api.nvim_win_get_cursor(0)[1]
  end

  return M.block_at(lines, row) or M.whole_buffer(lines)
end

return M
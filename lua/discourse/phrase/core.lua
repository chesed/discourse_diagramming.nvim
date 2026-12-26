--- phrase core: line/block operations over plain-text buffers.
---
--- Reuses discourse.util.indent (tab-aware widths); buffer mutations are
--- batched (one nvim_buf_set_lines per operation = one undo entry); indent
--- steps respect shiftwidth / expandtab; punctuation jumps use searchpos with
--- safe no-match handling.

local indent = require("discourse.util.indent")
local config = require("discourse.config")

local M = {}

---@param bufnr integer|nil
---@return integer
local function resolve_buf(bufnr)
  return bufnr or vim.api.nvim_get_current_buf()
end

---@param bufnr integer
---@return integer
local function tabstop(bufnr)
  return vim.bo[resolve_buf(bufnr)].tabstop
end

---@param bufnr integer
---@return integer
local function shift(bufnr)
  local sw = vim.bo[resolve_buf(bufnr)].shiftwidth
  if sw == 0 then
    sw = tabstop(bufnr)
  end
  return math.max(1, sw)
end

--- Leading indent of a line in columns (tabs expanded).
---@param line string
---@param ts integer|nil
---@return integer
function M.indent_width(line, ts)
  return indent.indent_width(line, ts or 8)
end

--- Remove up to `cols` expanded columns of leading whitespace.
---@param line string
---@param cols integer
---@param ts integer
---@return string
local function strip_indent(line, cols, ts)
  local i = 1
  local n = #line
  local col = 0
  while i <= n and col < cols do
    local c = line:sub(i, i)
    if c == " " then
      col = col + 1
      i = i + 1
    elseif c == "\t" then
      col = col - (col % ts) + ts
      i = i + 1
    else
      break
    end
  end
  return line:sub(i)
end

--- Range of the phrase block under the cursor line.
--- Blank lines are absorbed (they never terminate a phrase); a cursor on a
--- blank line anchors to the next non-blank line. Indent widths are
--- tab-aware, so mixed tabs/spaces compare consistently.
---@param bufnr integer|nil
---@param start_line integer
---@return integer start
---@return integer end
function M.get_phrase_range(bufnr, start_line)
  local b = resolve_buf(bufnr)
  local ts = tabstop(b)
  local n = vim.api.nvim_buf_line_count(b)
  local function line_at(i)
    return vim.api.nvim_buf_get_lines(b, i - 1, i, false)[1] or ""
  end

  local anchor = start_line
  if line_at(anchor):match("^%s*$") then
    for i = anchor, n do
      if not line_at(i):match("^%s*$") then
        anchor = i
        break
      end
    end
  end
  local start_indent = M.indent_width(line_at(anchor), ts)
  local end_line = anchor
  local i = anchor + 1
  while i <= n do
    local l = line_at(i)
    if not l:match("^%s*$") then
      if M.indent_width(l, ts) <= start_indent then
        break
      end
      end_line = i
    end
    i = i + 1
  end
  return anchor, end_line
end

--- Indent the phrase block under the cursor by one shiftwidth step.
---@param bufnr integer|nil
---@return boolean ok
function M.indent_phrase(bufnr)
  local b = resolve_buf(bufnr)
  local s, e = M.get_phrase_range(b, vim.api.nvim_win_get_cursor(0)[1])
  local pad = vim.bo[b].expandtab and string.rep(" ", shift(b)) or "\t"
  local lines = vim.api.nvim_buf_get_lines(b, s - 1, e, false)
  for i, l in ipairs(lines) do
    lines[i] = pad .. l
  end
  vim.api.nvim_buf_set_lines(b, s - 1, e, false, lines)
  return true
end

--- Outdent the phrase block under the cursor by up to one step.
---@param bufnr integer|nil
---@return boolean ok
function M.outdent_phrase(bufnr)
  local b = resolve_buf(bufnr)
  local s, e = M.get_phrase_range(b, vim.api.nvim_win_get_cursor(0)[1])
  local step = shift(b)
  local ts = tabstop(b)
  local lines = vim.api.nvim_buf_get_lines(b, s - 1, e, false)
  for i, l in ipairs(lines) do
    lines[i] = strip_indent(l, step, ts)
  end
  vim.api.nvim_buf_set_lines(b, s - 1, e, false, lines)
  return true
end

--- Rotate the phrase block up one line; the preceding line moves below it.
--- The cursor keeps its column.
---@param bufnr integer|nil
---@return boolean ok false when the block is already at the top
function M.move_phrase_up(bufnr)
  local b = resolve_buf(bufnr)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local s, e = M.get_phrase_range(b, cursor[1])
  if s <= 1 then
    return false
  end
  local rows = vim.api.nvim_buf_get_lines(b, s - 2, e, false)
  local block = {}
  for i = 2, #rows do
    block[#block + 1] = rows[i]
  end
  block[#block + 1] = rows[1]
  vim.api.nvim_buf_set_lines(b, s - 2, e, false, block)
  local col = math.min(cursor[2], #(block[1] or ""))
  vim.api.nvim_win_set_cursor(0, { s - 1, col })
  return true
end

--- Rotate the phrase block down one line; the following line moves above it.
--- The cursor keeps its column.
---@param bufnr integer|nil
---@return boolean ok false when the block is already at the bottom
function M.move_phrase_down(bufnr)
  local b = resolve_buf(bufnr)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local s, e = M.get_phrase_range(b, cursor[1])
  local n = vim.api.nvim_buf_line_count(b)
  if e >= n then
    return false
  end
  local rows = vim.api.nvim_buf_get_lines(b, s - 1, e + 1, false)
  local block = {}
  for i = 1, #rows - 1 do
    block[#block + 1] = rows[i]
  end
  table.insert(block, 1, rows[#rows])
  vim.api.nvim_buf_set_lines(b, s - 1, e + 1, false, block)
  local col = math.min(cursor[2], #(block[2] or ""))
  vim.api.nvim_win_set_cursor(0, { s + 1, col })
  return true
end

--- Break the cursor line at the cursor and return to Normal mode.
function M.break_line()
  vim.cmd("normal! i<CR><Esc>")
end

--- Place the cursor on the character after the next punctuation.
---@param bufnr integer|nil
---@return boolean ok false when no punctuation matches
function M.jump_after_next_punct(bufnr)
  resolve_buf(bufnr)
  local pat = (config.get("phrase") or {}).punct or "[.,!?;:]"
  local pos = vim.fn.searchpos(pat, "")
  local r = pos[1]
  if r == 0 then
    return false
  end
  local c = pos[2]
  vim.api.nvim_win_set_cursor(0, { r, c })
  return true
end

--- Place the cursor on the character before the previous punctuation.
---@param bufnr integer|nil
---@return boolean ok false when no punctuation matches
function M.jump_before_prev_punct(bufnr)
  resolve_buf(bufnr)
  local pat = (config.get("phrase") or {}).punct or "[.,!?;:]"
  local pos = vim.fn.searchpos(pat, "b")
  local r = pos[1]
  if r == 0 then
    return false
  end
  local c = pos[2]
  vim.api.nvim_win_set_cursor(0, { r, math.max(0, c - 1) })
  return true
end

--- Join the buffer, optionally strip digits, split on punctuation, trim.
--- Behaviour follows config phrase.clean (strip_digits, split_on).
---@param bufnr integer|nil
---@return integer lines written
function M.clean_and_split(bufnr)
  local b = resolve_buf(bufnr)
  local lines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
  local text = table.concat(lines, " ")
  local clean = (config.get("phrase") or {}).clean or {}
  if clean.strip_digits then
    text = text:gsub("%d+", "")
  end
  local pat = clean.split_on or "[.,!?;:]"
  text = text:gsub("(" .. pat .. ")%s*", "%1\n")
  local out = {}
  for line in text:gmatch("[^\r\n]+") do
    local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed ~= "" then
      out[#out + 1] = trimmed
    end
  end
  vim.api.nvim_buf_set_lines(b, 0, -1, false, out)
  return #out
end

return M
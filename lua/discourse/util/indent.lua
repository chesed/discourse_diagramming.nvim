--- Pure indentation helpers shared across discourse modules.
--- Nothing in this file touches vim.api, so it is unit-testable headlessly.
--- Tab handling follows editor convention: a tab always advances to the next
--- tab-stop column (never zero width).

local M = {}

--- Expand every tab character to spaces, column-aware.
--- Intended for source lines / whitespace; each byte counts as one column,
--- which is exact for ASCII whitespace (the only thing we measure).
---@param text string
---@param tabstop integer|nil columns per tab (default 8)
---@return string
function M.expand_tabs(text, tabstop)
  tabstop = math.max(1, tabstop or 8)
  if not text:find("\t", 1, true) then
    return text
  end

  local parts = {}
  local col = 0
  local i = 1
  local n = #text
  while i <= n do
    local b = text:sub(i, i)
    if b == "\t" then
      local stop = col - (col % tabstop) + tabstop
      parts[#parts + 1] = string.rep(" ", stop - col)
      col = stop
    else
      parts[#parts + 1] = b
      col = col + 1
    end
    i = i + 1
  end
  return table.concat(parts)
end

--- Width of a line's leading whitespace, in columns (tabs expanded).
---@param line string
---@param tabstop integer|nil (default 8)
---@return integer
function M.indent_width(line, tabstop)
  return #(M.expand_tabs(line:match("^%s*") or "", tabstop))
end

--- Line content with all leading whitespace stripped.
---@param line string
---@return string
function M.content(line)
  return line:gsub("^%s+", "")
end

--- Minimal indent stack for parsers tracking open blocks.
--- Stack items must be tables carrying a numeric `level` field.
---@alias discourse.IndentStack table[]

---@return discourse.IndentStack
function M.new_stack()
  return {}
end

---@param stack discourse.IndentStack
---@param item {level: integer}
function M.push(stack, item)
  stack[#stack + 1] = item
end

---@param stack discourse.IndentStack
---@return {level: integer}|nil
function M.pop(stack)
  return table.remove(stack)
end

---@param stack discourse.IndentStack
---@return {level: integer}|nil
function M.peek(stack)
  return stack[#stack]
end

--- Pop entries until the top item's level is strictly less than `level`.
---@param stack discourse.IndentStack
---@param level integer
function M.pop_to_level(stack, level)
  while #stack > 0 and stack[#stack].level >= level do
    table.remove(stack)
  end
end

---@param stack discourse.IndentStack
---@return integer
function M.depth(stack)
  return #stack
end

return M
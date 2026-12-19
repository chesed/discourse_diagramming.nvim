local M = {}

---@class Node
---@field text string
---@field label string|nil
---@field level number
---@field line_index number
---@field children Node[]

---Parses lines of text into a tree structure
---@param lines string[]
---@return Node[]
function M.parse(lines)
  local nodes = {}
  local stack = {}
  local root_nodes = {}

  for i, line in ipairs(lines) do
    if line:match("^%s*$") then
      goto continue
    end

    local indent = line:match("^%s*") or ""
    local level = #indent
    local content = line:gsub("^%s*", "")
    
    local label, text = content:match("^%[(.-)%]%s*(.*)$")
    if not label then
      text = content
    end

    ---@type Node
    local node = {
      text = text or "",
      label = label,
      level = level,
      line_index = i,
      children = {}
    }

    -- Find parent in stack
    while #stack > 0 and stack[#stack].level >= level do
      table.remove(stack)
    end

    if #stack == 0 then
      table.insert(root_nodes, node)
    else
      table.insert(stack[#stack].children, node)
    end

    table.insert(stack, node)

    ::continue::
  end

  return root_nodes
end

return M

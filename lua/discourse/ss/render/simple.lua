--- Mode 1: Simple SS diagram — single-column right-indented tree.
---
--- Line format: <tree_connectors>[<Relation>] <Proposition Text>
--- (untagged lines render without brackets). Proposition IDs are NOT shown
--- in this mode per spec §2 Mode 1.

local shared = require("discourse.ss.render.shared")

local M = {}

--- Unicode tree lines, one per non-blank source line (source order).
---@param res discourse.ss.ParseResult
---@param opts table|nil reserved (see render_latex for { monofont })
---@return string[]
function M.render_unicode(res, opts)
  local entries = shared.prefixes(res)
  local lines = {}
  for i = 1, #entries do
    local node = entries[i].node
    local content
    if node.tag then
      content = node.text ~= ""
          and ("[%s] %s"):format(node.tag, node.text)
          or ("[%s]"):format(node.tag)
    else
      content = node.text
    end
    lines[i] = entries[i].prefix .. content
  end
  return lines
end

--- Full LuaLaTeX document of the Unicode tree: the grid wrapped verbatim
--- (monospace alignment; no TeX column logic).
---@param res discourse.ss.ParseResult
---@param opts table|nil { monofont = string }
---@return string
function M.render_latex(res, opts)
  return shared.latex_verbatim(M.render_unicode(res), opts)
end

return M
--- Shared helpers for the ss renderers.
---
--- Tree-connector prefixes (the ├─ / │ / └─ grammar) are presentation, not
--- parsing, so they live here rather than in the parser. Both the simple and
--- dual renderers consume M.prefixes().

local M = {}

M.MONOFONT = "DejaVu Sans Mono"

--- Compute the connector prefix for every node, in source order.
---
--- Connector rules (standard tree convention):
---   - Roots get no connector.
---   - A node that is the last child of its parent gets "└─ "; otherwise
---     "├─ ".
---   - Continuation segments above a node's own connector: level i shows
---     "│  " iff the ancestor at depth i has following siblings (i.e. that
---     branch continues), else three spaces. Roots never draw continuation
---     bars (matching the `tree` command's behavior).
---
--- Note: the spec's Mode-1 example draws "├─" for every line, but PLANS.md
--- and standard convention use "└─" for last children; we follow PLANS.
---@param res discourse.ss.ParseResult
---@return { node: discourse.ss.Node, depth: integer, prefix: string }[]
function M.prefixes(res)
  local out = {}

  ---@param node discourse.ss.Node
  ---@param depth integer
  ---@param segs string[] segs[i] = continuation segment for level i (1..depth-1)
  ---@param is_last boolean node is the last child of its parent (false for roots)
  local function walk(node, depth, segs, is_last)
    local own
    if depth == 0 then
      own = ""
    elseif is_last then
      own = "└─ "
    else
      own = "├─ "
    end

    local parts = {}
    for i = 1, depth - 1 do
      parts[#parts + 1] = segs[i]
    end
    out[#out + 1] = { node = node, depth = depth, prefix = table.concat(parts) .. own }

    if #node.children > 0 then
      local child_segs = {}
      for i = 1, depth - 1 do
        child_segs[i] = segs[i]
      end
      if depth >= 1 then
        child_segs[depth] = is_last and "   " or "│  "
      end
      for idx, child in ipairs(node.children) do
        walk(child, depth + 1, child_segs, idx == #node.children)
      end
    end
  end

  for _, root in ipairs(res.roots) do
    walk(root, 0, {}, false)
  end
  return out
end

--- Minimal LaTeX preamble for the Unicode-glyph renderers: a monospace font
--- that actually contains the box-drawing glyphs is required for alignment.
---@param opts table|nil { monofont = string }
---@param extra_packages string[] additional \usepackage lines
---@return string
function M.latex_preamble(opts, extra_packages)
  opts = opts or {}
  local monofont = opts.monofont or M.MONOFONT
  local lines = {
    "\\documentclass{article}",
    "\\usepackage{fontspec}",
    ("\\setmonofont{%s}"):format(monofont),
    "\\usepackage[margin=0.75in]{geometry}",
  }
  for _, pkg in ipairs(extra_packages or {}) do
    lines[#lines + 1] = pkg
  end
  return table.concat(lines, "\n")
end

--- Full LuaLaTeX document wrapping a pre-aligned Unicode grid in a monospace
--- verbatim environment. Alignment is guaranteed by the mono font, never by
--- TeX column machinery: LaTeX is the output container, not the layout
--- engine (approved 2026-12-19 pipeline swap).
---@param grid string[] renderer output lines
---@param opts table|nil { monofont = string }
---@return string
function M.latex_verbatim(grid, opts)
  return table.concat({
    M.latex_preamble(opts),
    "\\begin{document}",
    "\\pagestyle{empty}",
    "\\begin{verbatim}",
    table.concat(grid, "\n"),
    "\\end{verbatim}",
    "\\end{document}",
  }, "\n") .. "\n"
end

return M
--- Shared helpers for the ss renderers.
---
--- Tree-connector prefixes (the ├─ / │ / └─ grammar) are presentation, not
--- parsing, so they live here rather than in the parser. Both the simple and
--- dual renderers consume M.prefixes().

local M = {}

M.MONOFONT = "DejaVu Sans Mono"

--- Compute the connector prefix for every node, in source order.
---
--- Indent policy (user-approved 2026-12-20): the DSL's indentation is input
--- and must be reflected — a line indented in the source is indented in the
--- output, roots included (no flattening to column 0). The rendered leading
--- whitespace therefore mirrors each line's own source indent column; the
--- structural size is whatever the author wrote (size is preference, presence
--- is not).
---
--- Connector rules on top of that:
---   - A root that opens a group (has children) gets a "┌─ " opener at its
---     own indent column; a root without children gets no glyph.
---   - A node that is the last child of its parent gets "└─ " at its own
---     indent column; otherwise "├─ ".
---   - Continuation: an ancestor's indent column shows "│" on descendant rows
---     iff that ancestor has following siblings (its branch continues), else
---     a space. Roots draw continuation bars like any other node.
---
--- Note: the spec's Mode-1 example draws "├─" for every line, but PLANS.md
--- and standard convention use "└─" for last children; we follow PLANS.
---@param res discourse.ss.ParseResult
---@return { node: discourse.ss.Node, depth: integer, prefix: string }[]
function M.prefixes(res)
  local out = {}

  --- Leading indent column of a node's own source line (res.lines is
  --- normalized: tabs expanded, so this is the effective indent).
  local function indent_of(node)
    local line = res.lines and res.lines[node.line_index] or ""
    return #line:match("^ *")
  end

  ---@param node discourse.ss.Node
  ---@param depth integer
  ---@param anc_col integer[] anc_col[d] = indent column of the ancestor at depth d (1..depth)
  ---@param anc_cont boolean[] anc_cont[d] = true iff the ancestor at depth d has following siblings
  ---@param is_last boolean node is the last child of its parent (last root: true)
  local function walk(node, depth, anc_col, anc_cont, is_last)
    local own_col = indent_of(node)

    -- Leading whitespace: spaces up to the node's own indent column, with a
    -- continuation bar at each continuing ancestor's column.
    local chars = {}
    for col = 0, own_col - 1 do
      local bar = false
      for d = 1, depth do
        if anc_col[d] == col and anc_cont[d] then
          bar = true
          break
        end
      end
      chars[#chars + 1] = bar and "│" or " "
    end

    -- Own connector glyph at the node's own indent column.
    local own
    if depth == 0 then
      own = #node.children > 0 and "┌─ " or ""
    elseif is_last then
      own = "└─ "
    else
      own = "├─ "
    end
    out[#out + 1] = { node = node, depth = depth, prefix = table.concat(chars) .. own }

    if #node.children > 0 then
      local child_col, child_cont = {}, {}
      for d = 1, depth do
        child_col[d] = anc_col[d]
        child_cont[d] = anc_cont[d]
      end
      child_col[depth + 1] = own_col
      child_cont[depth + 1] = not is_last
      for idx, child in ipairs(node.children) do
        walk(child, depth + 1, child_col, child_cont, idx == #node.children)
      end
    end
  end

  local n_roots = #res.roots
  for idx, root in ipairs(res.roots) do
    walk(root, 0, {}, {}, idx == n_roots)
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
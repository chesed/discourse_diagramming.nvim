--- Mode 3: Biblearc-style left-bracketing diagram.
---
--- Layout: unindented linear text (one row per non-blank source line, reading
--- order) with stacked orthogonal brackets in the left margin. Each
--- constituent's bracket occupies one margin column (its depth) and spans the
--- constituent's projective interval: [own line .. last line of its subtree].
--- (The spec phrases this as "first leaf to last leaf"; we include the
--- constituent's own line so every text row shows its full bracket context —
--- for textless grouping nodes the two readings coincide.)
---
--- Glyph vocabulary per margin column, on line L of a constituent spanning
--- [s, e]: "┌" on line s, "│" between, "└" on line e, "─" when s == e
--- (degenerate single-line span). The relation label sits at the bracket
--- stem (the span-start row), in a per-depth fixed-width band, so the text
--- column stays locked across all rows.
---
--- The interval engine (M.spans) is pure and shared by both outputs.

local latex = require("discourse.util.latex")
local shared = require("discourse.ss.render.shared")

local M = {}

---@class discourse.ss.Span
---@field node discourse.ss.Node
---@field start_line integer first source line of the constituent's interval
---@field end_line integer last source line of the constituent's interval

--- Pure interval-span engine: every node's projective interval in source-line
--- coordinates. Pre-order (== source order).
---@param res discourse.ss.ParseResult
---@return discourse.ss.Span[]
function M.spans(res)
  local out = {}

  local function subtree_max_line(node)
    local m = node.line_index
    for _, child in ipairs(node.children) do
      local cm = subtree_max_line(child)
      if cm > m then
        m = cm
      end
    end
    return m
  end

  for _, root in ipairs(res.roots) do
    ---@param node discourse.ss.Node
    local function walk(node)
      out[#out + 1] = {
        node = node,
        start_line = node.line_index,
        end_line = subtree_max_line(node),
      }
      for _, child in ipairs(node.children) do
        walk(child)
      end
    end
    walk(root)
  end
  return out
end

--- Collect {node, depth} for every node, in source order.
---@param res discourse.ss.ParseResult
---@return { node: discourse.ss.Node, depth: integer }[]
local function collect(res)
  local out = {}
  local function walk(node, depth)
    out[#out + 1] = { node = node, depth = depth }
    for _, child in ipairs(node.children) do
      walk(child, depth + 1)
    end
  end
  for _, root in ipairs(res.roots) do
    walk(root, 0)
  end
  return out
end

--- Unicode bracketing diagram: one line per non-blank source line.
--- Line = margin (glyph + label band per depth) + unindented text.
---@param res discourse.ss.ParseResult
---@param opts table|nil reserved
---@return string[]
function M.render_unicode(res, opts)
  local entries = collect(res)
  if #entries == 0 then
    return {}
  end
  local spans = M.spans(res)

  local max_depth = 0
  for i = 1, #entries do
    if entries[i].depth > max_depth then
      max_depth = entries[i].depth
    end
  end

  -- Per-depth label band width (widest tag at that depth; 0 = no band).
  local band_width = {}
  for x = 0, max_depth do
    band_width[x] = 0
  end
  for i = 1, #entries do
    local node = entries[i].node
    local x = entries[i].depth
    if node.tag and #node.tag > band_width[x] then
      band_width[x] = #node.tag
    end
  end

  -- glyphs[line][depth], labels[line][depth] (source-line coordinates).
  local glyphs, labels = {}, {}
  for i = 1, #entries do
    local x = entries[i].depth
    local s, e = spans[i].start_line, spans[i].end_line
    local node = entries[i].node
    for line = s, e do
      glyphs[line] = glyphs[line] or {}
      labels[line] = labels[line] or {}
      glyphs[line][x] = (s == e) and "─" or (line == s and "┌" or (line == e and "└" or "│"))
      if line == s then
        labels[line][x] = node.tag and (node.tag .. string.rep(" ", band_width[x] - #node.tag)) or nil
      end
    end
  end

  -- Margin cell grid: cells[line][col], col 1..W (W = total margin width).
  -- Per depth x: one glyph column at glyphcol[x], then band_width[x] label
  -- columns. Draw order: arms (─), then glyphs, then labels — so spines and
  -- labels stay unbroken where horizontal arms cross them.
  local glyphcol, W = {}, 0
  for x = 0, max_depth do
    glyphcol[x] = W + 1
    W = W + 1 + band_width[x]
  end

  local cells = {}
  local function cell(line)
    cells[line] = cells[line] or setmetatable({}, { __index = function() return " " end })
    return cells[line]
  end

  -- Horizontal arms at span start/end rows, from the spine toward the text.
  for i = 1, #entries do
    local x = entries[i].depth
    local s, e = spans[i].start_line, spans[i].end_line
    for _, line in ipairs(s == e and { s } or { s, e }) do
      local row_cells = cell(line)
      for c = glyphcol[x] + 1, W do
        row_cells[c] = row_cells[c] ~= " " and row_cells[c] or "─"
      end
    end
  end

  -- Spine glyphs.
  for line, per_depth in pairs(glyphs) do
    local row_cells = cell(line)
    for x, glyph in pairs(per_depth) do
      row_cells[glyphcol[x]] = glyph
    end
  end

  -- Relation labels at span-start rows.
  for line, per_depth in pairs(labels) do
    local row_cells = cell(line)
    for x, label in pairs(per_depth) do
      for j = 1, #label do
        row_cells[glyphcol[x] + j] = label:sub(j, j)
      end
    end
  end

  -- ID field width (flat clause IDs, incl. roots).
  local id_width = 0
  for i = 1, #entries do
    local node = entries[i].node
    if node.id and #node.id > id_width then
      id_width = #node.id
    end
  end

  local node_by_line = {}
  for i = 1, #entries do
    node_by_line[entries[i].node.line_index] = entries[i].node
  end

  local lines = {}
  local row = 0
  for line = 1, #res.lines do
    if res.lines[line] ~= "" then
      local row_cells = cells[line]
      local parts = {}
      for c = 1, W do
        parts[#parts + 1] = row_cells[c]
      end
      local node = node_by_line[line]
      local id = node and node.id or ""
      row = row + 1
      lines[row] = ((table.concat(parts) .. id .. string.rep(" ", id_width - #id) .. "  "
        .. (node and node.text or "")):gsub("%s+$", ""))
    end
  end
  return lines
end

--- Full LuaLaTeX document: the bracket grid wrapped verbatim (monospace
--- alignment; no TeX column logic). The export path treats LaTeX as a
--- container, never a layout engine.
---@param res discourse.ss.ParseResult
---@param opts table|nil { monofont = string }
---@return string
function M.render_latex(res, opts)
  return shared.latex_verbatim(M.render_unicode(res), opts)
end

--- Full LuaLaTeX/TikZ document: orthogonal brackets drawn as paths, relation
--- labels at the bracket stems, proposition text in a locked column.
--- Kept as a future publication-quality backend (milestone 3); not on the
--- default export path.
---@param res discourse.ss.ParseResult
---@param opts table|nil { monofont = string }
---@return string
function M.render_tikz(res, opts)
  opts = opts or {}
  local entries = collect(res)
  if #entries == 0 then
    return table.concat({
      shared.latex_preamble(opts),
      "\\begin{document}",
      "\\end{document}",
    }, "\n") .. "\n"
  end
  local spans = M.spans(res)

  local max_depth = 0
  for i = 1, #entries do
    if entries[i].depth > max_depth then
      max_depth = entries[i].depth
    end
  end

  -- Row mapping: source line → row (blank source lines compress away).
  local row_of = {}
  local row = 0
  for line = 1, #res.lines do
    if res.lines[line] ~= "" then
      row = row + 1
      row_of[line] = row
    end
  end

  -- Geometry (all in em-ish TikZ units): one margin column per depth,
  -- bracket ticks pointing toward the text, labels at the stems.
  local col_w = 2.0
  local tick = 0.8
  local label_gap = 0.4
  local char_em = 0.62 -- DejaVu Sans Mono advance width, approx.

  -- Widest tag per depth, to place the text column clear of the labels.
  local band_width = {}
  for x = 0, max_depth do
    band_width[x] = 0
  end
  for i = 1, #entries do
    local node = entries[i].node
    local x = entries[i].depth
    if node.tag and #node.tag > band_width[x] then
      band_width[x] = #node.tag
    end
  end
  local text_x = max_depth * col_w + tick + 1.0
  for x = 0, max_depth do
    if band_width[x] > 0 then
      local need = x * col_w + tick + label_gap + band_width[x] * char_em + 0.5
      if need > text_x then
        text_x = need
      end
    end
  end

  -- ID column between the margin and the text (flat clause IDs).
  local id_width = 0
  for i = 1, #entries do
    local node = entries[i].node
    if node.id and #node.id > id_width then
      id_width = #node.id
    end
  end
  local id_x = text_x
  text_x = text_x + id_width * char_em + 0.6

  local body = {}
  -- Brackets: vertical line + two right-pointing end ticks per constituent.
  for i = 1, #entries do
    local x = entries[i].depth * col_w
    local s = row_of[spans[i].start_line]
    local e = row_of[spans[i].end_line]
    body[#body + 1] = ("\\draw (%s, %s) -- (%s, %s);"):format(x, s, x, e)
    body[#body + 1] = ("\\draw (%s, %s) -- (%s, %s);"):format(x, s, x + tick, s)
    body[#body + 1] = ("\\draw (%s, %s) -- (%s, %s);"):format(x, e, x + tick, e)
  end
  -- Labels at the bracket stems.
  for i = 1, #entries do
    local node = entries[i].node
    if node.tag then
      local x = entries[i].depth * col_w + tick + label_gap
      local s = row_of[node.line_index]
      body[#body + 1] = ("\\node[anchor=west, font=\\ttfamily] at (%s, %s) {%s};"):format(
        x, s, latex.escape(node.tag)
      )
    end
  end
  -- Proposition IDs (flat clause IDs) and text, locked columns.
  for i = 1, #entries do
    local node = entries[i].node
    local r = row_of[node.line_index]
    if node.id then
      body[#body + 1] = ("\\node[anchor=west, font=\\ttfamily] at (%s, %s) {%s};"):format(
        id_x, r, latex.escape(node.id)
      )
    end
    body[#body + 1] = ("\\node[anchor=west] at (%s, %s) {%s};"):format(
      text_x, r, latex.escape(node.text)
    )
  end

  return table.concat({
    shared.latex_preamble(opts, { "\\usepackage{tikz}" }),
    "\\begin{document}",
    "\\pagestyle{empty}",
    "\\noindent",
    "\\begin{tikzpicture}[x=1em, y=-1em]",
    table.concat(body, "\n"),
    "\\end{tikzpicture}",
    "\\end{document}",
  }, "\n") .. "\n"
end

return M
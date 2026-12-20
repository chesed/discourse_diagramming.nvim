--- Mode 2: Dual-Column SS Display — paired rows.
---
--- Left column  (STRUCTURAL HIERARCHY & RELATIONS): the tree of every node,
---   tree connectors + relation label ("├─ Ground:"); roots get no connector.
--- Right column (PROPOSITIONAL DISPLAY): paired 1:1 with the left column —
---   each clause row carries its own flat per-root ID ("1a", "1b", … = verse
---   + clause letters) + text; root rows have an empty right cell; grouping
---   (textless) nodes show an ID-only right cell.
---
--- One output row per source node (pre-order), so the right cell always
--- travels with the row of the node it indexes.

local shared = require("discourse.ss.render.shared")

local M = {}

---@class discourse.ss.DualColumns
---@field left string[] hierarchy row per node (pre-order), padded to uniform width
---@field right string[] paired row per node (padded ID + text); "" for roots

--- Paired rows, both in pre-order of the source lines.
---@param res discourse.ss.ParseResult
---@return discourse.ss.DualColumns
function M.columns(res)
  local entries = shared.prefixes(res)

  -- Left column: tree prefix + colon label.
  local left_width = 0
  local lefts = {}
  for i = 1, #entries do
    local node = entries[i].node
    local label = node.tag and (node.tag .. ":") or ""
    lefts[i] = entries[i].prefix .. label
    if #lefts[i] > left_width then
      left_width = #lefts[i]
    end
  end
  for i = 1, #lefts do
    lefts[i] = lefts[i] .. string.rep(" ", left_width - #lefts[i])
  end

  -- Right column: flat clause ID (padded) + text, paired with the node's
  -- own row; root rows get an empty cell.
  local id_width = 0
  for i = 1, #entries do
    local node = entries[i].node
    if entries[i].depth > 0 and node.id and #node.id > id_width then
      id_width = #node.id
    end
  end
  local rights = {}
  for i = 1, #entries do
    local node = entries[i].node
    if entries[i].depth > 0 then
      local id = node.id or ""
      rights[i] = id .. string.rep(" ", id_width - #id) .. "  " .. node.text
    else
      rights[i] = ""
    end
  end

  return { left = lefts, right = rights }
end

--- Unicode two-column lines: left field, two-space gutter, right field.
--- Trailing whitespace trimmed, so grouping-node rows end at their ID.
---@param res discourse.ss.ParseResult
---@param opts table|nil reserved
---@return string[]
function M.render_unicode(res, opts)
  local cols = M.columns(res)
  local n = math.max(#cols.left, #cols.right)
  local lines = {}
  for i = 1, n do
    local line = (cols.left[i] or "") .. "  " .. (cols.right[i] or "")
    lines[i] = (line:gsub("%s+$", ""))
  end
  return lines
end

--- Full LuaLaTeX document: the paired-row grid wrapped verbatim (monospace
--- alignment; no TeX column logic).
---@param res discourse.ss.ParseResult
---@param opts table|nil { monofont = string }
---@return string
function M.render_latex(res, opts)
  return shared.latex_verbatim(M.render_unicode(res), opts)
end

return M
--- Mode 2: Dual-Column SS Display — paired rows.
---
--- Left column  (STRUCTURAL HIERARCHY & RELATIONS): the tree of every node,
---   tree connectors + relation label ("├─ Ground:"); roots that open a group
---   get a "┌─ " opener (user-approved 2026-12-20).
--- Right column (PROPOSITIONAL DISPLAY): a single block-flat ID series
---   ("1a", "1b", … in pre-order) over text-bearing rows only; textless
---   grouping rows show an empty right cell. Roots with text carry an ID.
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

  -- Right column: one block-flat ID series ("1a", "1b", … in pre-order) over
  -- text-bearing rows only (user-approved 2026-12-20); textless grouping
  -- rows get an empty cell. Roots with text carry an ID like any clause.
  local id_width = 0
  local n_text = 0
  for i = 1, #entries do
    if entries[i].node.text ~= "" then
      n_text = n_text + 1
    end
  end
  id_width = n_text <= 26 and 2 or #tostring(n_text)
  local rights = {}
  local counter = 0
  for i = 1, #entries do
    local node = entries[i].node
    if node.text ~= "" then
      counter = counter + 1
      local id = counter <= 26 and ("1" .. string.char(96 + counter)) or tostring(counter)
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
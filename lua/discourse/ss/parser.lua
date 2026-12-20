--- Indentation-based AST builder for the ss DSL.
---
--- Grammar (per ssa-neovim-plugin-spec.md §1, implemented under `ss` naming):
---   - Each non-blank line is either `[Tag] text` or plain `text`.
---   - Indentation (spaces or tabs) defines nesting; tabs expand to the next
---     tab-stop column (via discourse.util.indent), so spaces and tabs may
---     mix freely. Indentation need not be globally consistent — the stack
---     rule ("pop until the top is strictly shallower") handles drift.
---   - Repeated `[Tag]` siblings at the same level (multinuclear series)
---     remain siblings under the same parent.
---   - A `[Tag]` line with no text is a *grouping node*: structurally it is
---     just a node whose children are the indented block below it (renderers
---     detect grouping nodes via `node.text == ""`).
---   - Multiple top-level lines form a multi-root block.
---   - Markdown list markers ("- ", "* ", "+ ", "1. ", "1) ") are stripped
---     before indentation is measured, so nested-bullet Markdown lists parse
---     with identical hierarchy semantics (the marker's column is not part
---     of the indent; the whitespace before it is).
---
--- Proposition IDs (auto-assigned, uniform scheme):
---   - Every root node gets a number ("1", "2", "3", …) in file order,
---     tagged or not.
---   - Every non-root node gets "<root#>" .. letter_suffix(pre-order
---     position within its root) — the verse/clause model (root = verse,
---     letters = clauses within it): "1a", "1b", …, "1z", "1aa", …
---   - Manual override: `[TAG:ID]` — the part after the FIRST colon inside
---     the brackets is the manual ID (e.g. `[Ground:2.1]`, or `[:2.1]` for
---     an untagged node with a manual ID). Manual IDs are never overwritten
---     and do not consume auto-letter positions (siblings stay dense:
---     a, b, c … regardless of manual overrides between them).
---
--- This module is pure: it reads nothing from vim buffers, so it is fully
--- unit-testable headlessly.

local indent = require("discourse.util.indent")

local M = {}

---@class discourse.ss.Node
---@field id string|nil flat clause ID ("1" for roots, "1a"/"1b"/… for clauses) or manual override
---@field tag string|nil relation tag as written in `[Tag]` (nil for untagged lines)
---@field text string proposition text with any `[Tag]`/`[TAG:ID]` prefix stripped, trailing space trimmed
---@field level integer tabstop-expanded indentation column of the source line
---@field line_index integer 1-based source line number (preserved for preview sync)
---@field children discourse.ss.Node[]

---@class discourse.ss.ParseResult
---@field roots discourse.ss.Node[] top-level nodes (multi-root blocks supported)
---@field lines string[] normalized source lines (tabs expanded, trailing space trimmed), 1:1 with input

--- Base-26 suffix sequence for auto IDs: a, b, …, z, aa, ab, …, zz, aaa, …
--- (bijective base-26; index 1 → "a", 27 → "aa", 703 → "aaa").
---@param index integer 1-based child position
---@return string
local function letter_suffix(index)
  local n, out = index, {}
  repeat
    local rem = (n - 1) % 26
    out[#out + 1] = string.char(97 + rem)
    n = math.floor((n - rem) / 26)
  until n == 0
  return table.concat(out):reverse()
end
M._letter_suffix = letter_suffix -- test seam

--- Strip one leading Markdown list marker ("- ", "* ", "+ ", "1. ", "1) "),
--- keeping the whitespace before the marker as the line's indentation.
--- Lines without a marker pass through unchanged.
---@param line string
---@return string
local function strip_list_marker(line)
  local ws, rest = line:match("^(%s*)(.*)$")
  -- Lua patterns have no alternation operator ("|" is literal), so the two
  -- marker forms are matched sequentially: bullet first, then ordered.
  local body = rest:match("^[%-%*%+]%s+(.*)$")
  if not body then
    body = rest:match("^%d+[%.%)]%s+(.*)$")
  end
  if body then
    return ws .. body
  end
  return line
end
M._strip_list_marker = strip_list_marker -- test seam

--- Split one content line into (tag, text, manual_id).
---@param content string leading whitespace already stripped
---@return string|nil tag
---@return string text
---@return string|nil manual_id
local function split_tag(content)
  local bracketed, text = content:match("^%[(.-)%]%s*(.*)$")
  if bracketed then
    local tag, manual_id = bracketed:match("^([^:]*):(.+)$")
    if manual_id then
      if tag == "" then
        tag = nil
      end
      return tag, text:gsub("%s+$", ""), manual_id
    end
    return bracketed, text:gsub("%s+$", ""), nil
  end
  return nil, content:gsub("%s+$", ""), nil
end
M._split_tag = split_tag -- test seam

--- Parse lines into an AST.
---@param lines string[] raw source lines (tabs allowed; blanks skipped, line mapping preserved)
---@param opts table|nil { tabstop = integer } columns per tab (default 8)
---@return discourse.ss.ParseResult
function M.parse(lines, opts)
  opts = opts or {}
  local tabstop = opts.tabstop

  -- One normalization pass: Markdown list markers stripped, tabs expanded.
  -- Everything downstream (stack rule, normalized lines) sees this form.
  local src = {}
  for i = 1, #lines do
    src[i] = indent.expand_tabs(strip_list_marker(lines[i]), tabstop)
  end

  ---@type discourse.ss.Node[]
  local roots = {}
  ---@type { node: discourse.ss.Node, level: integer }[]
  local stack = {}
  ---@type table<integer, boolean> line_index → manual-ID node
  local manual = {}

  for i = 1, #lines do
    local raw = src[i]
    if raw:match("^%s*$") then
      goto continue -- blank: keep line_index mapping intact
    end

    local level = #(raw:match("^ *"))
    local tag, text, manual_id = split_tag(raw:sub(level + 1))

    ---@type discourse.ss.Node
    local node = {
      id = manual_id,
      tag = tag,
      text = text,
      level = level,
      line_index = i,
      children = {},
    }
    if manual_id then
      manual[i] = true
    end

    -- Pop stack until the top is a strictly-shallower level.
    while #stack > 0 and stack[#stack].level >= level do
      table.remove(stack)
    end

    if #stack == 0 then
      roots[#roots + 1] = node
    else
      local parent = stack[#stack].node
      parent.children[#parent.children + 1] = node
    end
    stack[#stack + 1] = { node = node, level = level }

    ::continue::
  end

  M._assign_ids(roots, manual)

  -- Normalized line list for downstream renderers (1:1 with input).
  local normalized = {}
  for i = 1, #lines do
    if src[i]:match("^%s*$") then
      normalized[i] = ""
    else
      normalized[i] = src[i]:gsub("%s+$", "")
    end
  end

  return { roots = roots, lines = normalized }
end

--- Assign auto IDs across the tree (see file header for the scheme).
---@param roots discourse.ss.Node[]
---@param manual table<integer, boolean> line_index → has manual ID
local function assign_ids(roots, manual)
  -- 1. Number roots in file order; manual-ID roots do not consume numbers.
  local root_counter = 0
  for _, root in ipairs(roots) do
    if not manual[root.line_index] then
      root_counter = root_counter + 1
      root.id = tostring(root_counter)
    end
  end

  -- 2. Non-root nodes: FLAT per-root clause IDs "<root#><letter>", letters
  --    in pre-order within each root (the verse/clause model: root = verse,
  --    letters = clauses). Manual-ID nodes keep their override and do not
  --    consume a letter position.
  for _, root in ipairs(roots) do
    local prefix = root.id
    local counter = 0
    ---@param node discourse.ss.Node
    local function walk(node)
      for _, child in ipairs(node.children) do
        if not manual[child.line_index] then
          counter = counter + 1
          child.id = prefix .. letter_suffix(counter)
        end
        walk(child)
      end
    end
    walk(root)
  end
end
M._assign_ids = assign_ids -- test seam

--- Flatten the AST to a pre-order list (convenience for renderers/tests).
---@param roots discourse.ss.Node[]
---@return discourse.ss.Node[]
function M.flatten(roots)
  local out = {}
  ---@param node discourse.ss.Node
  local function visit(node)
    out[#out + 1] = node
    for _, child in ipairs(node.children) do
      visit(child)
    end
  end
  for _, root in ipairs(roots) do
    visit(root)
  end
  return out
end

return M
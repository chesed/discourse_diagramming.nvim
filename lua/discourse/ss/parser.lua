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

--- Strip a leading run of margin glyph characters (the ┌└├│─ column the
--- grouping operations maintain in the buffer). Glyphs are decoration: the
--- structural indent is the whitespace that remains after stripping, so
--- glyphed and glyph-free lines parse to the same structure.
local MARGIN_GLYPHS = "┌└├┐┘┤┬┴┼─│"
---@param line string
---@return string
local function strip_margin_glyphs(line)
  local stripped = line:gsub("^[" .. MARGIN_GLYPHS .. "]+", "")
  return stripped
end
M._strip_margin_glyphs = strip_margin_glyphs -- test seam

local BOX_CHARS = {
  ["┌"] = true, ["└"] = true, ["├"] = true, ["┐"] = true, ["┘"] = true,
  ["┤"] = true, ["┬"] = true, ["┴"] = true, ["┼"] = true, ["│"] = true,
  ["─"] = true,
}
local JUNCTION_CHARS = {
  ["┌"] = true, ["└"] = true, ["├"] = true, ["┐"] = true, ["┘"] = true,
  ["┤"] = true, ["┬"] = true, ["┴"] = true, ["┼"] = true,
}

--- Scan a line's margin: leading run of spaces, box-drawing chars and
--- [TAG] tokens (Horizontal Tree grammar, DESIGN.md). Returns:
---   run   — the margin text
---   w     — its byte width
---   vcol  — display column (0-based) of the last junction glyph, or nil
---   trunk — true when the lead-in glyph left of V is "─" (head/nucleus)
---   tag   — first [TAG] token found in the margin, or nil
---@param line string
---@return string, integer, integer?, boolean, string?
local function scan_margin(line)
  local i = 1
  local vcol = nil
  local trunk = false
  local dash_before = false
  local box_seen = false
  local leading_tag_width = 0
  local tag = nil
  local n = #line
  while i <= n do
    local b = line:byte(i)
    if b == 32 then
      i = i + 1
    elseif b >= 0x80 then
      local j = i
      -- continuation bytes are 0x80-0xBF; lead bytes are 0xC0+
      while j < n and line:byte(j + 1) and line:byte(j + 1) >= 0x80
        and line:byte(j + 1) < 0xC0 do
        j = j + 1
      end
      local ch = line:sub(i, j)
      box_seen = true
      if JUNCTION_CHARS[ch] then
        -- display column (0-based) of the junction: byte positions are not
        -- display columns when multi-byte fillers precede; subtract any
        -- legacy [TAG] prefix placed before the margin so level stays accurate
        vcol = math.max(0, (vim.str_utfindex(line, i) - 1) - leading_tag_width)
        -- trunk (head/nucleus) iff a ─ lead-in sits left of the junction
        trunk = dash_before
      elseif ch == "─" then
        dash_before = true
      end
      i = j + 1
    elseif line:sub(i, i) == "[" then
      local tok = line:match("^%[[%w_%-]+%]", i)
      if tok and not tag then
        if box_seen then
          tag = tok:sub(2, -2)
          i = i + #tok
        else
          -- Allow a [TAG] placed immediately before a box-drawing margin
          -- (e.g. "[Restatement] └─ text") to parse as a margin tag so
          -- hand-edited or legacy-tagged lines round-trip cleanly.
          local after = line:match("^%s*()", i + #tok)
          local next_b = after and line:byte(after)
          if next_b and next_b >= 0x80 then
            tag = tok:sub(2, -2)
            -- Subtract the [TAG] token and at most one separator space after it,
            -- preserving any remaining indentation before the junction glyph.
            leading_tag_width = #tok + ((line:byte(i + #tok) == 32) and 1 or 0)
            i = i + #tok
          else
            break
          end
        end
      else
        break
      end
    else
      break
    end
  end
  return line:sub(1, i - 1), i - 1, vcol, trunk, tag
end
M._scan_margin = scan_margin -- test seam

local function has_glyph_run(run)
  for ch in run:gmatch(".") do
    if BOX_CHARS[ch] then
      return true
    end
  end
  return false
end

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

  -- Delegate pure Horizontal Tree band-grammar documents (created by
  -- discourse.ss.tree / :SSGroup) directly to tree.lua so bare labels like
  -- "─HEAD── text" / " └─rst─ text" and nested bands render faithfully in
  -- :SSPreview and :SSExport*. Old-DSL lines with leading "[Tag] text" (even
  -- with decorative "│  ├─ [Tag]") stay on the indentation stack below.
  local tree = require("discourse.ss.tree")
  local has_htree = false
  local has_old_dsl = false
  for i = 1, #lines do
    local l = lines[i]
    if l:match("^%s*%[[%w_%-:]+%]")
      or l:find("┌─ [", 1, true)
      or l:find("├─ [", 1, true)
      or l:find("└─ [", 1, true)
      or l:find("]┬", 1, true)
      or l:find("]┴", 1, true) then
      has_old_dsl = true
      break
    end
    if tree.has_margin(l) then
      has_htree = true
    end
  end
  if has_htree and not has_old_dsl then
    local parsed = tree.parse(lines)
    local ast = tree.to_ast(parsed)
    M._assign_ids(ast.roots, {})
    return ast
  end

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
  local stripped = {}

  for i = 1, #lines do
    local raw = src[i]
    if raw:match("^%s*$") then
      goto continue -- blank: keep line_index mapping intact
    end

    local run, w, vcol, trunk, margin_tag = scan_margin(raw)
    -- Margin decoration adds exactly one 3-column connector segment per line,
    -- so glyph-decorated lines carry 3 extra columns; subtracting it unifies
    -- glyph and glyph-free forms onto the same level scale (and preserves
    -- arbitrary indentation drift for glyph-free lines). node.level keeps the
    -- raw column; the stack compares the proxy.
    local proxy = w - (has_glyph_run(run) and 3 or 0)
    if proxy < 0 then
      proxy = 0
    end
    -- Horizontal Tree grammar (DESIGN.md): junction-bearing lines take their
    -- level from the junction column V (display columns; monotonic, so the
    -- stack rule is safe), minus one when the lead-in glyph makes the line a
    -- trunk (head) — that is where subordination lives; glyph-free lines keep
    -- the space proxy.
    local level = vcol and (vcol - (trunk and 1 or 0)) or proxy
    local content = select(1, raw:sub(w + 1):gsub("^%s+", ""))
    local trunk_flag = nil
    if vcol ~= nil then
      trunk_flag = trunk
    end
    stripped[i] = content
    local tag, text, manual_id = split_tag(content)
    if margin_tag then
      tag = margin_tag
    end

    ---@type discourse.ss.Node
    local node = {
      id = manual_id,
      tag = tag,
      text = text,
      level = level,
      trunk = trunk_flag,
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

  -- Horizontal Tree grammar: a branch root immediately followed by a trunk
  -- head of shallower-or-equal level is that head's subordinate (case C:
  -- first clause subordinate to second). A forward stack cannot express
  -- child-before-parent, so repair the root list here.
  local final_roots = {}
  local ri = 1
  while ri <= #roots do
    local r = roots[ri]
    local nxt = roots[ri + 1]
    if r.trunk == false and nxt and nxt.trunk == true and nxt.level <= r.level then
      table.insert(nxt.children, 1, r)
      ri = ri + 1
    else
      final_roots[#final_roots + 1] = r
      ri = ri + 1
    end
  end
  roots = final_roots

  M._assign_ids(roots, manual)

  -- Normalized line list for downstream renderers (1:1 with input).
  local normalized = {}
  for i = 1, #lines do
    if stripped[i] and stripped[i]:match("^%s*$") then
      normalized[i] = ""
    else
      normalized[i] = (stripped[i] or ""):gsub("%s+$", "")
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
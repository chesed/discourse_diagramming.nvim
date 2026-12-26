--- Nested Horizontal Tree constituency model (Biblearc-style left margin).
---
--- Every diagram block is a recursive tree of Groups and Leaves:
---   Leaf  := { kind = "leaf",  line_index, text, tag? }
---   Group := { kind = "group", children[], head_index?, head_label?, support_label? }
---
--- Each Group owns one horizontal band strictly left of its children's bands:
---   * Unlabeled equal (head_index == nil):      ┌─ / ├─ / └─  (bw = 2)
---   * Unlabeled head-first (head_index == 1):   ─┬─ /  └─     (bw = 3)
---   * Unlabeled head-last  (head_index == 2):    ┌─ / ─┴─     (bw = 3)
---   * Unlabeled middle head:                     ┌─ / ─┤─ /  └─ (bw = 3)
---   * Labeled subordinate:
---       trunk row:   ─HEAD──  (ALL CAPS; optional [HEAD] with bracket_labels)
---       support row:  └─rst─  (lowercase; ┌ above head, └ below, ├ middle)
---   * Nested labeled head inside a parent group drops its redundant col-1
---     lead-in so parent's trailing "─" connects straight into the label:
---       ┌─────── But do not overlook this one fact, beloved,
---       └─HEAD── that with the Lord one day is as a thousand years,
---         └─rst─ and a thousand years as one day.
---
--- Pure module: reads nothing from vim buffers; fully unit-testable headlessly.

local M = {}

---@class discourse.ss.TreeLeaf
---@field kind "leaf"
---@field line_index integer
---@field text string
---@field tag string|nil

---@class discourse.ss.TreeGroup
---@field kind "group"
---@field children (discourse.ss.TreeLeaf|discourse.ss.TreeGroup)[]
---@field head_index integer|nil 1-based child index; nil = equal prominence
---@field head_label string|nil uppercase label on head/trunk anchor
---@field support_label string|nil lowercase label on support anchor(s)

local BOX = {
  ["┌"] = true, ["└"] = true, ["├"] = true, ["┐"] = true, ["┘"] = true,
  ["┤"] = true, ["┬"] = true, ["┴"] = true, ["┼"] = true, ["│"] = true,
  ["─"] = true,
}
local CORNER = { ["┌"] = true, ["├"] = true, ["└"] = true }
local JUNCTION = { ["┬"] = true, ["┴"] = true, ["┤"] = true }

--- Split a UTF-8 string into an array of single-character strings.
---@param s string
---@return string[]
local function utf8_chars(s)
  local out = {}
  local i, n = 1, #s
  while i <= n do
    local b = s:byte(i)
    local j = i
    if b >= 0x80 then
      while j < n and s:byte(j + 1) >= 0x80 and s:byte(j + 1) < 0xC0 do
        j = j + 1
      end
    end
    out[#out + 1] = s:sub(i, j)
    i = j + 1
  end
  return out
end

--- Append UTF-8 chars of `s` onto array `dst`.
---@param dst string[]
---@param s string
local function push_chars(dst, s)
  local cs = utf8_chars(s)
  for i = 1, #cs do
    dst[#dst + 1] = cs[i]
  end
end

--- Copy a slice of a char array [a, b] into a string.
---@param cs string[]
---@param a integer
---@param b integer
---@return string
local function slice_str(cs, a, b)
  if a > b then
    return ""
  end
  local t = {}
  for i = a, b do
    t[#t + 1] = cs[i] or " "
  end
  return table.concat(t)
end

--- Format a label according to role casing and optional bracket setting.
--- Head labels are ALWAYS uppercase; support labels are ALWAYS lowercase.
---@param label string|nil
---@param role "head"|"support"
---@param opts table|nil { bracket_labels?: boolean }
---@return string|nil
function M.format_label(label, role, opts)
  if not label or label == "" then
    return nil
  end
  local clean = label:gsub("^%[", ""):gsub("%]$", "")
  if clean == "" then
    return nil
  end
  local cased = (role == "head") and clean:upper() or clean:lower()
  if opts and opts.bracket_labels then
    return "[" .. cased .. "]"
  end
  return cased
end

--- First and last line_index spanned by a node.
---@param node discourse.ss.TreeLeaf|discourse.ss.TreeGroup
---@return integer first_line
---@return integer last_line
function M.span(node)
  if node.kind == "leaf" then
    return node.line_index, node.line_index
  end
  local first, last = math.huge, -1
  for _, c in ipairs(node.children) do
    local cf, cl = M.span(c)
    if cf < first then
      first = cf
    end
    if cl > last then
      last = cl
    end
  end
  return first, last
end

--- Anchor line (1-based source line_index) where a parent group attaches.
--- For a leaf: its own line. For a group: its head child's anchor (or first
--- child's anchor when equal prominence).
---@param node discourse.ss.TreeLeaf|discourse.ss.TreeGroup
---@return integer
function M.anchor(node)
  if node.kind == "leaf" then
    return node.line_index
  end
  local idx = node.head_index or 1
  return M.anchor(node.children[idx] or node.children[1])
end

--- All source line indices contained in a node (in file order).
---@param node discourse.ss.TreeLeaf|discourse.ss.TreeGroup
---@param out integer[]|nil
---@return integer[]
function M.line_indices(node, out)
  out = out or {}
  if node.kind == "leaf" then
    out[#out + 1] = node.line_index
    return out
  end
  for _, c in ipairs(node.children) do
    M.line_indices(c, out)
  end
  return out
end

--- Collect all leaves in file order.
---@param node discourse.ss.TreeLeaf|discourse.ss.TreeGroup
---@param out discourse.ss.TreeLeaf[]|nil
---@return discourse.ss.TreeLeaf[]
local function collect_leaves(node, out)
  out = out or {}
  if node.kind == "leaf" then
    out[#out + 1] = node
    return out
  end
  for _, c in ipairs(node.children) do
    collect_leaves(c, out)
  end
  return out
end
M.collect_leaves = collect_leaves

-- ── Rendering ─────────────────────────────────────────────────────────

--- Pad string `s` on the right with `ch` until display char count == `w`.
---@param s string
---@param w integer
---@param ch string
---@return string
local function rpad(s, w, ch)
  local cs = utf8_chars(s)
  for _ = #cs + 1, w do
    cs[#cs + 1] = ch
  end
  return table.concat(cs)
end

--- Compute band width for a Group node.
---@param g discourse.ss.TreeGroup
---@param nested boolean true when inside a parent group (drops col-1 lead-in)
---@param opts table|nil
---@return integer
local function group_band_width(g, nested, opts)
  if not g.head_index then
    -- Equal / coordinate group
    local lbl = M.format_label(g.support_label or g.head_label, "support", opts)
    if lbl then
      return 2 + #lbl + 1 -- ┌─<lbl>─
    end
    return 2 -- ┌─ / ├─ / └─
  end
  -- Subordinate group
  local fmt_head = M.format_label(g.head_label, "head", opts)
  local fmt_supp = M.format_label(g.support_label, "support", opts)
  local lead = nested and 0 or 1
  if not fmt_head and not fmt_supp then
    return lead + 2 -- ─┬─ /  └─ (bw=3 top-level; ┬─ / └─ bw=2 nested)
  end
  local trunk_min = fmt_head and (lead + #fmt_head + 1) or (lead + 2)
  local supp_min = fmt_supp and (lead + 2 + #fmt_supp + 1) or (lead + 2)
  return math.max(trunk_min, supp_min)
end

--- Render one node into { rows = { [line_index] = margin_str }, width = integer }.
---@param node discourse.ss.TreeLeaf|discourse.ss.TreeGroup
---@param nested boolean
---@param opts table|nil
---@return table<integer, string> rows
---@return integer width
local function render_node(node, nested, opts)
  if node.kind == "leaf" then
    if node.tag and node.tag ~= "" then
      local lbl = M.format_label(node.tag, "support", opts) or node.tag
      local s = lbl .. "─"
      return { [node.line_index] = s }, #utf8_chars(s)
    end
    return { [node.line_index] = "" }, 0
  end

  local children = node.children
  local n = #children
  local c_rows = {}
  local c_widths = {}
  local c_anchors = {}
  local inner_w = 0
  for k = 1, n do
    local rows, w = render_node(children[k], true, opts)
    c_rows[k] = rows
    c_widths[k] = w
    c_anchors[k] = M.anchor(children[k])
    if w > inner_w then
      inner_w = w
    end
  end

  -- Map each child's rows right-aligned inside inner_w.
  local inner_by_line = {}
  local owner_by_line = {}
  for k = 1, n do
    local pad = inner_w - c_widths[k]
    local a = c_anchors[k]
    for li, s in pairs(c_rows[k]) do
      owner_by_line[li] = k
      if pad > 0 then
        -- Anchor row connects horizontally with dashes; non-anchor rows get spaces.
        local fill_ch = (li == a) and "─" or " "
        inner_by_line[li] = string.rep(fill_ch, pad) .. s
      else
        inner_by_line[li] = s
      end
    end
  end

  local bw = group_band_width(node, nested, opts)
  local first_anchor = c_anchors[1]
  local last_anchor = c_anchors[n]
  local anchor_to_child = {}
  for k = 1, n do
    anchor_to_child[c_anchors[k]] = k
  end

  local lead_str = nested and "" or "─"
  local lead_sp = nested and "" or " "
  local fmt_head = node.head_index and M.format_label(node.head_label, "head", opts) or nil
  local fmt_supp = node.head_index and M.format_label(node.support_label, "support", opts) or nil
  local fmt_coord = (not node.head_index) and M.format_label(node.support_label or node.head_label, "support", opts) or nil

  local out = {}
  local all_lines = M.line_indices(node)
  for _, li in ipairs(all_lines) do
    local k = anchor_to_child[li]
    local band
    if k then
      if not node.head_index then
        -- Equal / coordinate corner
        local corner = (n == 1 or k == 1) and "┌" or ((k == n) and "└" or "├")
        if fmt_coord and k == 1 then
          band = rpad(corner .. "─" .. fmt_coord, bw, "─")
        else
          band = rpad(corner, bw, "─")
        end
      elseif k == node.head_index then
        -- Trunk / head anchor
        if fmt_head then
          band = rpad(lead_str .. fmt_head, bw, "─")
        else
          local has_above = (node.head_index > 1)
          local has_below = (node.head_index < n)
          local junc = (has_above and has_below and "┤") or (has_above and "┴") or "┬"
          band = rpad(lead_str .. junc, bw, "─")
        end
      else
        -- Support anchor
        local corner
        local above = (k < node.head_index)
        local n_above = node.head_index - 1
        local n_below = n - node.head_index
        if (above and n_above == 1) or (not above and n_below == 1) then
          corner = above and "┌" or "└"
        else
          corner = (k == 1) and "┌" or ((k == n) and "└" or "├")
        end
        if fmt_supp then
          band = rpad(lead_sp .. corner .. "─" .. fmt_supp, bw, "─")
        else
          band = rpad(lead_sp .. corner, bw, "─")
        end
      end
    else
      -- Non-anchor row inside a multi-line child
      if li > first_anchor and li < last_anchor then
        if not node.head_index then
          band = rpad("│", bw, " ")
        else
          band = rpad(lead_sp .. "│", bw, " ")
        end
      else
        band = string.rep(" ", bw)
      end
    end
    out[li] = band .. (inner_by_line[li] or "")
  end

  return out, bw + inner_w
end

--- Render a forest of top-level nodes back into buffer lines.
--- Blank lines are preserved from `total_lines` (nil holes or blank strings).
--- Bare ungrouped leaves stay completely untouched (no margin prefix).
---@param nodes (discourse.ss.TreeLeaf|discourse.ss.TreeGroup)[]
---@param total_lines integer|nil
---@param opts table|nil { bracket_labels?: boolean }
---@return string[]
function M.render(nodes, total_lines, opts)
  local line_text = {}
  local leaf_by_line = {}
  local max_line = total_lines or 0
  for _, node in ipairs(nodes) do
    for _, leaf in ipairs(collect_leaves(node)) do
      leaf_by_line[leaf.line_index] = leaf
      if leaf.line_index > max_line then
        max_line = leaf.line_index
      end
    end
    if node.kind == "group" or (node.kind == "leaf" and node.tag) then
      local rows, _ = render_node(node, false, opts)
      for li, margin in pairs(rows) do
        local text = leaf_by_line[li] and leaf_by_line[li].text or ""
        if margin ~= "" then
          line_text[li] = margin .. " " .. text
        else
          line_text[li] = text
        end
      end
    else
      line_text[node.line_index] = node.text
    end
  end

  local out = {}
  for i = 1, max_line do
    out[i] = line_text[i] or ""
  end
  return out
end

--- Render just one node's lines (used by the float group dialog preview).
---@param node discourse.ss.TreeLeaf|discourse.ss.TreeGroup
---@param opts table|nil
---@return string[]
function M.render_node_lines(node, opts)
  local rows, _ = render_node(node, false, opts)
  local out = {}
  for _, leaf in ipairs(collect_leaves(node)) do
    local margin = rows[leaf.line_index] or ""
    out[#out + 1] = (margin ~= "") and (margin .. " " .. leaf.text) or leaf.text
  end
  return out
end

-- ── Parsing (lossless band peeling) ───────────────────────────────────

--- True when a line carries a Horizontal Tree margin (not old-DSL "[Tag] text"
--- and not plain prose). Also accepts legacy "[Tag] └─ ..." so :SSRefresh can
--- repair it into canonical margin form.
---@param line string
---@return boolean
function M.has_margin(line)
  local cs = utf8_chars(line)
  local i = 1
  while i <= #cs and cs[i] == " " do
    i = i + 1
  end
  if i <= #cs and BOX[cs[i]] then
    return true
  end
  -- Legacy "[Tag] └─ text": bracketed token followed by spaces and box glyph.
  local _, after = line:find("^%s*%[[%w_%-]+%]%s*")
  if after and after < #line then
    local rest = utf8_chars(line:sub(after + 1))
    if rest[1] and BOX[rest[1]] then
      return true
    end
  end
  return false
end

--- Split a Horizontal Tree line into (margin_chars, text).
--- Margin ends at the last box-drawing char "─" immediately preceding the
--- gap space + proposition text.
---@param line string
---@return string[]|nil margin_chars nil when line has no margin
---@return string text
local function split_margin(line)
  if not M.has_margin(line) then
    return nil, (line:gsub("%s+$", ""))
  end
  -- Normalize legacy "[Tag] └─ text" -> " └─[Tag]─ text" before scanning so
  -- refresh/parse cleanly pull the tag inside the margin.
  local lead_ws, legacy_tag, tail = line:match("^(%s*)%[([%w_%-]+)%]%s+(.*)$")
  if legacy_tag and tail then
    local rest_cs = utf8_chars(tail)
    if rest_cs[1] and BOX[rest_cs[1]] then
      local j = rest_cs[1]
      line = lead_ws .. j .. "─" .. legacy_tag .. "─" .. table.concat(rest_cs, "", 2)
    end
  end
  local cs = utf8_chars(line)
  local last_dash = nil
  local i = 1
  while i <= #cs do
    local ch = cs[i]
    if ch == "─" then
      last_dash = i
      i = i + 1
    elseif ch == " " then
      -- Gap space ends the margin if what follows is text (not a box/label
      -- segment that continues with more dashes before the real gap).
      -- Look ahead: if we have already seen a dash and the next non-space
      -- char is a box char (e.g. " │  └─" — unlikely after dash) keep going,
      -- otherwise this space is the gap before proposition text.
      if last_dash then
        break
      end
      i = i + 1
    elseif BOX[ch] or ch:match("^[%w_%-%[%]]$") then
      i = i + 1
    else
      break
    end
  end
  if not last_dash then
    return nil, (line:gsub("%s+$", ""))
  end
  local margin = {}
  for k = 1, last_dash do
    margin[k] = cs[k]
  end
  -- Skip the single gap space after the final dash.
  local text_start = last_dash + 1
  if cs[text_start] == " " then
    text_start = text_start + 1
  end
  return margin, slice_str(cs, text_start, #cs):gsub("%s+$", "")
end
M._split_margin = split_margin

--- Extract a label token from a slice of margin chars, stripping dashes,
--- spaces, and optional square brackets. Returns nil when empty.
---@param cs string[]
---@param a integer
---@param b integer
---@return string|nil
local function extract_label(cs, a, b)
  local buf = {}
  for i = a, b do
    local ch = cs[i]
    if ch and ch ~= "─" and ch ~= " " and not BOX[ch] then
      buf[#buf + 1] = ch
    end
  end
  local raw = table.concat(buf)
  if raw == "" then
    return nil
  end
  raw = raw:gsub("^%[", ""):gsub("%]$", "")
  return raw ~= "" and raw or nil
end

--- Find the end column (inclusive) of a label + optional closing bracket
--- starting at `col` inside `cs` up to `c_end`.
---@param cs string[]
---@param col integer
---@param c_end integer
---@return integer next_col (first dash/box/space after the label)
local function skip_label(cs, col, c_end)
  local i = col
  while i <= c_end do
    local ch = cs[i]
    if not ch or ch == "─" or ch == " " or BOX[ch] then
      break
    end
    i = i + 1
  end
  return i
end

--- True if a label string is considered a HEAD (trunk) label: uppercase
--- letters (e.g. "HEAD", "H", "ACT", "[HEAD]").
---@param lbl string|nil
---@return boolean
local function is_head_label(lbl)
  if not lbl or lbl == "" then
    return false
  end
  local clean = lbl:gsub("^%[", ""):gsub("%]$", "")
  return clean:match("%a") ~= nil and clean == clean:upper()
end

--- Peel one band recursively from rows[r_start..r_end], margin columns [c_start..c_end].
---@param rows { line_index: integer, margin: string[], text: string }[]
---@param c_start integer
---@param c_end integer
---@param nested boolean
---@return discourse.ss.TreeLeaf|discourse.ss.TreeGroup
local function peel(rows, c_start, c_end, nested)
  if #rows == 1 then
    local r = rows[1]
    local lbl = (c_start <= c_end) and extract_label(r.margin, c_start, c_end) or nil
    return { kind = "leaf", line_index = r.line_index, text = r.text, tag = lbl }
  end

  -- Advance past columns that are entirely spaces across all rows.
  -- Do NOT skip columns containing "─" mixed with " " because "─" vs " "
  -- in col 1 is the trunk lead-in signal of a subordinate band!
  while c_start <= c_end do
    local all_space = true
    local all_dash_or_space = true
    for _, r in ipairs(rows) do
      local ch = r.margin[c_start] or " "
      if ch ~= " " then
        all_space = false
      end
      if ch ~= " " and ch ~= "─" then
        all_dash_or_space = false
      end
    end
    if all_space then
      c_start = c_start + 1
    elseif all_dash_or_space then
      -- Only advance past a pure dash+space column if no later row has a
      -- corner at c_start+1 (which would mean this column IS the lead-in).
      local has_next_corner_or_junc = false
      for _, r in ipairs(rows) do
        local c0 = r.margin[c_start] or " "
        local c1 = (c_start + 1 <= c_end) and (r.margin[c_start + 1] or " ") or " "
        if c0 == " " and (CORNER[c1] or c1 == "│") then
          has_next_corner_or_junc = true
        elseif c0 == "─" and (JUNCTION[c1] or (c1 ~= "─" and c1 ~= " " and not BOX[c1])) then
          has_next_corner_or_junc = true
        end
      end
      if has_next_corner_or_junc then
        break
      end
      c_start = c_start + 1
    else
      break
    end
  end

  if c_start > c_end then
    -- Fallback: equal group of leaves.
    local kids = {}
    for _, r in ipairs(rows) do
      kids[#kids + 1] = { kind = "leaf", line_index = r.line_index, text = r.text }
    end
    return { kind = "group", children = kids }
  end

  -- Detect whether this band is subordinate or equal (coord).
  local has_junc = false
  local has_lead_dash = false
  local has_corner_at_0 = false
  local has_corner_at_1 = false
  local has_label_at_0 = false
  for _, r in ipairs(rows) do
    local c0 = r.margin[c_start] or " "
    local c1 = (c_start + 1 <= c_end) and (r.margin[c_start + 1] or " ") or " "
    if JUNCTION[c0] or JUNCTION[c1] then
      has_junc = true
    end
    if CORNER[c0] then
      has_corner_at_0 = true
    end
    if c0 == " " and CORNER[c1] then
      has_corner_at_1 = true
    end
    if c0 == "─" then
      has_lead_dash = true
    end
    if not BOX[c0] and c0 ~= " " then
      has_label_at_0 = true
    end
  end

  local is_sub = false
  local lead = 0
  if not nested then
    if has_junc or (has_lead_dash and has_corner_at_1) or (has_lead_dash and not has_corner_at_0) then
      is_sub = true
      lead = 1
    end
  else
    if has_junc or (has_label_at_0 and has_corner_at_0) then
      is_sub = true
      lead = 0
    end
  end

  -- Identify anchor rows and extract outer labels + minimum outer band end.
  local anchors = {} -- { row_idx = integer, kind = "coord"|"trunk"|"support", label = string|nil }
  local head_pos = nil
  local head_label = nil
  local support_label = nil
  local outer_end = c_start + lead + 1 -- minimum exclusive-minus-1: inclusive end

  if not is_sub then
    -- Equal / coord band: corners at c_start.
    -- A label starting at c_start + 2 belongs to an INNER subordinate band
    -- (NOT this coord band) whenever another row starts a corner/bar at
    -- c_start + 2 or when the token itself is an uppercase HEAD label.
    local inner_starts_at_2 = false
    for _, r in ipairs(rows) do
      local c2 = (c_start + 2 <= c_end) and (r.margin[c_start + 2] or " ") or " "
      if CORNER[c2] or JUNCTION[c2] or c2 == "│" then
        inner_starts_at_2 = true
        break
      end
    end
    for ri, r in ipairs(rows) do
      local c0 = r.margin[c_start] or " "
      if CORNER[c0] then
        local lbl = nil
        local lbl_start = c_start + 2
        if not inner_starts_at_2 and lbl_start <= c_end and r.margin[lbl_start]
          and r.margin[lbl_start] ~= "─" and r.margin[lbl_start] ~= " "
          and not BOX[r.margin[lbl_start]] then
          local nxt = skip_label(r.margin, lbl_start, c_end)
          local cand = extract_label(r.margin, lbl_start, nxt - 1)
          if cand and not is_head_label(cand) then
            lbl = cand
            if nxt > outer_end then
              outer_end = nxt
            end
          end
        end
        if lbl and not support_label then
          support_label = lbl
        end
        anchors[#anchors + 1] = { row_idx = ri, kind = "coord", label = lbl }
      end
    end
    if c_start + 1 > outer_end then
      outer_end = c_start + 1
    end
  else
    -- Subordinate band: classify each row as trunk, support, or non-anchor.
    local jcol = c_start + lead
    for ri, r in ipairs(rows) do
      local c0 = r.margin[c_start] or " "
      local cj = r.margin[jcol] or " "
      local is_trunk = false
      local is_supp = false
      if not nested then
        if c0 == "─" then
          is_trunk = true
        elseif c0 == " " and CORNER[cj] then
          is_supp = true
        end
      else
        if CORNER[c0] then
          is_supp = true
        elseif JUNCTION[c0] or (not BOX[c0] and c0 ~= " ") then
          is_trunk = true
        end
      end

      if is_trunk then
        local lbl = nil
        local e = jcol + 1
        if not JUNCTION[cj] then
          local nxt = skip_label(r.margin, jcol, c_end)
          lbl = extract_label(r.margin, jcol, nxt - 1)
          e = nxt -- needs at least 1 trailing dash at nxt
        end
        if e > outer_end then
          outer_end = e
        end
        head_label = head_label or lbl
        anchors[#anchors + 1] = { row_idx = ri, kind = "trunk", label = lbl }
        head_pos = #anchors
      elseif is_supp then
        local lbl = nil
        local e = jcol + 1
        local lbl_start = jcol + 2
        if lbl_start <= c_end and r.margin[lbl_start] and r.margin[lbl_start] ~= "─"
          and r.margin[lbl_start] ~= " " and not BOX[r.margin[lbl_start]] then
          local nxt = skip_label(r.margin, lbl_start, c_end)
          lbl = extract_label(r.margin, lbl_start, nxt - 1)
          e = nxt -- needs at least 1 trailing dash at nxt
        end
        if e > outer_end then
          outer_end = e
        end
        support_label = support_label or lbl
        anchors[#anchors + 1] = { row_idx = ri, kind = "support", label = lbl }
      end
    end
  end

  if #anchors == 0 then
    -- No corners/trunk found at c_start: fall back to leaves.
    local kids = {}
    for _, r in ipairs(rows) do
      kids[#kids + 1] = { kind = "leaf", line_index = r.line_index, text = r.text }
    end
    return { kind = "group", children = kids }
  end

  -- Determine inner split_col: first column >= outer_end where ANY row has a
  -- non-fill glyph (box char other than ─, or label char).
  local split_col = c_end + 1
  for col = outer_end, c_end do
    local found = false
    for _, r in ipairs(rows) do
      local ch = r.margin[col] or " "
      if ch ~= "─" and ch ~= " " then
        found = true
        break
      end
    end
    if found then
      split_col = col
      break
    end
  end

  -- Also check: if an anchor row has NO non-anchor rows, split_col stays clean.
  -- Check if we mistakenly skipped past a label that starts RIGHT at outer_end
  -- because there was a trailing dash column right before it: outer_end is
  -- already the trailing dash column, so any inner label starting after that
  -- dash is caught immediately.

  -- Partition rows[1..#rows] into child slices around anchor rows.
  local slices = {}
  for a_idx = 1, #anchors do
    local start_r = anchors[a_idx].row_idx
    local end_r = (a_idx < #anchors) and (anchors[a_idx + 1].row_idx - 1) or #rows
    -- Any row strictly before anchors[1] belongs to child 1 (support-above).
    if a_idx == 1 and start_r > 1 then
      start_r = 1
    end
    local sub = {}
    for ri = start_r, end_r do
      sub[#sub + 1] = rows[ri]
    end
    slices[a_idx] = sub
  end

  -- Refine boundary between consecutive anchors a_idx and a_idx+1 when
  -- non-anchor rows sit between them and the inner band starts a support-above
  -- corner ("┌") for anchor a_idx+1.
  for a_idx = 1, #anchors - 1 do
    local s_cur = slices[a_idx]
    local s_nxt = slices[a_idx + 1]
    while #s_cur > 1 and split_col <= c_end do
      local tail = s_cur[#s_cur]
      local ch = tail.margin[split_col] or " "
      local nxt_ch = s_cur[#s_cur] and tail.margin[split_col + 1] or " "
      -- A non-anchor row whose inner column starts with "┌" (or " ┌") opens
      -- a support-above subtree belonging to the NEXT anchor.
      if ch == "┌" or (ch == " " and nxt_ch == "┌") then
        table.remove(s_cur)
        table.insert(s_nxt, 1, tail)
      else
        break
      end
    end
  end

  local children = {}
  for a_idx = 1, #anchors do
    children[a_idx] = peel(slices[a_idx], split_col, c_end, true)
  end

  return {
    kind = "group",
    children = children,
    head_index = head_pos,
    head_label = head_label,
    support_label = support_label,
  }
end

--- Parse buffer lines into a forest of top-level TreeLeaf / TreeGroup nodes
--- (plus blank lines preserved as holes). Contiguous margined blocks are
--- peeled as complete nested constituency trees; unmargined lines are leaves.
---@param lines string[]
---@return { nodes: (discourse.ss.TreeLeaf|discourse.ss.TreeGroup)[], total_lines: integer }
function M.parse(lines)
  local nodes = {}
  local i, n = 1, #lines
  while i <= n do
    local line = lines[i]
    if line:match("^%s*$") then
      i = i + 1
    else
      local margin, text = split_margin(line)
      if not margin then
        nodes[#nodes + 1] = { kind = "leaf", line_index = i, text = text }
        i = i + 1
      else
        -- Collect the contiguous block of margined lines.
        local block = {}
        local max_w = 0
        while i <= n and not lines[i]:match("^%s*$") do
          local m, t = split_margin(lines[i])
          if not m then
            break
          end
          if #m > max_w then
            max_w = #m
          end
          block[#block + 1] = { line_index = i, margin = m, text = t }
          i = i + 1
        end
        -- Check whether the block contains multiple sibling top-level groups
        -- separated by a closing "└" at col 0 followed by a new "┌" at col 0.
        local sub_blocks = {}
        local cur = {}
        local function is_new_block_start(prev, curr)
          if not prev or not curr then
            return false
          end
          local pc0 = prev.margin[1] or " "
          local cc0 = curr.margin[1] or " "
          -- Only split when previous line closed a coord group at col 0 AND
          -- current line opens a brand-new coord group at col 0 (no inner bar).
          return pc0 == "└" and cc0 == "┌"
        end
        for bi, r in ipairs(block) do
          if #cur > 0 and is_new_block_start(block[bi - 1], r) then
            sub_blocks[#sub_blocks + 1] = cur
            cur = {}
          end
          cur[#cur + 1] = r
        end
        if #cur > 0 then
          sub_blocks[#sub_blocks + 1] = cur
        end
        for _, sb in ipairs(sub_blocks) do
          local w = 0
          for _, r in ipairs(sb) do
            if #r.margin > w then
              w = #r.margin
            end
          end
          for _, r in ipairs(sb) do
            while #r.margin < w do
              r.margin[#r.margin + 1] = "─"
            end
          end
          nodes[#nodes + 1] = peel(sb, 1, w, false)
        end
      end
    end
  end
  return { nodes = nodes, total_lines = n }
end

-- ── Structural operations (subgroup-preserving!) ──────────────────────

--- Given a forest `nodes` and a line range [first, last], check if the range
--- exactly equals a single existing top-level Group node.
---@param nodes table[]
---@param first integer
---@param last integer
---@return integer|nil node_idx
function M.find_exact_group(nodes, first, last)
  for idx, node in ipairs(nodes) do
    if node.kind == "group" then
      local nf, nl = M.span(node)
      if nf == first and nl == last then
        return idx
      end
    end
  end
  return nil
end

--- Expand [first, last] minimally so it never splits any existing top-level
--- group node in half.
---@param nodes table[]
---@param first integer
---@param last integer
---@return integer exp_first
---@return integer exp_last
function M.expand_to_whole_nodes(nodes, first, last)
  local ef, el = first, last
  local changed = true
  while changed do
    changed = false
    for _, node in ipairs(nodes) do
      local nf, nl = M.span(node)
      if nl >= ef and nf <= el then
        if nf < ef then
          ef = nf
          changed = true
        end
        if nl > el then
          el = nl
          changed = true
        end
      end
    end
  end
  return ef, el
end

--- Wrap all top-level nodes overlapping [first, last] into a new outer Group,
--- preserving every existing subgroup intact inside `children`!
--- If the range already matches a single Group node, returns that Group index
--- without double-wrapping.
---@param nodes table[]
---@param first integer
---@param last integer
---@param opts table|nil { head_index?: integer|nil, head_label?: string|nil, support_label?: string|nil }
---@return integer|nil group_idx index of the resulting group in `nodes`
---@return boolean created true when a new wrapper was created
function M.wrap_range(nodes, first, last, opts)
  opts = opts or {}
  local ef, el = M.expand_to_whole_nodes(nodes, first, last)
  local start_idx, end_idx
  for idx, node in ipairs(nodes) do
    local nf, nl = M.span(node)
    if nl >= ef and nf <= el then
      start_idx = start_idx or idx
      end_idx = idx
    end
  end
  if not start_idx or not end_idx then
    return nil, false
  end
  if start_idx == end_idx and nodes[start_idx].kind == "group" then
    return start_idx, false
  end
  local kids = {}
  for idx = start_idx, end_idx do
    kids[#kids + 1] = nodes[idx]
  end
  local g = {
    kind = "group",
    children = kids,
    head_index = opts.head_index,
    head_label = opts.head_label,
    support_label = opts.support_label,
  }
  for idx = end_idx, start_idx + 1, -1 do
    table.remove(nodes, idx)
  end
  nodes[start_idx] = g
  return start_idx, true
end

--- Unwrap (ungroup) the outer Group at `nodes[idx]`, lifting its children back
--- to top-level (all inner subgroups remain intact!).
---@param nodes table[]
---@param idx integer
---@return boolean ok
function M.unwrap(nodes, idx)
  local g = nodes[idx]
  if not g or g.kind ~= "group" then
    return false
  end
  table.remove(nodes, idx)
  for k = #g.children, 1, -1 do
    table.insert(nodes, idx, g.children[k])
  end
  return true
end

--- Swap head/support roles on a Group node (head-first <-> head-last).
--- For a 2-child group, flips 1 <-> 2. For an n-ary group, mirrors
--- head_index = n + 1 - head_index.
---@param g discourse.ss.TreeGroup
---@return boolean ok
function M.swap_head(g)
  if not g or g.kind ~= "group" or not g.head_index then
    return false
  end
  g.head_index = #g.children + 1 - g.head_index
  return true
end

--- Convert a parsed forest into the legacy parser AST shape ({ roots, lines })
--- so :SSPreview and :SSExport* render directly from Horizontal Tree files.
---@param parsed { nodes: table[], total_lines: integer }
---@return { roots: table[], lines: string[] }
function M.to_ast(parsed)
  local roots = {}
  local lines = {}
  for i = 1, parsed.total_lines do
    lines[i] = ""
  end

  local function convert(node, depth, parent_role, parent_support_lbl)
    if node.kind == "leaf" then
      lines[node.line_index] = node.text
      local tag = node.tag
      if not tag and parent_role == "trunk" then
        tag = parent_support_lbl
      end
      return {
        id = nil,
        tag = tag,
        text = node.text,
        level = depth,
        trunk = (parent_role == "trunk") and false or nil,
        line_index = node.line_index,
        children = {},
      }
    end
    local kids = node.children
    if node.head_index then
      local head_child = kids[node.head_index]
      local head_ast = convert(head_child, depth, "coord", nil)
      head_ast.trunk = true
      head_ast.tag = node.head_label or head_ast.tag
      for k, c in ipairs(kids) do
        if k ~= node.head_index then
          local sup = convert(c, depth + 1, "trunk", node.support_label)
          sup.tag = node.support_label or sup.tag
          sup.trunk = false
          head_ast.children[#head_ast.children + 1] = sup
        end
      end
      -- Sort head's children in source order for stable rendering.
      table.sort(head_ast.children, function(a, b)
        return a.line_index < b.line_index
      end)
      return head_ast
    else
      -- Equal group: return list of siblings (explicit trunk = false)
      local out = {}
      for _, c in ipairs(kids) do
        local child_ast = convert(c, depth, "coord", nil)
        if child_ast.line_index then
          if child_ast.trunk == nil then
            child_ast.trunk = false
          end
          out[#out + 1] = child_ast
        else
          for _, item in ipairs(child_ast) do
            if item.trunk == nil then
              item.trunk = false
            end
            out[#out + 1] = item
          end
        end
      end
      return out
    end
  end

  for _, node in ipairs(parsed.nodes) do
    local res = convert(node, 0, nil, nil)
    if res.kind == nil and res.line_index then
      roots[#roots + 1] = res
    else
      for _, r in ipairs(res) do
        roots[#roots + 1] = r
      end
    end
  end
  return { roots = roots, lines = lines }
end

return M

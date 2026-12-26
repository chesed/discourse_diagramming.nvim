--- Margin writer: emits Horizontal Tree margins (DESIGN.md grammar).
---
--- Pure layout: given per-line structural metadata, produce margin + aligned
--- proposition text. Margin order per line (columns 0-based):
---   0..v-1   filler spaces; column v-1 holds the lead-in glyph ("─" on trunk
---             (head) lines, space on coord/support lines)
---   v         junction glyph (┌ ├ └ ┬ ┴ per role/position; command layer picks)
---   v+1..    "[TAG]" label, immediately after the junction (uniform for all
---             roles — DESIGN.md records the simplification)
---   ..        "─" dash fill pads the margin so every member's text starts at
---             the same column (aligned right, compact left)
---   target    one space, then proposition text
---
--- Nothing here reads the buffer; commands supply depth/role/glyph/tag/text.

local M = {}

---@class discourse.ss.MarginEntry
---@field depth integer structural depth (0-based)
---@field role "coord"|"trunk"|"support"
---@field glyph string|nil junction glyph at column V (nil = no junction)
---@field tag string|nil label token, without brackets
---@field bars integer[]|nil 0-based columns where outer vertical bars pass through
---@field text string proposition text

--- Last margin column used by an entry before dash fill (drives alignment).
---@param entry discourse.ss.MarginEntry
---@return integer
local function margin_end(entry)
  local v = entry.depth + ((entry.role == "trunk") and 1 or 0)
  if entry.tag then
    return v + #entry.tag + 3 -- junction at v; "[..]" occupies v+1 .. v+#tag+2
  end
  return v + 1 -- junction at v; fill starts at v+1
end
M.margin_end = margin_end

--- Compute the aligned 0-based proposition text column for a set of entries.
---@param entries table[] list (may contain nil holes for blank lines)
---@return integer
function M.target(entries)
  local max_end = 0
  for _, e in pairs(entries) do
    if e then
      local me = margin_end(e)
      if me > max_end then
        max_end = me
      end
    end
  end
  return max_end + 2
end

--- Layout one line: margin columns 0..target-1 plus text.
---@param entry discourse.ss.MarginEntry
---@param target integer column (0-based) where proposition text starts
---@return string
function M.layout_line(entry, target)
  local v = entry.depth + ((entry.role == "trunk") and 1 or 0)
  local chars = {}
  for c = 0, target - 1 do
    chars[c + 1] = " "
  end
  if entry.role == "trunk" and v >= 1 then
    chars[v] = "─" -- lead-in at column v-1
  end
  if entry.glyph then
    chars[v + 1] = entry.glyph
  end
  if entry.tag then
    local s = "[" .. entry.tag .. "]"
    for i = 1, #s do
      chars[v + 1 + i] = s:sub(i, i)
    end
  end
  if entry.glyph or entry.tag then
    for c = margin_end(entry), target - 2 do
      chars[c + 1] = "─"
    end
  end
  -- Pass-through vertical continuators (never overwrite trunk/junction/tag).
  if entry.bars then
    for _, col in ipairs(entry.bars) do
      if col >= 0 and col < target - 1 and chars[col + 1] == " " then
        chars[col + 1] = "│"
      end
    end
  end
  -- column target-1 stays a space: the single gap before text
  return table.concat(chars) .. (entry.text or "")
end

--- Layout every line of a group (or buffer), aligning all text columns.
---@param entries discourse.ss.MarginEntry[]
---@return string[]
function M.relayout(entries)
  local target = M.target(entries)
  local out = {}
  for _, e in ipairs(entries) do
    out[#out + 1] = M.layout_line(e, target)
  end
  return out
end

return M
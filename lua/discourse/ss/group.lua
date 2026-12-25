--- Structural grouping operations: the bottom-up, Biblearc-style build.
---
--- The semantic-diagramming flow is bottom-up: units first, grouping later.
--- These operations let the structure emerge: select the lines that form a
--- constituent, apply a relationship, and the buffer re-shapes itself (one
--- undo step): an empty grouping line `[Tag]` is inserted above the
--- selection and the selection is indented per the relationship's attach
--- rule (taxonomy: relation `attach` > category `attach` > default).
---
--- Attach rules (see discourse.taxonomy.attach_for):
---   * "child-of-previous": header at the anchor's level, selection one
---     level under the header (selection hangs off the anchor via the group)
---   * "sibling": header and selection stay at the anchor's level (no
---     nesting — coordinate relations)
---   * "root": header at column 0, selection one level under it
---
--- The anchor is the last non-blank line before the selection; a selection
--- starting a block has no anchor (treated as column 0).

local taxonomy = require("discourse.taxonomy")

local M = {}

--- Indent step used by the grouping operations.
M.STEP = 3

--- Leading-whitespace width of a line.
---@param line string
---@return integer
local function indent_of(line)
  return #(line or ""):match("^ *")
end

--- Pure: compute the new buffer lines after grouping rows [first, last]
--- (1-based inclusive) under `attach`. Returns a table with:
---   lines      — the full new line list (header inserted above selection)
---   header_row — 1-based row of the inserted header, or nil
---   warn       — string|nil advisory (e.g. non-binary selection)
---@param lines string[] full buffer lines
---@param first integer 1-based inclusive
---@param last integer 1-based inclusive
---@param attach string "root"|"sibling"|"child-of-previous"
---@return { lines: string[], header_row: integer|nil, warn: string|nil }
function M.compute(lines, first, last, attach)
  local step = M.STEP
  local n_sel = last - first + 1
  local warn
  if n_sel > 2 then
    warn = ("grouped %d lines (Biblearc groups are usually binary)"):format(n_sel)
  end

  -- Anchor: last non-blank line before the selection.
  local anchor_indent = nil
  for i = first - 1, 1, -1 do
    if (lines[i] or ""):match("%S") then
      anchor_indent = indent_of(lines[i])
      break
    end
  end

  local header_indent, sel_indent
  if anchor_indent == nil then
    -- Selection starts a block: nothing precedes it; root-level group.
    header_indent, sel_indent = 0, step
  elseif attach == "root" then
    header_indent, sel_indent = 0, step
  elseif attach == "sibling" then
    header_indent, sel_indent = anchor_indent, anchor_indent
  else -- child-of-previous: anchor → group node → selection
    header_indent, sel_indent = anchor_indent + step, anchor_indent + 2 * step
  end

  local out = {}
  for i = 1, first - 1 do
    out[#out + 1] = lines[i] or ""
  end
  out[#out + 1] = string.rep(" ", header_indent) .. "[__TAG__]"
  local header_row = #out
  for i = first, last do
    local line = lines[i] or ""
    out[#out + 1] = string.rep(" ", sel_indent) .. line:match("^%s*(.*)$")
  end
  for i = last + 1, #lines do
    out[#out + 1] = lines[i] or ""
  end
  return { lines = out, header_row = header_row, warn = warn }
end

--- Pure: undo one grouping level: drop a directly-preceding empty grouping
--- header and dedent the selection by one step. Returns the new lines.
---@param lines string[]
---@param first integer
---@param last integer
---@return string[]
function M.compute_ungroup(lines, first, last)
  local step = M.STEP
  local above = lines[first - 1] or ""
  local drop_header = above:match("^%s*%[[%w_%-%]]+%s*$") ~= nil
  local copy_upto = drop_header and first - 2 or first - 1

  local out = {}
  for i = 1, copy_upto do
    out[#out + 1] = lines[i] or ""
  end
  for i = first, last do
    local line = lines[i] or ""
    local ind = indent_of(line)
    out[#out + 1] = string.rep(" ", math.max(0, ind - step)) .. line:match("^%s*(.*)$")
  end
  for i = last + 1, #lines do
    out[#out + 1] = lines[i] or ""
  end
  return out
end

--- Group the visual selection (marks '< '> ) under the picked relationship.
---@param cmd table|nil user-command object (ranged invocation)
function M.pick_and_group(cmd)
  taxonomy.ensure()
  local picker = require("discourse.ss.picker")
  local first, last = M.selection_range(cmd)
  picker.select_relation(function(tag)
    M.apply_group(0, first, last, tag)
  end, nil)
end

--- Ungroup the visual selection (marks '< '> ) / cursor line.
---@param cmd table|nil user-command object (ranged invocation)
function M.ungroup_current(cmd)
  local first, last = M.selection_range(cmd)
  M.apply_ungroup(0, first, last)
end

--- Group rows [first, last] of buffer `bufnr` under `tag`.
---@param bufnr integer
---@param first integer
---@param last integer
---@param tag string
---@return boolean ok
function M.apply_group(bufnr, first, last, tag)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local rel = taxonomy.find_relationship(tag)
  local attach = taxonomy.attach_for(rel)
  local res = M.compute(lines, first, last, attach)
  if res.warn then
    vim.notify(("discourse: %s"):format(res.warn), vim.log.levels.INFO)
  end
  -- tag the placeholder header
  res.lines[res.header_row] = res.lines[res.header_row]:gsub("%[__TAG__%]", "[" .. tag .. "]")
  -- replace only the affected rows (old [first..last]) with the new segment
  local n_sel = last - first + 1
  local seg = {}
  for i = first, res.header_row + n_sel do
    seg[#seg + 1] = res.lines[i]
  end
  local end_len = #(lines[last] or "")
  vim.api.nvim_buf_set_text(bufnr, first - 1, 0, last - 1, end_len, seg)
  return true
end

--- Ungroup rows [first, last] of buffer `bufnr`.
---@param bufnr integer
---@param first integer
---@param last integer
---@return boolean ok
function M.apply_ungroup(bufnr, first, last)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local out = M.compute_ungroup(lines, first, last)
  -- replace only the affected rows: the dedented selection segment
  local above = lines[first - 1] or ""
  local drop_header = above:match("^%s*%[[%w_%-%]]+%s*$") ~= nil
  local copy_upto = drop_header and first - 2 or first - 1
  local seg = {}
  for i = copy_upto + 1, copy_upto + (last - first + 1) do
    seg[#seg + 1] = out[i]
  end
  local last_len = #(lines[last] or "")
  -- when the header row is dropped, the replacement starts one row earlier
  local start_row = drop_header and (first - 2) or (first - 1)
  vim.api.nvim_buf_set_text(bufnr, start_row, 0, last - 1, last_len, seg)
  return true
end

--- Resolve the visual selection marks to a row range (1-based inclusive),
--- falling back to the cursor line. A user-command range (cmd.line1/line2,
--- e.g. from `:2,3SSGroup` in select mode) wins when present.
---@param cmd table|nil user-command object (has line1/line2 when ranged)
---@return integer first
---@return integer last
function M.selection_range(cmd)
  if cmd and cmd.line1 and cmd.line1 > 0 and (cmd.line2 or 0) >= cmd.line1 then
    return cmd.line1, cmd.line2
  end
  local mode = vim.fn.mode()
  if mode:match("[vV\022]") then
    return vim.fn.line("'<"), vim.fn.line("'>")
  end
  local row = vim.fn.line(".")
  return row, row
end

return M
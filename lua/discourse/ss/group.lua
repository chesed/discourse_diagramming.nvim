--- Grouping commands: adjust per-line structure, then re-emit margins
--- through discourse.ss.writer (Horizontal Tree grammar, DESIGN.md).
--- Every mutation is one buffer write = one undo entry.
---
--- Modes:
---   equal       selection becomes an equal-prominence group (coord corners)
---   head-first  first selected line is the trunk (head), rest support below
---   head-last   last selected line is the trunk, rest support above
---   ungroup     selection moves one level out
---   swap        exchange head/support roles & depths between selection ends
---   refresh     re-emit all margins from the parsed structure

local parser = require("discourse.ss.parser")
local taxonomy = require("discourse.taxonomy")
local writer = require("discourse.ss.writer")

local M = {}

---@class discourse.ss.GroupEntry
---@field depth integer
---@field role "coord"|"trunk"|"support"
---@field glyph string|nil
---@field tag string|nil
---@field bars integer[]|nil
---@field text string
---@field has_margin boolean

--- True when a raw source line already carries Horizontal Tree box glyphs.
---@param line string|nil
---@return boolean
local function line_has_margin(line)
  if not line then
    return false
  end
  local run = parser._scan_margin(line)
  return run:find("┌", 1, true) ~= nil
    or run:find("└", 1, true) ~= nil
    or run:find("├", 1, true) ~= nil
    or run:find("┐", 1, true) ~= nil
    or run:find("┘", 1, true) ~= nil
    or run:find("┤", 1, true) ~= nil
    or run:find("┬", 1, true) ~= nil
    or run:find("┴", 1, true) ~= nil
    or run:find("┼", 1, true) ~= nil
    or run:find("─", 1, true) ~= nil
    or run:find("│", 1, true) ~= nil
end
M._line_has_margin = line_has_margin

--- Per-line structure entries for the whole buffer, in file order.
--- Blank lines are nil holes.
---@param bufnr integer
---@return table[] entries
function M.entries(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local res = parser.parse(lines)
  local by_line = {}
  local function walk(nodes, depth, parent_role)
    for _, n in ipairs(nodes) do
      local role = "coord"
      if n.trunk then
        role = "trunk"
      elseif parent_role == "trunk" then
        role = "support"
      end
      by_line[n.line_index] = {
        depth = depth,
        role = role,
        tag = n.tag,
        text = n.text or "",
        has_margin = line_has_margin(lines[n.line_index]),
      }
      walk(n.children, depth + 1, role)
    end
  end
  walk(res.roots, 0, nil)

  local entries = {}
  for i = 1, #lines do
    entries[i] = by_line[i]
  end
  return entries
end

--- Corner glyph for a member of an equal-prominence group.
---@param index integer 1-based position among the group's coord members
---@param total integer
---@return string
local function coord_glyph(index, total)
  if total <= 1 or index == 1 then
    return "┌"
  end
  if index == total then
    return "└"
  end
  return "├"
end

--- Corner glyph for support members of a subordinate group.
---@param index integer position among support members (file order)
---@param total integer
---@param below boolean supports sit below their trunk
---@return string
local function support_glyph(index, total, below)
  if total == 1 then
    return below and "└" or "┌"
  end
  if index == 1 then
    return "┌"
  end
  if index == total then
    return "└"
  end
  return "├"
end

--- Junction glyph for a trunk line:
---   ┬ supports below only
---   ┴ supports above only
---   ┤ supports both above and below
---@param has_above boolean
---@param has_below boolean
---@return string
local function trunk_glyph(has_above, has_below)
  if has_above and has_below then
    return "┤"
  end
  if has_above then
    return "┴"
  end
  return "┬"
end

--- Recompute junction glyphs and vertical pass-through bars over [first_idx, last_idx].
---@param entries table[]
---@param first_idx integer
---@param last_idx integer
local function recompute_glyphs(entries, first_idx, last_idx)
  for idx = first_idx, last_idx do
    if entries[idx] then
      entries[idx].bars = nil
    end
  end

  local coord_run = {}
  local function flush_coord()
    local total = #coord_run
    for pos, i in ipairs(coord_run) do
      if entries[i] then
        entries[i].glyph = coord_glyph(pos, total)
      end
    end
    coord_run = {}
  end

  local support_run = {}
  local function flush_support()
    local total = #support_run
    if total == 0 then
      return
    end
    local s_first = support_run[1]
    local s_last = support_run[total]
    local s_depth = entries[s_first] and entries[s_first].depth or 0
    -- Orient toward the nearest trunk at shallower depth (preferring one above).
    local below = false
    for j = s_first - 1, first_idx, -1 do
      local e = entries[j]
      if not e or e.depth < s_depth - 1 then
        break
      end
      if e.role == "trunk" and e.depth < s_depth then
        below = true
        break
      end
    end
    if not below then
      local above_found = false
      for j = s_last + 1, last_idx do
        local e = entries[j]
        if not e or e.depth < s_depth - 1 then
          break
        end
        if e.role == "trunk" and e.depth < s_depth then
          above_found = true
          break
        end
      end
      below = not above_found
    end
    for pos, i in ipairs(support_run) do
      if entries[i] then
        entries[i].glyph = support_glyph(pos, total, below)
      end
    end
    support_run = {}
  end

  for idx = first_idx, last_idx do
    local e = entries[idx]
    local active = e and (e.has_margin or nil)
    if e and e.role == "coord" and e.has_margin then
      coord_run[#coord_run + 1] = idx
    else
      flush_coord()
    end
    if e and e.role == "support" and e.has_margin then
      support_run[#support_run + 1] = idx
    else
      flush_support()
    end
    if not active then
      flush_coord()
      flush_support()
    end
  end
  flush_coord()
  flush_support()

  -- Trunk junctions: look both above and below for supports at deeper depth.
  for idx = first_idx, last_idx do
    local e = entries[idx]
    if e and e.role == "trunk" then
      local has_above, has_below = false, false
      for j = idx - 1, first_idx, -1 do
        local p = entries[j]
        if not p or p.depth <= e.depth then
          break
        end
        if p.role == "support" then
          has_above = true
          break
        end
      end
      for j = idx + 1, last_idx do
        local n = entries[j]
        if not n or n.depth <= e.depth then
          break
        end
        if n.role == "support" then
          has_below = true
          break
        end
      end
      e.glyph = trunk_glyph(has_above, has_below)
    end
  end

  -- Pass-through vertical bars (│): for each depth column that appears on
  -- two lines i < j with no shallower-or-equal sibling breaking it, mark
  -- intermediate deeper lines with a continuator at that column.
  local last_seen = {}
  for idx = first_idx, last_idx do
    local e = entries[idx]
    if e then
      local col = e.depth + ((e.role == "trunk") and 1 or 0)
      local prev = last_seen[e.depth]
      if prev and idx - prev > 1 then
        local all_deeper = true
        for k = prev + 1, idx - 1 do
          local mid = entries[k]
          if not mid or mid.depth <= e.depth then
            all_deeper = false
            break
          end
        end
        if all_deeper then
          for k = prev + 1, idx - 1 do
            local mid = entries[k]
            if mid then
              mid.bars = mid.bars or {}
              mid.bars[#mid.bars + 1] = col
            end
          end
        end
      end
      last_seen[e.depth] = idx
      -- Clear any deeper active spans when returning to a shallower depth.
      for d in pairs(last_seen) do
        if d > e.depth then
          last_seen[d] = nil
        end
      end
    else
      last_seen = {}
    end
  end
end

--- Re-emit entries that either belong to `emit_set` or already carry a margin
--- glyph, keeping every emitted line aligned to a single text column.
---@param bufnr integer
---@param entries table[]
---@param total_lines integer
---@param emit_set table<integer, boolean>
local function emit_buffer(bufnr, entries, total_lines, emit_set)
  local active = {}
  for i = 1, total_lines do
    if emit_set[i] and entries[i] then
      entries[i].has_margin = true
      active[#active + 1] = entries[i]
    end
  end
  local target = writer.target(active)
  local out = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for i = 1, total_lines do
    if emit_set[i] and entries[i] then
      out[i] = writer.layout_line(entries[i], target)
    end
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, out)
end

--- Find the contiguous run of margined lines containing [first, last], so
--- edits inside a diagram keep neighboring diagram lines aligned too.
---@param entries table[]
---@param total_lines integer
---@param first integer
---@param last integer
---@return integer run_first, integer run_last
local function margin_block_bounds(entries, total_lines, first, last)
  local rf, rl = first, last
  while rf > 1 and entries[rf - 1] and entries[rf - 1].has_margin do
    rf = rf - 1
  end
  while rl < total_lines and entries[rl + 1] and entries[rl + 1].has_margin do
    rl = rl + 1
  end
  return rf, rl
end

--- Apply a grouping mode to rows [first, last] (1-based inclusive) of `bufnr`.
---@param bufnr integer
---@param first integer
---@param last integer
---@param mode "equal"|"head-first"|"head-last"|"ungroup"|"swap"|"refresh"
---@return boolean ok
function M.apply(bufnr, first, last, mode)
  local entries = M.entries(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local total = #lines

  if mode == "refresh" then
    -- Repair and re-emit every margined line (or all lines if none yet).
    local any_margin = false
    for i = 1, total do
      if entries[i] and entries[i].has_margin then
        any_margin = true
        break
      end
    end
    local emit_set = {}
    for i = 1, total do
      if entries[i] and (not any_margin or entries[i].has_margin) then
        emit_set[i] = true
      end
    end
    if not next(emit_set) then
      return false
    end
    recompute_glyphs(entries, 1, total)
    emit_buffer(bufnr, entries, total, emit_set)
    return true
  end

  local sel = {}
  for i = first, last do
    sel[#sel + 1] = i
  end
  local min_depth = math.huge
  for _, i in ipairs(sel) do
    local e = entries[i]
    if e and e.depth < min_depth then
      min_depth = e.depth
    end
  end
  if min_depth == math.huge then
    return false
  end

  if mode == "equal" then
    for _, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = min_depth
        entries[i].role = "coord"
        entries[i].has_margin = true
      end
    end
  elseif mode == "head-first" then
    for k, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = (k == 1) and min_depth or (min_depth + 1)
        entries[i].role = (k == 1) and "trunk" or "support"
        entries[i].has_margin = true
      end
    end
  elseif mode == "head-last" then
    for k, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = (k == #sel) and min_depth or (min_depth + 1)
        entries[i].role = (k == #sel) and "trunk" or "support"
        entries[i].has_margin = true
      end
    end
  elseif mode == "ungroup" then
    for _, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = math.max(0, entries[i].depth - 1)
        entries[i].role = "coord"
        entries[i].has_margin = true
      end
    end
  elseif mode == "swap" then
    -- Exchange head/support roles AND depths between the selection's end lines
    -- so head-first <-> head-last is perfectly symmetric.
    local a, b = entries[sel[1]], entries[sel[#sel]]
    if a and b then
      a.role, b.role = b.role, a.role
      a.depth, b.depth = b.depth, a.depth
      a.has_margin, b.has_margin = true, true
    end
  end

  local rf, rl = margin_block_bounds(entries, total, sel[1], sel[#sel])
  recompute_glyphs(entries, rf, rl)

  local emit_set = {}
  for i = rf, rl do
    if entries[i] then
      emit_set[i] = true
    end
  end
  emit_buffer(bufnr, entries, total, emit_set)
  return true
end

--- Apply a taxonomy relationship tag to [first, last] using its attach rule:
---   "root"              -> coord group at depth 0, tag on first line
---   "sibling"           -> coord group at min_depth, tag on first line
---   "child-of-previous" -> head-first subordination, tag on support span
---                          (or on the single line when first == last)
---@param bufnr integer
---@param first integer
---@param last integer
---@param tag string
---@return boolean ok
function M.apply_relation(bufnr, first, last, tag)
  taxonomy.ensure()
  local rel = taxonomy.find_relationship(tag)
  local attach = taxonomy.attach_for(rel)
  local entries = M.entries(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local total = #lines

  local min_depth = math.huge
  for i = first, last do
    if entries[i] and entries[i].depth < min_depth then
      min_depth = entries[i].depth
    end
  end
  if min_depth == math.huge then
    return false
  end

  for i = first, last do
    if entries[i] then
      entries[i].has_margin = true
    end
  end
  if attach == "root" then
    for i = first, last do
      if entries[i] then
        entries[i].depth = 0
        entries[i].role = "coord"
      end
    end
    if entries[first] then
      entries[first].tag = tag
    end
  elseif attach == "sibling" then
    for i = first, last do
      if entries[i] then
        entries[i].depth = min_depth
        entries[i].role = "coord"
      end
    end
    if entries[first] then
      entries[first].tag = tag
    end
  else
    -- child-of-previous (subordinate): head on first line, support below.
    if first == last then
      if entries[first] then
        entries[first].tag = tag
      end
    else
      for i = first, last do
        if entries[i] then
          if i == first then
            entries[i].depth = min_depth
            entries[i].role = "trunk"
          else
            entries[i].depth = min_depth + 1
            entries[i].role = "support"
          end
        end
      end
      if entries[first + 1] then
        entries[first + 1].tag = tag
      end
    end
  end

  local rf, rl = margin_block_bounds(entries, total, first, last)
  recompute_glyphs(entries, rf, rl)
  local emit_set = {}
  for i = rf, rl do
    if entries[i] then
      emit_set[i] = true
    end
  end
  emit_buffer(bufnr, entries, total, emit_set)
  return true
end

--- Resolve the target rows for a command. Visual mode uses the live marks;
--- Normal mode reuses the last visual selection (the marks survive the mode
--- change that typing ":" causes), falling back to the cursor line.
---@return integer first
---@return integer last
function M.selection_range()
  local mode = vim.fn.mode()
  local a = vim.fn.line("'<")
  local b = vim.fn.line("'>")
  local n = vim.api.nvim_buf_line_count(0)
  if mode:match("[vV\022]") then
    return a, b
  end
  if a > 0 and b >= a and b <= n and a <= n then
    return a, b
  end
  local row = vim.fn.line(".")
  return row, row
end

--- Entry point shared by :SSGroup and the configured group keymap.
function M.open_for_selection()
  local first, last = M.selection_range()
  if first == last then
    M.flow_start(0, first)
  else
    M.dialog_open(0, first, last)
  end
end

--- Entry point shared by :SSUngroup and the configured ungroup keymap.
function M.ungroup_current()
  local first, last = M.selection_range()
  M.apply(0, first, last, "ungroup")
end

-- ── single-line grow-flow (j/k) ───────────────────────────────────────
-- :SSGroup on one line enters a flow: j grows the group with the following
-- line, k shrinks it; <CR> confirms, <Esc> restores the pre-flow buffer.

---@type { bufnr: integer, snapshot: string[], first: integer, last: integer }|nil
local flow = nil

local function flow_keys(bufnr, on)
  local opt = { buffer = bufnr, nowait = true }
  if on then
    vim.keymap.set("n", "j", function() M.flow_extend(1) end, opt)
    vim.keymap.set("n", "k", function() M.flow_extend(-1) end, opt)
    vim.keymap.set("n", "<CR>", function() M.flow_confirm() end, opt)
    vim.keymap.set("n", "<Esc>", function() M.flow_cancel() end, opt)
  else
    pcall(vim.keymap.del, "n", "j", opt)
    pcall(vim.keymap.del, "n", "k", opt)
    pcall(vim.keymap.del, "n", "<CR>", opt)
    pcall(vim.keymap.del, "n", "<Esc>", opt)
  end
end

--- Enter the grow-flow at `row` of `bufnr`.
---@param bufnr integer
---@param row integer
function M.flow_start(bufnr, row)
  if flow then
    M.flow_confirm()
  end
  flow = {
    bufnr = bufnr,
    snapshot = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false),
    first = row,
    last = row,
  }
  flow_keys(bufnr, true)
  M.apply(bufnr, flow.first, flow.last, "equal")
  vim.notify(
    "ss group flow: j grows, k shrinks, <CR> confirms, <Esc> cancels",
    vim.log.levels.INFO
  )
end

--- Grow or shrink the flowing group (dir 1 = include next line, -1 = shrink).
---@param dir integer
function M.flow_extend(dir)
  if not flow then
    return
  end
  local n = vim.api.nvim_buf_line_count(flow.bufnr)
  local prev_last = flow.last
  local next_last = flow.last + dir
  if next_last < flow.first then
    next_last = flow.first
  end
  if next_last > n then
    next_last = n
  end
  flow.last = next_last
  M.apply(flow.bufnr, flow.first, flow.last, "equal")
  if next_last < prev_last then
    local lines = vim.api.nvim_buf_get_lines(flow.bufnr, 0, -1, false)
    for idx = next_last + 1, prev_last do
      if flow.snapshot[idx] ~= nil then
        lines[idx] = flow.snapshot[idx]
      end
    end
    vim.api.nvim_buf_set_lines(flow.bufnr, 0, -1, false, lines)
  end
end

--- Leave the flow keeping the current margins.
function M.flow_confirm()
  if not flow then
    return
  end
  flow_keys(flow.bufnr, false)
  flow = nil
end

--- Leave the flow restoring the pre-flow buffer.
function M.flow_cancel()
  if not flow then
    return
  end
  vim.api.nvim_buf_set_lines(flow.bufnr, 0, -1, false, flow.snapshot)
  flow_keys(flow.bufnr, false)
  flow = nil
end

---@return boolean
function M.flow_active()
  return flow ~= nil
end

-- ── float group dialog ─────────────────────────────────────────────────
-- :SSGroup on a range opens a float listing the selection with live margins;
-- h/l demotes/promotes prominence (recomputing roles + glyphs live),
-- j/k moves the visible cursor line, g graduates to the label picker
-- (updating the dialog entry in place), <CR> writes back to the source
-- buffer (aligned across the block), <Esc>/q cancels.

---@type { src: integer, first: integer, last: integer, entries: table[], buf: integer, win: integer, cur: integer }|nil
local dlg = nil

--- Recompute roles (trunk vs support vs coord) for the dialog's selection
--- based on each line's current depth relative to the selection minimum.
local function dialog_recompute()
  if not dlg then
    return
  end
  local min_depth = math.huge
  local max_depth = -1
  for idx = dlg.first, dlg.last do
    local e = dlg.entries[idx]
    if e then
      if e.depth < min_depth then
        min_depth = e.depth
      end
      if e.depth > max_depth then
        max_depth = e.depth
      end
    end
  end
  if min_depth == math.huge then
    return
  end
  local all_equal = (min_depth == max_depth)
  for idx = dlg.first, dlg.last do
    local e = dlg.entries[idx]
    if e then
      e.has_margin = true
      if all_equal then
        e.role = "coord"
      elseif e.depth == min_depth then
        e.role = "trunk"
      else
        e.role = "support"
      end
    end
  end
  recompute_glyphs(dlg.entries, dlg.first, dlg.last)
end

--- Render the dialog buffer from dlg.entries (selection rows only) and sync
--- the visible cursor line to dlg.cur.
local function dialog_render()
  if not dlg then
    return
  end
  dialog_recompute()
  local active = {}
  for idx = dlg.first, dlg.last do
    if dlg.entries[idx] then
      active[#active + 1] = dlg.entries[idx]
    end
  end
  local target = writer.target(active)
  local lines = {}
  for idx = dlg.first, dlg.last do
    local e = dlg.entries[idx]
    lines[#lines + 1] = e and writer.layout_line(e, target) or ""
  end
  local buf = dlg.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  if dlg.win and vim.api.nvim_win_is_valid(dlg.win) then
    local row = math.max(1, math.min(#lines, dlg.cur - dlg.first + 1))
    pcall(vim.api.nvim_win_set_cursor, dlg.win, { row, 0 })
  end
end

--- Open the group dialog over rows [first, last] of `src_buf`.
---@param src_buf integer
---@param first integer
---@param last integer
function M.dialog_open(src_buf, first, last)
  if dlg then
    M.dialog_cancel()
  end
  local entries = M.entries(src_buf)
  dlg = {
    src = src_buf,
    first = first,
    last = last,
    entries = entries,
    cur = first,
    buf = vim.api.nvim_create_buf(false, true),
    win = nil,
  }
  vim.bo[dlg.buf].buftype = "nofile"
  vim.bo[dlg.buf].bufhidden = "wipe"
  vim.bo[dlg.buf].swapfile = false
  local width = math.min(vim.o.columns - 4, 72)
  local height = math.min(vim.o.lines - 4, last - first + 1)
  dlg.win = vim.api.nvim_open_win(dlg.buf, true, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " discourse group (h/l depth, g label, <CR> apply, q cancel) ",
  })
  vim.wo[dlg.win].cursorline = true
  dialog_render()

  local opt = { buffer = dlg.buf, nowait = true }
  vim.keymap.set("n", "j", function() M.dialog_move(1) end, opt)
  vim.keymap.set("n", "k", function() M.dialog_move(-1) end, opt)
  vim.keymap.set("n", "l", function() M.dialog_demote() end, opt)
  vim.keymap.set("n", "h", function() M.dialog_promote() end, opt)
  vim.keymap.set("n", "<CR>", function() M.dialog_confirm() end, opt)
  vim.keymap.set("n", "<Esc>", function() M.dialog_cancel() end, opt)
  vim.keymap.set("n", "q", function() M.dialog_cancel() end, opt)
  vim.keymap.set("n", "g", function() M.dialog_graduate() end, opt)
end

--- Move the dialog cursor line (dir 1/-1) and keep the window cursor synced.
---@param dir integer
function M.dialog_move(dir)
  if not dlg then
    return
  end
  dlg.cur = math.max(dlg.first, math.min(dlg.last, dlg.cur + dir))
  if dlg.win and vim.api.nvim_win_is_valid(dlg.win) then
    pcall(vim.api.nvim_win_set_cursor, dlg.win, { dlg.cur - dlg.first + 1, 0 })
  end
end

--- Raise the cursor line's prominence (decrease depth toward 0).
function M.dialog_promote()
  if not dlg then
    return
  end
  local e = dlg.entries[dlg.cur]
  if e then
    e.depth = math.max(0, e.depth - 1)
    dialog_render()
  end
end

--- Lower the cursor line's prominence (increase depth).
function M.dialog_demote()
  if not dlg then
    return
  end
  local e = dlg.entries[dlg.cur]
  if e then
    e.depth = e.depth + 1
    dialog_render()
  end
end

--- Graduate from the group dialog to the relationship picker, updating the
--- current dialog line's tag in place (source buffer untouched until <CR>).
function M.dialog_graduate()
  if not dlg then
    return
  end
  local picker = require("discourse.ss.picker")
  local target_cur = dlg.cur
  picker.select_relation(function(tag)
    if dlg and dlg.entries[target_cur] then
      dlg.entries[target_cur].tag = tag
      dialog_render()
    end
  end)
end

--- Write the dialog state back to the source buffer (aligned across the
--- containing margin block) and close.
function M.dialog_confirm()
  if not dlg then
    return
  end
  dialog_recompute()
  local src = dlg.src
  local first, last = dlg.first, dlg.last
  local entries = dlg.entries
  local total = vim.api.nvim_buf_line_count(src)
  local rf, rl = margin_block_bounds(entries, total, first, last)
  recompute_glyphs(entries, rf, rl)
  local emit_set = {}
  for i = rf, rl do
    if entries[i] then
      emit_set[i] = true
    end
  end
  emit_buffer(src, entries, total, emit_set)
  M.dialog_close()
end

--- Close the dialog without writing.
function M.dialog_cancel()
  M.dialog_close()
end

local function dialog_close()
  if not dlg then
    return
  end
  local win, buf = dlg.win, dlg.buf
  dlg = nil
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_close, win, true)
  end
  if buf and vim.api.nvim_buf_is_valid(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
end

M.dialog_close = dialog_close

---@return boolean
function M.dialog_active()
  return dlg ~= nil
end

return M

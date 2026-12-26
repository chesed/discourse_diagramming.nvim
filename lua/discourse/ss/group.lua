--- Grouping commands: adjust per-line structure, then re-emit the whole
--- buffer's margins through discourse.ss.writer (Horizontal Tree grammar,
--- DESIGN.md). Every mutation is one buffer write = one undo entry.
---
--- Modes:
---   equal       selection becomes an equal-prominence group (coord corners)
---   head-first  first selected line is the trunk (head), rest support below
---   head-last   last selected line is the trunk, rest support above
---   ungroup     selection moves one level out

local parser = require("discourse.ss.parser")
local writer = require("discourse.ss.writer")

local M = {}

---@class discourse.ss.GroupEntry
---@field depth integer
---@field role "coord"|"trunk"|"support"
---@field glyph string|nil
---@field tag string|nil
---@field text string

--- Per-line structure entries for the whole buffer, in file order.
--- Blank lines pass through as empty text with no structure.
---@param bufnr integer
---@return table[] entries (nil for blank lines), integer[] blank line indexes? no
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
      by_line[n.line_index] = { depth = depth, role = role, tag = n.tag, text = n.text or "" }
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
  if total == 1 then
    return "┌"
  end
  if index == 1 then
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

--- Junction glyph for a trunk line: ┬ when its supports are below, ┴ above.
---@param below boolean
---@return string
local function trunk_glyph(below)
  return below and "┬" or "┴"
end

--- Apply a grouping mode to rows [first, last] (1-based inclusive) of `bufnr`.
---@param bufnr integer
---@param first integer
---@param last integer
---@param mode "equal"|"head-first"|"head-last"|"ungroup"
---@return boolean ok
--- Aligned text column for the whole buffer.
---@param entries table[]
---@return integer
local function writer_target(entries)
  local max_end = 0
  for _, e in pairs(entries) do
    if e then
      local v = e.depth + ((e.role == "trunk") and 1 or 0)
      local me = e.tag and (v + #e.tag + 2) or (v + 1)
      if me > max_end then
        max_end = me
      end
    end
  end
  return max_end + 2
end

function M.apply(bufnr, first, last, mode)
  local entries = M.entries(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  -- structural depths/roles for the selection under the mode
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
      end
    end
  elseif mode == "head-first" then
    for k, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = (k == 1) and min_depth or (min_depth + 1)
        entries[i].role = (k == 1) and "trunk" or "support"
      end
    end
  elseif mode == "head-last" then
    for k, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = (k == #sel) and min_depth or (min_depth + 1)
        entries[i].role = (k == #sel) and "trunk" or "support"
      end
    end
  elseif mode == "ungroup" then
    for _, i in ipairs(sel) do
      if entries[i] then
        entries[i].depth = math.max(0, entries[i].depth - 1)
        entries[i].role = "coord"
      end
    end
  end

  -- junction glyphs within the selection: coord groups by position; support by
  -- position+direction; trunk by support direction
  local coord_run, coord_total = {}, 0
  local function flush_coord()
    for idx, i in ipairs(coord_run) do
      if entries[i] then
        entries[i].glyph = coord_glyph(idx, coord_total)
      end
    end
    coord_run, coord_total = {}, 0
  end
  local support_run, support_total = {}, 0
  local function flush_support()
    if #support_run == 0 then
      return
    end
    -- support glyphs orient toward their trunk: runs after a trunk sit below
    -- it, runs before it sit above
    local below = false
    for j = 1, support_run[1] - 1 do
      local e = entries[j]
      if e and e.role == "trunk" then
        below = true
        break
      end
    end
    for i2, i in ipairs(support_run) do
      if entries[i] then
        entries[i].glyph = support_glyph(i2, support_total, below)
      end
    end
    support_run, support_total = {}, 0
  end
  local function scan_runs(first_idx, last_idx)
    coord_run, coord_total = {}, 0
    support_run, support_total = {}, 0
    for idx = first_idx, last_idx do
      local e = entries[idx]
      if e and e.role == "coord" then
        coord_run[#coord_run + 1] = idx
        coord_total = #coord_run
      else
        flush_coord()
      end
      if e and e.role == "support" then
        support_run[#support_run + 1] = idx
        support_total = #support_run
      else
        flush_support()
      end
    end
    flush_coord()
    flush_support()
  end
  if mode == "swap" then
    -- exchange head/support roles between the selection's end lines
    local a, b = entries[sel[1]], entries[sel[#sel]]
    if a and b then
      a.role, b.role = b.role, a.role
    end
  end
  scan_runs(mode == "refresh" and 1 or sel[1], mode == "refresh" and #lines or sel[#sel])
  for idx, e in pairs(entries) do
    if e and e.role == "trunk" then
      -- trunk junction points toward its supports: ┬ below, ┴ above
      local nxt = entries[idx + 1]
      e.glyph = trunk_glyph(nxt ~= nil and nxt.role == "support" or false)
    end
  end

  -- re-emit only the selection; other lines keep their existing margins
  local out = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local target = writer_target(entries)
  for _, idx in ipairs(sel) do
    if entries[idx] then
      out[idx] = writer.layout_line(entries[idx], target)
    end
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, out)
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

-- ── single-line grow-flow (j/k) ───────────────────────────────────────
-- :SSGroup on one line enters a flow: j grows the group with the following
-- line, k with the previous; <CR> confirms, <Esc> restores the pre-flow
-- buffer. Each keypress re-emits the group margins live.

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

--- Grow or shrink the flowing group (dir 1 = include next line, -1 = previous).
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
    -- shrunk-away lines revert to their pre-flow state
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
-- :SSGroupDialog opens a float listing the selection with live margins;
-- per-line prominence adjusts in-dialog (h/l), j/k moves the cursor line,
-- <CR> writes back, <Esc>/q cancels, g graduates the current line to the
-- label dialog (relationship picker).

---@type { src: integer, first: integer, last: integer, entries: table[], buf: integer, win: integer, cur: integer }|nil
local dlg = nil

--- Render the dialog buffer from dlg.entries (selection rows only).
local function dialog_render()
  if not dlg then
    return
  end
  local lines = {}
  for idx = dlg.first, dlg.last do
    local e = dlg.entries[idx]
    lines[#lines + 1] = e and writer.layout_line(e, writer_target(dlg.entries)) or ""
  end
  local buf = dlg.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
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
  -- coord corners for the selection so the dialog shows the group shape
  local run, total = {}, 0
  for idx = first, last do
    local e = entries[idx]
    if e and e.role == "coord" then
      run[#run + 1] = idx
      total = #run
    else
      for i2, r2 in ipairs(run) do
        if entries[r2] then
          entries[r2].glyph = coord_glyph(i2, total)
        end
      end
      run, total = {}, 0
    end
  end
  for i2, r2 in ipairs(run) do
    if entries[r2] then
      entries[r2].glyph = coord_glyph(i2, total)
    end
  end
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
    title = " discourse group ",
  })
  dialog_render()

  local opt = { buffer = dlg.buf, nowait = true }
  vim.keymap.set("n", "j", function() M.dialog_move(1) end, opt)
  vim.keymap.set("n", "k", function() M.dialog_move(-1) end, opt)
  vim.keymap.set("n", "l", function() M.dialog_promote() end, opt)
  vim.keymap.set("n", "h", function() M.dialog_demote() end, opt)
  vim.keymap.set("n", "<CR>", function() M.dialog_confirm() end, opt)
  vim.keymap.set("n", "<Esc>", function() M.dialog_cancel() end, opt)
  vim.keymap.set("n", "q", function() M.dialog_cancel() end, opt)
  vim.keymap.set("n", "g", function()
    local picker = require("discourse.ss.picker")
    picker.pick({ first_row = dlg.cur, last_row = dlg.cur })
  end, opt)
end

--- Move the dialog cursor line (dir 1/-1).
---@param dir integer
function M.dialog_move(dir)
  if not dlg then
    return
  end
  dlg.cur = math.max(dlg.first, math.min(dlg.last, dlg.cur + dir))
end

--- Raise the cursor line's depth one level (promote).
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

--- Lower the cursor line's depth one level (demote).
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

--- Write the dialog state back to the source buffer and close.
function M.dialog_confirm()
  if not dlg then
    return
  end
  local lines = {}
  for idx = dlg.first, dlg.last do
    local e = dlg.entries[idx]
    lines[#lines + 1] = e and writer.layout_line(e, writer_target(dlg.entries)) or ""
  end
  vim.api.nvim_buf_set_lines(dlg.src, dlg.first - 1, dlg.last, false, lines)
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
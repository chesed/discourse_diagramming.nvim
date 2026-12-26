--- Grouping commands built on the nested Horizontal Tree constituency model
--- (discourse.ss.tree). Grouping and labeling are strictly decoupled:
---   * :SSGroup on a visual range opens the float group dialog (default: equal
---     prominence, inner subgroups preserved untouched). <CR> applies defaults,
---     h/l/= /s adjust prominence, g graduates to the label picker.
---   * :SSGroup on a single line enters the j/k grow-flow: j groups with the
---     next line, k groups with the previous line (expanding cleanly around
---     existing subgroups), <CR> confirms, <Esc> cancels, g graduates to the
---     label picker.
---   * :SSPickRelation (standalone) groups ungrouped lines first, then applies
---     the chosen relationship pair (HEAD uppercase, support lowercase,
---     abbreviated by default per config ss.label_style).

local config = require("discourse.config")
local taxonomy = require("discourse.taxonomy")
local tree = require("discourse.ss.tree")

local M = {}

---@return table
local function render_opts()
  local ss = config.get("ss") or {}
  return { bracket_labels = ss.bracket_labels == true }
end

---@return "abbrev"|"full"
local function label_style()
  local ss = config.get("ss") or {}
  return ss.label_style or "abbrev"
end

---@param line string|nil
---@return boolean
function M._line_has_margin(line)
  return line ~= nil and tree.has_margin(line)
end

--- Apply a grouping mode to rows [first, last] (1-based inclusive) of `bufnr`.
--- Every mutation is one buffer write = one undo entry. Inner subgroups are
--- preserved intact inside the outer group.
---@param bufnr integer
---@param first integer
---@param last integer
---@param mode "equal"|"head-first"|"head-last"|"ungroup"|"swap"|"refresh"
---@return boolean ok
function M.apply(bufnr, first, last, mode)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local parsed = tree.parse(lines)
  local nodes = parsed.nodes
  if #nodes == 0 then
    return false
  end

  if mode == "refresh" then
    local out = tree.render(nodes, parsed.total_lines, render_opts())
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, out)
    return true
  end

  local g_idx
  if mode == "ungroup" then
    g_idx = tree.find_exact_group(nodes, first, last)
    if not g_idx then
      local ef, el = tree.expand_to_whole_nodes(nodes, first, last)
      g_idx = tree.find_exact_group(nodes, ef, el)
    end
    if not g_idx then
      return false
    end
    tree.unwrap(nodes, g_idx)
  else
    g_idx = tree.wrap_range(nodes, first, last)
    if not g_idx then
      return false
    end
    local g = nodes[g_idx]
    if g.kind ~= "group" then
      return false
    end
    if mode == "equal" then
      g.head_index = nil
    elseif mode == "head-first" then
      g.head_index = 1
    elseif mode == "head-last" then
      g.head_index = #g.children
    elseif mode == "swap" then
      if not tree.swap_head(g) then
        return false
      end
    end
  end

  local out = tree.render(nodes, parsed.total_lines, render_opts())
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, out)
  return true
end

--- Apply a taxonomy relationship to rows [first, last] of `bufnr`.
--- For 2+ ungrouped lines, groups them first (preserving any inner subgroups),
--- then sets HEAD (ALL CAPS) / support (lowercase) labels and default head
--- placement per `taxonomy.pair_labels()`.
---@param bufnr integer
---@param first integer
---@param last integer
---@param tag string
---@param opts table|nil { style?: "abbrev"|"full", preserve_head?: boolean }
---@return boolean ok
function M.apply_relation(bufnr, first, last, tag, opts)
  opts = opts or {}
  taxonomy.ensure()
  local rel = taxonomy.find_relationship(tag)
  local pair = taxonomy.pair_labels(rel, opts.style or label_style(), tag)

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local parsed = tree.parse(lines)
  local nodes = parsed.nodes
  if #nodes == 0 then
    return false
  end

  local ef, el = tree.expand_to_whole_nodes(nodes, first, last)
  -- Single ungrouped leaf? Just tag that leaf directly (no group wrapper).
  local single_leaf = nil
  for _, n in ipairs(nodes) do
    local nf, nl = tree.span(n)
    if nf == ef and nl == el and n.kind == "leaf" then
      single_leaf = n
      break
    end
  end
  if single_leaf then
    single_leaf.tag = pair.support_label or pair.head_label or tag
  else
    local g_idx = tree.wrap_range(nodes, ef, el)
    if not g_idx then
      return false
    end
    local g = nodes[g_idx]
    if g.kind ~= "group" then
      return false
    end
    if not (opts.preserve_head and g.head_index ~= nil) then
      if pair.head == "equal" then
        g.head_index = nil
      elseif pair.head == "last" then
        g.head_index = #g.children
      else
        g.head_index = 1
      end
    end
    g.head_label = pair.head_label
    g.support_label = pair.support_label
  end

  local out = tree.render(nodes, parsed.total_lines, render_opts())
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, out)
  return true
end

--- Resolve the target rows for a command. Visual mode uses the live marks;
--- Normal mode reuses the last visual selection (marks survive ":"),
--- falling back to the cursor line.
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

--- Entry point shared by :SSGroup and ss.keymaps.group.
function M.open_for_selection()
  local first, last = M.selection_range()
  if first == last then
    M.flow_start(0, first)
  else
    M.dialog_open(0, first, last)
  end
end

--- Entry point shared by :SSUngroup and ss.keymaps.ungroup.
function M.ungroup_current()
  local first, last = M.selection_range()
  M.apply(0, first, last, "ungroup")
end

-- ── single-line grow-flow (j/k) ───────────────────────────────────────
-- :SSGroup on one line enters grow-flow:
--   j  groups with the next line (downward, expanding around subgroups)
--   k  groups with the previous line (upward, expanding around subgroups)
--   g  confirms the group and graduates to the label picker
--   <CR>  confirms the equal-prominence group
--   <Esc> cancels and restores the pre-flow buffer

---@type { bufnr: integer, snapshot: string[], first: integer, last: integer }|nil
local flow = nil

local function flow_keys(bufnr, on)
  local opt = { buffer = bufnr, nowait = true }
  if on then
    vim.keymap.set("n", "j", function() M.flow_extend(1) end, opt)
    vim.keymap.set("n", "k", function() M.flow_extend(-1) end, opt)
    vim.keymap.set("n", "g", function() M.flow_graduate() end, opt)
    vim.keymap.set("n", "<CR>", function() M.flow_confirm() end, opt)
    vim.keymap.set("n", "<Esc>", function() M.flow_cancel() end, opt)
  else
    pcall(vim.keymap.del, "n", "j", opt)
    pcall(vim.keymap.del, "n", "k", opt)
    pcall(vim.keymap.del, "n", "g", opt)
    pcall(vim.keymap.del, "n", "<CR>", opt)
    pcall(vim.keymap.del, "n", "<Esc>", opt)
  end
end

--- Re-apply the grown range from the pre-flow snapshot so repeated j/k
--- presses always produce ONE clean outer group (never double-wrapped).
local function flow_render()
  if not flow then
    return
  end
  local parsed = tree.parse(flow.snapshot)
  local nodes = parsed.nodes
  if #nodes == 0 then
    return
  end
  flow.first, flow.last = tree.expand_to_whole_nodes(nodes, flow.first, flow.last)
  tree.wrap_range(nodes, flow.first, flow.last)
  local out = tree.render(nodes, parsed.total_lines, render_opts())
  vim.api.nvim_buf_set_lines(flow.bufnr, 0, -1, false, out)
end

--- Enter grow-flow at `row` of `bufnr`.
---@param bufnr integer
---@param row integer
function M.flow_start(bufnr, row)
  if flow then
    M.flow_confirm()
  end
  local snap = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local parsed = tree.parse(snap)
  local ef, el = tree.expand_to_whole_nodes(parsed.nodes, row, row)
  flow = {
    bufnr = bufnr,
    snapshot = snap,
    first = ef,
    last = el,
  }
  flow_keys(bufnr, true)
  flow_render()
  vim.notify(
    "ss group flow: j groups next, k groups prev, g labels, <CR> confirms, <Esc> cancels",
    vim.log.levels.INFO
  )
end

--- Grow the group downward (dir > 0: include next line) or upward (dir < 0:
--- include previous line). Whole subgroups are pulled in atomically.
---@param dir integer
function M.flow_extend(dir)
  if not flow then
    return
  end
  local n = #flow.snapshot
  if dir > 0 then
    if flow.last < n then
      flow.last = flow.last + 1
    end
  elseif dir < 0 then
    if flow.first > 1 then
      flow.first = flow.first - 1
    end
  end
  flow_render()
end

--- Confirm the grown group and immediately open the label picker on it.
function M.flow_graduate()
  if not flow then
    return
  end
  local f, l = flow.first, flow.last
  M.flow_confirm()
  require("discourse.ss.picker").pick({ first_row = f, last_row = l })
end

--- Leave grow-flow keeping the current grouped margins.
function M.flow_confirm()
  if not flow then
    return
  end
  flow_keys(flow.bufnr, false)
  flow = nil
end

--- Leave grow-flow restoring the pre-flow buffer.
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
-- :SSGroup on a visual range (2+ lines) opens a float wrapping the selection
-- into a single outer Group (equal prominence by default, preserving inner
-- subgroups untouched). Keys operate on the outer group's direct children:
--   j / k  move cursor between top-level child units
--   h      make the current child unit the HEAD (others subordinate to it)
--   l      demote the current child unit (make another child head, or equal)
--   =      reset outer group to equal prominence (labels untouched)
--   s      swap head/support roles (head-first <-> head-last)
--   g      graduate to the label picker (updates dialog preview live)
--   <CR>   write the group back to the source buffer and close
--   <Esc>/q  cancel without writing

---@type { src: integer, nodes: table[], total_lines: integer, group_idx: integer, group: discourse.ss.TreeGroup, buf: integer, win: integer, cur: integer }|nil
local dlg = nil

--- Compute the 1-based row inside the float buffer corresponding to child `idx`'s
--- anchor line.
---@param g discourse.ss.TreeGroup
---@param idx integer
---@return integer
local function child_anchor_row(g, idx)
  local child = g.children[idx]
  if not child then
    return 1
  end
  local anchor_li = tree.anchor(child)
  for row, leaf in ipairs(tree.collect_leaves(g)) do
    if leaf.line_index == anchor_li then
      return row
    end
  end
  return 1
end

--- Render the dialog buffer from `dlg.group` and sync the visible cursor.
local function dialog_render()
  if not dlg then
    return
  end
  local lines = tree.render_node_lines(dlg.group, render_opts())
  local buf = dlg.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  if dlg.win and vim.api.nvim_win_is_valid(dlg.win) then
    local row = math.max(1, math.min(#lines, child_anchor_row(dlg.group, dlg.cur)))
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
  local lines = vim.api.nvim_buf_get_lines(src_buf, 0, -1, false)
  local parsed = tree.parse(lines)
  local nodes = parsed.nodes
  local g_idx = tree.wrap_range(nodes, first, last)
  if not g_idx or nodes[g_idx].kind ~= "group" then
    return
  end
  local g = nodes[g_idx]
  dlg = {
    src = src_buf,
    nodes = nodes,
    total_lines = parsed.total_lines,
    group_idx = g_idx,
    group = g,
    cur = 1,
    buf = vim.api.nvim_create_buf(false, true),
    win = nil,
  }
  vim.bo[dlg.buf].buftype = "nofile"
  vim.bo[dlg.buf].bufhidden = "wipe"
  vim.bo[dlg.buf].swapfile = false

  local preview_lines = tree.render_node_lines(g, render_opts())
  local width = math.min(vim.o.columns - 4, 78)
  local height = math.max(1, math.min(vim.o.lines - 4, #preview_lines))
  dlg.win = vim.api.nvim_open_win(dlg.buf, true, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " discourse group (h head, l sub, = equal, s swap, g label, <CR> apply, q cancel) ",
  })
  vim.wo[dlg.win].cursorline = true
  dialog_render()

  local opt = { buffer = dlg.buf, nowait = true }
  vim.keymap.set("n", "j", function() M.dialog_move(1) end, opt)
  vim.keymap.set("n", "k", function() M.dialog_move(-1) end, opt)
  vim.keymap.set("n", "h", function() M.dialog_promote() end, opt)
  vim.keymap.set("n", "l", function() M.dialog_demote() end, opt)
  vim.keymap.set("n", "=", function() M.dialog_equal() end, opt)
  vim.keymap.set("n", "s", function() M.dialog_swap() end, opt)
  vim.keymap.set("n", "g", function() M.dialog_graduate() end, opt)
  vim.keymap.set("n", "<CR>", function() M.dialog_confirm() end, opt)
  vim.keymap.set("n", "<Esc>", function() M.dialog_cancel() end, opt)
  vim.keymap.set("n", "q", function() M.dialog_cancel() end, opt)
end

--- Move between top-level child units inside the dialog (dir 1 / -1).
---@param dir integer
function M.dialog_move(dir)
  if not dlg then
    return
  end
  local n = #dlg.group.children
  dlg.cur = math.max(1, math.min(n, dlg.cur + dir))
  dialog_render()
end

--- Promote the current child unit to be the outer group's HEAD.
function M.dialog_promote()
  if not dlg then
    return
  end
  dlg.group.head_index = dlg.cur
  dialog_render()
end

--- Demote the current child unit (make the nearest sibling HEAD, or reset to
--- equal prominence when no distinct sibling exists).
function M.dialog_demote()
  if not dlg then
    return
  end
  local n = #dlg.group.children
  if n < 2 then
    return
  end
  if dlg.group.head_index == nil or dlg.group.head_index == dlg.cur then
    dlg.group.head_index = (dlg.cur == 1) and 2 or 1
  end
  dialog_render()
end

--- Reset the outer group to equal prominence (never touches inner subgroups).
function M.dialog_equal()
  if not dlg then
    return
  end
  dlg.group.head_index = nil
  dlg.group.head_label = nil
  dlg.group.support_label = nil
  dialog_render()
end

--- Swap head/support roles on the outer group.
function M.dialog_swap()
  if not dlg then
    return
  end
  if tree.swap_head(dlg.group) then
    dialog_render()
  end
end

--- Graduate from the group dialog to the relationship picker, updating the
--- outer group's labels (and default head placement if currently equal) in
--- place — source buffer stays untouched until <CR>.
function M.dialog_graduate()
  if not dlg then
    return
  end
  local picker = require("discourse.ss.picker")
  picker.select_relation(function(tag)
    if not dlg then
      return
    end
    taxonomy.ensure()
    local rel = taxonomy.find_relationship(tag)
    local pair = taxonomy.pair_labels(rel, label_style(), tag)
    if dlg.group.head_index == nil then
      if pair.head == "equal" then
        dlg.group.head_index = nil
      elseif pair.head == "last" then
        dlg.group.head_index = #dlg.group.children
      else
        dlg.group.head_index = 1
      end
    end
    dlg.group.head_label = pair.head_label
    dlg.group.support_label = pair.support_label
    dialog_render()
  end)
end

--- Write the dialog's tree back to the source buffer and close.
function M.dialog_confirm()
  if not dlg then
    return
  end
  local out = tree.render(dlg.nodes, dlg.total_lines, render_opts())
  vim.api.nvim_buf_set_lines(dlg.src, 0, -1, false, out)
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

-- Group spec for discourse.ss.group (margin-writer commands, redesign chunk 3).
--
-- Plain-Lua test script (no framework yet — plenary/vusted decision pending).
-- Run from the repo root:
--   nvim --headless -u NONE -i NONE -c 'luafile tests/ss_group_spec.lua'
-- Exit code is non-zero on any failure.

local repo = vim.env.REPO or vim.fn.getcwd()
vim.opt.runtimepath:prepend(repo)

local failures, passes = 0, 0
local function check(name, ok, detail)
  if ok then
    passes = passes + 1
  else
    failures = failures + 1
    print(("FAIL  %s%s"):format(name, detail and ("  — " .. detail) or ""))
  end
end

local group = require("discourse.ss.group")
local parser = require("discourse.ss.parser")

local function buf_lines(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
end

--- 0-based display column where `text` begins in `line` (byte offsets differ
--- when multi-byte fillers precede).
local function text_col(line, text)
  local byte = line:find(text, 1, true)
  if not byte then
    return nil
  end
  return vim.str_utfindex(line, byte) - 1
end

-- ── equal-prominence group ───────────────────────────────────────────
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "alpha", "beta" })
group.apply(buf, 1, 2, "equal")
local lines = buf_lines(buf)
check("equal: corners ┌/└ at column 0",
  lines[1]:match("^┌─ ") ~= nil and lines[2]:match("^└─ ") ~= nil,
  vim.inspect(lines))
check("equal: text columns aligned",
  text_col(lines[1], "alpha") == text_col(lines[2], "beta"),
  vim.inspect(lines))
local res = parser.parse(buf_lines(buf))
check("equal: parses back to two roots", #res.roots == 2)
check("equal: no subordination", res.roots[1].trunk == false and res.roots[2].trunk == false)

-- ── head-first subordination ─────────────────────────────────────────
group.apply(buf, 1, 2, "head-first")
lines = buf_lines(buf)
check("head-first: trunk lead-in ─ and ┬ junction", lines[1]:match("^─┬") ~= nil,
  vim.inspect(lines))
check("head-first: support branch below (space lead-in, └)", lines[2]:match("^ └") ~= nil,
  vim.inspect(lines))
check("head-first: text columns aligned",
  text_col(lines[1], "alpha") == text_col(lines[2], "beta"),
  vim.inspect(lines))
res = parser.parse(buf_lines(buf))
check("head-first: parses to one root with support child",
  #res.roots == 1 and #res.roots[1].children == 1 and res.roots[1].trunk == true)

-- ── head-last subordination ──────────────────────────────────────────
group.apply(buf, 1, 2, "head-last")
lines = buf_lines(buf)
check("head-last: support ┌ above, trunk ┴ below",
  lines[1]:match("^ ┌") ~= nil and lines[2]:match("^─┴") ~= nil,
  vim.inspect(lines))
res = parser.parse(buf_lines(buf))
check("head-last: parses to one root (trunk) with support child",
  #res.roots == 1 and #res.roots[1].children == 1 and res.roots[1].trunk == true
  and res.roots[1].children[1].trunk == false)

-- ── ungroup ───────────────────────────────────────────────────────────
group.apply(buf, 1, 2, "ungroup")
lines = buf_lines(buf)
check("ungroup: removes outer wrapper restoring plain lines",
  lines[1] == "alpha" and lines[2] == "beta",
  vim.inspect(lines))
res = parser.parse(buf_lines(buf))
check("ungroup: parses back to two roots", #res.roots == 2)

-- ── n-ary coord group corners ────────────────────────────────────────
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a", "b", "c" })
group.apply(buf, 1, 3, "equal")
lines = buf_lines(buf)
check("n-ary coord: ┌ ├ └ corners",
  lines[1]:match("^┌─ ") ~= nil and lines[2]:match("^├─ ") ~= nil and lines[3]:match("^└─ ") ~= nil,
  vim.inspect(lines))

vim.api.nvim_buf_delete(buf, { force = true })

-- ── j/k grow flow (j grows down, k grows up) ─────────────────────────
local b2 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b2, 0, -1, false, { "a", "b", "c" })
group.flow_start(b2, 2)
check("flow: active", group.flow_active())
group.flow_extend(1)
local l = buf_lines(b2)
check("flow: j groups with next line",
  l[1] == "a" and l[2]:match("^┌─ b") ~= nil and l[3]:match("^└─ c") ~= nil,
  vim.inspect(l))
group.flow_extend(-1)
l = buf_lines(b2)
check("flow: k groups with previous line",
  l[1]:match("^┌─ a") ~= nil and l[2]:match("^├─ b") ~= nil and l[3]:match("^└─ c") ~= nil,
  vim.inspect(l))
group.flow_confirm()
check("flow: confirm clears flow", not group.flow_active())
local b3 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b3, 0, -1, false, { "a", "b", "c" })
group.flow_start(b3, 1)
group.flow_extend(1)
group.flow_cancel()
check("flow: cancel restores pre-flow buffer", buf_lines(b3)[1] == "a")
vim.api.nvim_buf_delete(b3, { force = true })
vim.api.nvim_buf_delete(b2, { force = true })

-- ── float group dialog ────────────────────────────────────────────────
local b4 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b4, 0, -1, false, { "a", "b", "c" })
group.dialog_open(b4, 1, 2)
check("dialog: active", group.dialog_active())
local dbuf = vim.api.nvim_get_current_buf()
check("dialog: shows selection rows", #vim.api.nvim_buf_get_lines(dbuf, 0, -1, false) == 2)
local dlines = vim.api.nvim_buf_get_lines(dbuf, 0, -1, false)
check("dialog: coord corners ┌/└", dlines[1]:match("^┌─ ") ~= nil and dlines[2]:match("^└─ ") ~= nil,
  vim.inspect(dlines))
group.dialog_move(1)
group.dialog_demote()
dlines = vim.api.nvim_buf_get_lines(dbuf, 0, -1, false)
check("dialog: demote shifts the cursor line's margin", dlines[2] ~= dlines[1],
  vim.inspect(dlines))
group.dialog_confirm()
check("dialog: confirm closes", not group.dialog_active())
local l4 = buf_lines(b4)
check("dialog: confirm writes margins to source",
  l4[1]:match("^─┬") ~= nil and l4[2]:match("^ └") ~= nil
  and text_col(l4[1], "a") == text_col(l4[2], "b")
  and l4[3] == "c",
  vim.inspect(l4))
group.dialog_open(b4, 1, 2)
group.dialog_cancel()
check("dialog: cancel closes without writing", not group.dialog_active())
vim.api.nvim_buf_delete(b4, { force = true })

-- ── swap + refresh ────────────────────────────────────────────────────
local b5 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b5, 0, -1, false, { "a", "b" })
group.apply(b5, 1, 2, "head-first")
group.apply(b5, 1, 2, "swap")
local l5 = buf_lines(b5)
check("swap: head/support roles and depths exchange (symmetric head-last)",
  l5[1]:match("^ ┌─") ~= nil and l5[2]:match("^─┴─") ~= nil,
  vim.inspect(l5))
group.apply(b5, 1, 2, "swap")
local l5b = buf_lines(b5)
check("swap: second swap restores head-first",
  l5b[1]:match("^─┬─") ~= nil and l5b[2]:match("^ └─") ~= nil,
  vim.inspect(l5b))
group.apply(b5, 1, 2, "refresh")
check("refresh: re-emit is idempotent", buf_lines(b5)[1] == l5b[1] and buf_lines(b5)[2] == l5b[2],
  vim.inspect(buf_lines(b5)))
vim.api.nvim_buf_delete(b5, { force = true })

-- ── dialog graduate (in-dialog label) + cursor sync ──────────────────
local b7 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b7, 0, -1, false, { "head line", "support line" })
group.dialog_open(b7, 1, 2)
group.dialog_move(1)
check("dialog: cursor moves to row 2", vim.api.nvim_win_get_cursor(0)[1] == 2)
local real_select = vim.ui.select
vim.ui.select = function(items_, _, cb)
  for _, it in ipairs(items_) do
    if it:match("^%[Ground%]") then
      cb(it)
      return
    end
  end
  cb(items_[1])
end
group.dialog_graduate()
vim.ui.select = real_select
check("dialog: graduate leaves source untouched before confirm",
  buf_lines(b7)[2] == "support line")
group.dialog_confirm()
local l7 = buf_lines(b7)
check("dialog: confirm writes HEAD uppercase + support lowercase in margin",
  l7[1] == "─H───── head line" and l7[2] == " └─gnd─ support line",
  vim.inspect(l7))
vim.api.nvim_buf_delete(b7, { force = true })

-- ── attach/pair label wiring (apply_relation) ─────────────────────────
local b8 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b8, 0, -1, false, { "claim", "reason" })
group.apply_relation(b8, 1, 2, "Ground")
local l8 = buf_lines(b8)
check("apply_relation: subordinate Ground uses abbrev H/gnd",
  l8[1] == "─H───── claim" and l8[2] == " └─gnd─ reason",
  vim.inspect(l8))
group.apply_relation(b8, 1, 2, "Ground", { style = "full" })
local l8f = buf_lines(b8)
check("apply_relation: full style uses HEAD/ground",
  l8f[1] == "─HEAD───── claim" and l8f[2] == " └─ground─ reason",
  vim.inspect(l8f))
group.apply_relation(b8, 1, 2, "Series")
local l8b = buf_lines(b8)
check("apply_relation: coordinate Series creates equal coord group",
  l8b[1] == "┌─ser─ claim" and l8b[2] == "└───── reason",
  vim.inspect(l8b))
vim.api.nvim_buf_delete(b8, { force = true })

-- ── refresh repairs legacy [TAG] before glyph & aligns block ──────────
local b9 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b9, 0, -1, false, {
  "┌─ The Lord is not slow",
  "[Restatement] └─ as some count slowness,",
})
group.apply(b9, 1, 2, "refresh")
local l9 = buf_lines(b9)
check("refresh: moves leading [TAG] into margin and aligns text",
  (l9[1]:match("restatement") ~= nil or l9[2]:match("restatement") ~= nil)
  and not l9[2]:match("^%[")
  and text_col(l9[1], "The Lord") == text_col(l9[2], "as some"),
  vim.inspect(l9))
vim.api.nvim_buf_delete(b9, { force = true })

-- ── EXACT 2 Peter 3:8 walkthrough (nested subgroups!) ────────────────
local bw = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(bw, 0, -1, false, {
  "But do not overlook this one fact, beloved,",
  "that with the Lord one day is as a thousand years,",
  "and a thousand years as one day.",
})
-- Step 1: group lines 2-3 equal
group.apply(bw, 2, 3, "equal")
local w1 = buf_lines(bw)
check("2pet step 1: equal 2-3",
  w1[1] == "But do not overlook this one fact, beloved,"
  and w1[2] == "┌─ that with the Lord one day is as a thousand years,"
  and w1[3] == "└─ and a thousand years as one day.",
  vim.inspect(w1))
-- Step 2: label lines 2-3 HEAD-Restatement (full style matches user diagram)
group.apply_relation(bw, 2, 3, "Restatement", { style = "full" })
local w2 = buf_lines(bw)
check("2pet step 2: HEAD-restatement full (or HEAD/rst)",
  w2[2]:match("^─HEAD") ~= nil and w2[3]:match("^ └─restatement") ~= nil
  and text_col(w2[2], "that") == text_col(w2[3], "and"),
  vim.inspect(w2))
-- Direct nested test matching exact user diagrams with rst/ori/HEAD
vim.api.nvim_buf_set_lines(bw, 0, -1, false, {
  "But do not overlook this one fact, beloved,",
  "─HEAD── that with the Lord one day is as a thousand years,",
  " └─rst─ and a thousand years as one day.",
})
-- Step 3: group line 1 with already-grouped 2-3 (equal prominence!)
group.apply(bw, 1, 3, "equal")
local w3 = buf_lines(bw)
check("2pet step 3: group 1 + HEAD-rst 2-3 preserves inner subgroup verbatim",
  w3[1] == "┌─────── But do not overlook this one fact, beloved,"
  and w3[2] == "└─HEAD── that with the Lord one day is as a thousand years,"
  and w3[3] == "  └─rst─ and a thousand years as one day.",
  vim.inspect(w3))
-- Step 4: label outer group orientation-HEAD (full style)
group.apply_relation(bw, 1, 3, "orientation-HEAD", { style = "full" })
local w4 = buf_lines(bw)
check("2pet step 4: orientation-HEAD (full) matches nested band grammar",
  w4[1] == " ┌─orientation─────── But do not overlook this one fact, beloved,"
  and w4[2] == "─HEAD──────────HEAD── that with the Lord one day is as a thousand years,"
  and w4[3] == "               └─rst─ and a thousand years as one day.",
  vim.inspect(w4))
-- Step 5: ungroup outer peels ONLY outer wrapper, keeping inner 2-3 intact!
group.apply(bw, 1, 3, "ungroup")
local w5 = buf_lines(bw)
check("2pet step 5: ungroup outer preserves inner HEAD-rst subgroup",
  w5[1] == "But do not overlook this one fact, beloved,"
  and w5[2] == "─HEAD── that with the Lord one day is as a thousand years,"
  and w5[3] == " └─rst─ and a thousand years as one day.",
  vim.inspect(w5))
-- Step 6: label outer with abbrev style (H for HEAD, ori for orientation)
group.apply_relation(bw, 1, 3, "orientation-HEAD", { style = "abbrev" })
local w6 = buf_lines(bw)
check("2pet step 6: orientation-HEAD (abbrev) uses H + ori",
  w6[1] == " ┌─ori─────── But do not overlook this one fact, beloved,"
  and w6[2] == "─H─────HEAD── that with the Lord one day is as a thousand years,"
  and w6[3] == "       └─rst─ and a thousand years as one day.",
  vim.inspect(w6))
vim.api.nvim_buf_delete(bw, { force = true })

-- ── selection_range reuses the last visual selection ──────────────────
local b6 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b6, 0, -1, false, { "a", "b", "c", "d" })
vim.api.nvim_set_current_buf(b6)
vim.api.nvim_buf_set_mark(b6, "<", 1, 0, {})
vim.api.nvim_buf_set_mark(b6, ">", 3, 0, {})
local f6, l6 = group.selection_range()
check("selection_range: marks reused in normal mode", f6 == 1 and l6 == 3, f6 .. "," .. l6)
vim.api.nvim_buf_set_mark(b6, "<", 2, 0, {})
vim.api.nvim_buf_set_mark(b6, ">", 2, 0, {})
f6, l6 = group.selection_range()
check("selection_range: single-line visual selection", f6 == 2 and l6 == 2, f6 .. "," .. l6)
vim.api.nvim_buf_delete(b6, { force = true })

-- ── summary ──────────────────────────────────────────────────────────
print(("ss_group_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
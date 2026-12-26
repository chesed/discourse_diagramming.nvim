-- Picker spec for discourse.ss.picker + discourse.taxonomy (milestones 1.4/1.6).
--
-- Plain-Lua test script (no framework yet — plenary/vusted decision pending).
-- Run from the repo root:
--   nvim --headless -u NONE -i NONE -c 'luafile tests/ss_picker_spec.lua'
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

local taxonomy = require("discourse.taxonomy")
local picker = require("discourse.ss.picker")

-- ── apply_to_line (pure) ─────────────────────────────────────────────
check("apply: empty line gets tag + space", picker.apply_to_line("", "Ground") == "[Ground] ")
check("apply: untagged content gets tag prefix", picker.apply_to_line("foo bar", "Ground") == "[Ground] foo bar")
check("apply: indent preserved", picker.apply_to_line("    foo", "Ground") == "    [Ground] foo")
check("apply: tab indent preserved", picker.apply_to_line("\tfoo", "Ground") == "\t[Ground] foo")
check("apply: existing tag replaced, suffix kept",
  picker.apply_to_line("  [Ground] foo bar", "Series") == "  [Series] foo bar")
check("apply: replacement keeps tight spacing",
  picker.apply_to_line("  [Ground]foo", "Series") == "  [Series]foo")
check("apply: only the first bracket pair is touched",
  picker.apply_to_line("[Ground] see [Means] note", "Series") == "[Series] see [Means] note")
check("apply: margin line gets tag after junction, never before glyph",
  picker.apply_to_line("└─ as some count slowness,", "Restatement") == "└[Restatement]─ as some count slowness,",
  picker.apply_to_line("└─ as some count slowness,", "Restatement"))
check("apply: margin line replaces existing tag in place",
  picker.apply_to_line("└[Old]─ beta", "New") == "└[New]─ beta",
  picker.apply_to_line("└[Old]─ beta", "New"))
check("apply: legacy tag before margin glyph is replaced cleanly",
  picker.apply_to_line("[Old] └─ beta", "New") == "[New] └─ beta",
  picker.apply_to_line("[Old] └─ beta", "New"))

-- ── text_column (pure) ───────────────────────────────────────────────
check("text_column: indent + tag + '] '", picker.text_column("    foo", "Ground") == 4 + 6 + 3)
check("text_column: no indent", picker.text_column("foo", "HEAD") == 4 + 3)

-- ── taxonomy vocabularies (taxonomy.toml) ────────────────────────────
taxonomy.reset()
check("taxonomy: default vocab active", taxonomy.active == "default")
check("taxonomy: default relations count", #taxonomy.relations() == 10)
check("taxonomy: flat path display", taxonomy.category_path({ category = "subordinate" }) == "Subordinate")
check("taxonomy: unknown category falls back to id", taxonomy.category_path({ category = "nope" }) == "nope")
taxonomy.set_active("biblearc")
check("taxonomy: biblearc 18 relations", #taxonomy.relations() == 18)
check("taxonomy: nested path display",
  taxonomy.category_path({ category = "subordinate.restatement" }) == "Subordinate › Support by Restatement")
check("taxonomy: paths include intermediates", (function()
  local seen = {}
  for _, p in ipairs(taxonomy.all_category_paths()) do
    seen[p] = true
  end
  return seen["coordinate"] and seen["subordinate"] and seen["subordinate.restatement"]
end)())
taxonomy.set_active("sil")
check("taxonomy: sil draft vocab loads", #taxonomy.relations() == 5)
taxonomy.set_active("nope")
check("taxonomy: unknown vocab rejected", taxonomy.active == "sil")
taxonomy.set_active("default")

-- ── items (vocabulary-driven) ────────────────────────────────────────
taxonomy.reset()
local items = picker.items()
check("items: vocabulary + ad-hoc entry", #items == #taxonomy.relations() + 1)
check("items: ad-hoc entry last", items[#items] == picker.NEW_TAG)
check("items: first entry is HEAD", items[1]:match("^%[HEAD%]") ~= nil)
check("items: format has category path + desc", (function()
  for _, it in ipairs(items) do
    if it:match("^%[Series%]") then
      return it:match("^%[Series%] — Coordinate: ") ~= nil
    end
  end
  return false
end)())
taxonomy.merge_relationships({ { tag = "Zeta", category = "coordinate", description = "test tag" } })
check("items: merged tag appears", (function()
  for _, it in ipairs(picker.items()) do
    if it:match("^%[Zeta%]") then
      return true
    end
  end
  return false
end)())
taxonomy.reset()

-- ── apply_range (buffer) ─────────────────────────────────────────────
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
  "[HEAD] first",
  "   [Ground] second",
  "plain third",
})
picker.apply_range(buf, 1, 3, "Series")
check("apply_range: all rows tagged", (function()
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  return lines[1] == "[Series] first"
    and lines[2] == "   [Series] second"
    and lines[3] == "[Series] plain third"
end)(), vim.inspect(vim.api.nvim_buf_get_lines(buf, 0, -1, false)))
picker.apply_range(buf, 2, 2, "Ground")
check("apply_range: single-row range", vim.api.nvim_buf_get_lines(buf, 1, 2, false)[1] == "   [Ground] second")

local mbuf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(mbuf, 0, -1, false, { "─┬─ alpha", " └─ beta" })
picker.apply_range(mbuf, 2, 2, "Restatement")
local mlines = vim.api.nvim_buf_get_lines(mbuf, 0, -1, false)
local function tcol(l, s)
  local b = l:find(s, 1, true)
  return b and (vim.str_utfindex(l, b) - 1) or -1
end
check("apply_range: margin group keeps text aligned after tagging",
  not mlines[2]:match("^%[")
  and mlines[2]:match("restatement") ~= nil
  and tcol(mlines[1], "alpha") == tcol(mlines[2], "beta"),
  vim.inspect(mlines))
vim.api.nvim_buf_delete(mbuf, { force = true })

-- standalone pick() on ungrouped 2+ lines groups them first & applies pair
local ubuf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_set_current_buf(ubuf)
vim.api.nvim_buf_set_lines(ubuf, 0, -1, false, { "first line", "second line" })
local real_sel2 = vim.ui.select
vim.ui.select = function(items_, _, cb)
  for _, it in ipairs(items_) do
    if it:match("^%[Ground%]") then
      cb(it)
      return
    end
  end
  cb(items_[1])
end
picker.pick({ first_row = 1, last_row = 2 })
vim.ui.select = real_sel2
local ulines = vim.api.nvim_buf_get_lines(ubuf, 0, -1, false)
check("pick: standalone on ungrouped lines groups first then labels",
  ulines[1] == "─H───── first line" and ulines[2] == " └─gnd─ second line",
  vim.inspect(ulines))
vim.api.nvim_buf_delete(ubuf, { force = true })

-- ── in_ss_buffer gate ────────────────────────────────────────────────
check("gate: unnamed scratch buffer is not an ss container", picker.in_ss_buffer() == false)
vim.api.nvim_set_current_buf(buf)
vim.api.nvim_buf_set_name(buf, "/tmp/opencode/picker_gate.discourse")
check("gate: .discourse buffer is an ss container", picker.in_ss_buffer() == true)
vim.api.nvim_buf_delete(buf, { force = true })

-- ── trigger idempotence ──────────────────────────────────────────────
picker.install_insert_trigger()
picker.install_insert_trigger()
check("trigger: double install is safe", true)

-- ── pick() flows with stubbed vim.ui ─────────────────────────────────
local real_select, real_input = vim.ui.select, vim.ui.input
local b = vim.api.nvim_create_buf(false, true)
vim.api.nvim_set_current_buf(b)
vim.api.nvim_buf_set_lines(b, 0, -1, false, { "foo", "  bar" })

-- choose the first vocabulary entry ([HEAD]) on the cursor line
vim.ui.select = function(items_, _, cb)
  cb(items_[1])
end
picker.pick()
check("pick: applies chosen tag to cursor line", vim.api.nvim_buf_get_lines(b, 0, 1, false)[1] == "[HEAD] foo")

-- ad-hoc tag flow: input(tag) -> select(category) -> input(desc)
vim.ui.input = function(_, cb)
  cb("Zeta")
end
vim.ui.select = function(items_, _, cb)
  if items_[1]:match("^%[") then
    cb(items_[#items_]) -- relationship prompt: pick the ad-hoc entry
  else
    cb("coordinate") -- category prompt: first path in the active vocabulary
  end
end
picker.pick()
check("pick: ad-hoc tag merged session-only", taxonomy.find_relationship("Zeta") ~= nil)
check("pick: ad-hoc tag applied", vim.api.nvim_buf_get_lines(b, 0, 1, false)[1] == "[Zeta] foo")

-- cancel leaves the line untouched
vim.ui.select = function(_, _, cb)
  cb(nil)
end
picker.pick()
check("pick: cancel is a no-op", vim.api.nvim_buf_get_lines(b, 0, 1, false)[1] == "[Zeta] foo")

vim.ui.select, vim.ui.input = real_select, real_input
taxonomy.reset()

-- ── summary ──────────────────────────────────────────────────────────
print(("ss_picker_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
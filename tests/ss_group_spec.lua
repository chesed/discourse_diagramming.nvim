-- Grouping spec for discourse.ss.group + taxonomy attach resolution.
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

local taxonomy = require("discourse.taxonomy")
local group = require("discourse.ss.group")

-- ── attach resolution (relation > category > default) ────────────────
taxonomy.reset()
check("attach: relation attach wins", taxonomy.attach_for({ attach = "sibling", category = "subordinate" }) == "sibling")
check("attach: category subordinate → child-of-previous", taxonomy.attach_for({ category = "subordinate" }) == "child-of-previous")
check("attach: category coordinate → sibling", taxonomy.attach_for({ category = "coordinate" }) == "sibling")
check("attach: category nuclear → root", taxonomy.attach_for({ category = "nuclear" }) == "root")
check("attach: unknown category falls back", taxonomy.attach_for({ category = "nope" }) == "child-of-previous")
check("attach: missing relation falls back", taxonomy.attach_for(nil) == "child-of-previous")
taxonomy.set_active("biblearc")
check("attach: biblearc nested category inherits", taxonomy.attach_for({ category = "subordinate.restatement" }) == "child-of-previous")
check("attach: biblearc coordinate sibling", taxonomy.attach_for({ category = "coordinate" }) == "sibling")
taxonomy.set_active("sil")
check("attach: sil addition sibling", taxonomy.attach_for({ category = "addition.chronological" }) == "sibling")
check("attach: sil support child-of-previous", taxonomy.attach_for({ category = "support.progression" }) == "child-of-previous")
taxonomy.set_active("default")

-- ── compute: no anchor (selection starts a block) ────────────────────
local res = group.compute({ "a", "b", "c" }, 1, 2, "child-of-previous")
check("compute: no anchor root-like", res.lines[1] == "[__TAG__]" and res.lines[2] == "   a"
  and res.lines[3] == "   b" and res.lines[4] == "c", vim.inspect(res.lines))
check("compute: header row reported", res.header_row == 1)
check("compute: binary selection warns nothing", res.warn == nil)
res = group.compute({ "a", "b", "c", "d" }, 1, 3, "root")
check("compute: >2 selection warns", res.warn ~= nil)

-- ── compute: attach rules ─────────────────────────────────────────────
res = group.compute({ "anchor", "b", "c" }, 2, 2, "sibling")
check("compute: sibling keeps anchor level", res.lines[2] == "[__TAG__]" and res.lines[3] == "b",
  vim.inspect(res.lines))
res = group.compute({ "anchor", "   b", "c" }, 2, 2, "child-of-previous")
check("compute: child-of-previous nests under anchor", res.lines[2] == "   [__TAG__]" and res.lines[3] == "      b",
  vim.inspect(res.lines))
res = group.compute({ "   anchor", "b" }, 2, 2, "root")
check("compute: root forces column 0 header", res.lines[2] == "[__TAG__]" and res.lines[3] == "   b",
  vim.inspect(res.lines))

-- ── compute_ungroup ───────────────────────────────────────────────────
local grouped = group.compute({ "anchor", "b", "c" }, 2, 3, "child-of-previous")
grouped.lines[grouped.header_row] = grouped.lines[grouped.header_row]:gsub("%[__TAG__%]", "[Ground]")
local back = group.compute_ungroup(grouped.lines, 3, 4)
check("ungroup: header dropped, selection at child level", back[1] == "anchor"
  and back[2] == "   b" and back[3] == "   c", vim.inspect(back))
local ded = group.compute_ungroup({ "anchor", "   b" }, 2, 2)
check("ungroup: dedents when no header", ded[2] == "b", vim.inspect(ded))

-- ── apply_group / apply_ungroup on a real buffer ─────────────────────
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "anchor", "b", "c" })
group.apply_group(buf, 2, 2, "Ground")
local got = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
check("apply_group: buffer updated", got[2] == "   [Ground]" and got[3] == "      b" and #got == 4,
  vim.inspect(got))
group.apply_ungroup(buf, 3, 3)
got = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
check("apply_ungroup: header dropped, child level", got[1] == "anchor" and got[2] == "   b" and #got == 3,
  vim.inspect(got))
vim.api.nvim_buf_delete(buf, { force = true })

-- ── summary ──────────────────────────────────────────────────────────
print(("ss_group_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
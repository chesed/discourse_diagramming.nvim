-- Parser spec for discourse.ss.parser (milestone 1.2).
--
-- Plain-Lua test script (no framework yet — plenary/vusted decision pending).
-- Run from the repo root:
--   nvim --headless -u NONE -i NONE -c 'luafile tests/ss_parser_spec.lua'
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

local parser = require("discourse.ss.parser")

-- ── letter_suffix ────────────────────────────────────────────────────
check("suffix 1 = a", parser._letter_suffix(1) == "a")
check("suffix 2 = b", parser._letter_suffix(2) == "b")
check("suffix 26 = z", parser._letter_suffix(26) == "z")
check("suffix 27 = aa", parser._letter_suffix(27) == "aa")
check("suffix 28 = ab", parser._letter_suffix(28) == "ab")
check("suffix 52 = az", parser._letter_suffix(52) == "az")
check("suffix 702 = zz", parser._letter_suffix(702) == "zz")
check("suffix 703 = aaa", parser._letter_suffix(703) == "aaa")

-- ── split_tag ────────────────────────────────────────────────────────
local tag, text, mid = parser._split_tag("[HEAD] He is the image")
check("split_tag plain tag", tag == "HEAD" and text == "He is the image" and mid == nil,
  tostring(tag) .. "/" .. tostring(text) .. "/" .. tostring(mid))

tag, text, mid = parser._split_tag("plain text")
check("split_tag untagged", tag == nil and text == "plain text" and mid == nil)

tag, text, mid = parser._split_tag("[Ground:2.1] some text")
check("split_tag manual id", tag == "Ground" and text == "some text" and mid == "2.1")

tag, text, mid = parser._split_tag("[:2.1] some text")
check("split_tag manual id, empty tag", tag == nil and text == "some text" and mid == "2.1")

tag, text, mid = parser._split_tag("[HEAD]   trailing space   ")
check("split_tag trims trailing space", tag == "HEAD" and text == "trailing space")

tag, text, mid = parser._split_tag("[unbalanced text")
check("split_tag unbalanced bracket = plain text", tag == nil and text == "[unbalanced text")

tag, text, mid = parser._split_tag("[a:b:c] x")
check("split_tag first colon wins", tag == "a" and text == "x" and mid == "b:c")

-- ── empty input ──────────────────────────────────────────────────────
local res = parser.parse({})
check("empty input: no roots", #res.roots == 0 and #res.lines == 0)

-- ── basic structure: nesting, siblings, multi-root ───────────────────
res = parser.parse({
  "[HEAD] first root",
  "    [Ground] child one",
  "        [Means] grandchild",
  "    [Ground] child two",
  "    [Series] sibling two",
  "[HEAD] second root",
})
check("multi-root count", #res.roots == 2)
check("root ids", res.roots[1].id == "1" and res.roots[2].id == "2")
check("root tags", res.roots[1].tag == "HEAD" and res.roots[2].tag == "HEAD")
check("root line_index", res.roots[1].line_index == 1 and res.roots[2].line_index == 6)

local r1 = res.roots[1]
check("children of root 1", #r1.children == 3)
-- Flat pre-order letters within the root: Ground1=1a, its Means child=1b,
-- Ground2=1c, Series=1d (every non-root node consumes a letter position).
check("child ids lettered", r1.children[1].id == "1a" and r1.children[2].id == "1c" and r1.children[3].id == "1d")
check("multinuclear siblings stay siblings",
  r1.children[1].tag == "Ground" and r1.children[2].tag == "Ground" and r1.children[3].tag == "Series")
check("grandchild id (flat: pre-order letter within root)",
  r1.children[1].children[1].id == "1b" and r1.children[1].children[1].tag == "Means")
check("grandchild parent is first Ground, not second", #r1.children[2].children == 0)

-- ── blank lines: skipped, mapping preserved ──────────────────────────
res = parser.parse({
  "",
  "   ",
  "[HEAD] after blanks",
  "",
  "    [Ground] child",
})
check("blank lines produce no nodes", #res.roots == 1 and #res.roots[1].children == 1)
check("line_index maps to original position",
  res.roots[1].line_index == 3 and res.roots[1].children[1].line_index == 5)
check("normalized lines keep blanks as empty strings",
  #res.lines == 5 and res.lines[1] == "" and res.lines[3] == "[HEAD] after blanks")

-- ── tabs: expansion + mixing with spaces ─────────────────────────────
res = parser.parse({
  "\t[Ground] tab child",
  "\t\t[Means] double tab",
}, { tabstop = 8 })
check("tab levels: 8 and 16", res.roots[1].level == 8 and res.roots[1].children[1].level == 16)
check("tab root parsed with tag", #res.roots == 1 and res.roots[1].tag == "Ground")

res = parser.parse({
  "[HEAD] root",              -- level 0
  "\t[Series] tab line",      -- level 8 (tabstop 8)
  "        [Series] space line", -- level 8 spaces
}, { tabstop = 8 })
check("tab and 8-space lines are same level",
  res.roots[1].level == 0 and res.roots[1].children[1].level == 8
  and res.roots[1].children[2].level == 8)

res = parser.parse({
  "\t[X] tab child",
}, { tabstop = 4 })
check("tabstop=4 → level 4", res.roots[1].level == 4)

res = parser.parse({
  "\t\t[X] two tabs, tabstop 1",
}, { tabstop = 1 })
check("tabstop=1 → level 2", res.roots[1].level == 2)

-- ── grouping nodes (empty text) ──────────────────────────────────────
res = parser.parse({
  "[HEAD] root",
  "    [Explanation]",
  "        [Series] item one",
  "        [Series] item two",
})
local grouping = res.roots[1].children[1]
check("grouping node: tag set, text empty", grouping.tag == "Explanation" and grouping.text == "")
check("grouping node spans children", #grouping.children == 2)
check("grouping children ids", grouping.children[1].id == "1b" and grouping.children[2].id == "1c")

-- ── manual IDs ───────────────────────────────────────────────────────
res = parser.parse({
  "[HEAD] root",
  "    [Ground:2.1] manual child",
  "    [Series] auto child",
})
local manual_child = res.roots[1].children[1]
check("manual id kept", manual_child.id == "2.1" and manual_child.tag == "Ground")
check("manual id stripped from text", manual_child.text == "manual child")
check("manual id does not consume letter position (sibling stays 1a)",
  res.roots[1].children[2].id == "1a")

res = parser.parse({
  "[Ground:X] manually numbered root",
  "[HEAD] auto root",
})
check("manual root id kept, auto root still numbered 1",
  res.roots[1].id == "X" and res.roots[2].id == "1")

-- ── untagged roots and lines ─────────────────────────────────────────
res = parser.parse({
  "plain root one",
  "    plain child",
  "[HEAD] tagged root",
})
check("untagged root gets number too", res.roots[1].id == "1" and res.roots[2].id == "2")
check("untagged root tag nil", res.roots[1].tag == nil)
check("child of untagged root lettered", res.roots[1].children[1].id == "1a")

-- ── indentation drift (non-uniform indents) ──────────────────────────
res = parser.parse({
  "[HEAD] root",
  "  [Ground] two spaces",
  "      [Means] six spaces",
  " [Series] one space (shallower than Ground)",
})
check("drift: one-space Series is child of root, not Ground",
  res.roots[1].children[1].tag == "Ground" and res.roots[1].children[2].tag == "Series")
check("drift: Means under Ground", res.roots[1].children[1].children[1].tag == "Means")

-- ── Markdown bullet normalization ────────────────────────────────────
res = parser.parse({
  "- [HEAD] first root",
  "  - [Ground] child one",
  "    - [Means] grandchild",
  "  - [Series] sibling two",
  "1. [HEAD] ordered root",
})
check("bullets: two roots", #res.roots == 2)
check("bullets: markers stripped, tags parsed",
  res.roots[1].tag == "HEAD" and res.roots[1].text == "first root")
check("bullets: nesting via marker indent", (function()
  local g = res.roots[1].children[1]
  return g.tag == "Ground" and #g.children == 1 and g.children[1].tag == "Means"
end)())
check("bullets: ordered marker stripped",
  res.roots[2].tag == "HEAD" and res.roots[2].text == "ordered root")
check("bullets: bullet nesting == space-indent tree", (function()
  local res_space = parser.parse({
    "[HEAD] first root",
    "    [Ground] child one",
    "        [Means] grandchild",
    "    [Series] sibling two",
    "[HEAD] ordered root",
  })
  local function sig(r)
    local t = {}
    for _, n in ipairs(parser.flatten(r.roots)) do
      t[#t + 1] = ("%s|%s"):format(tostring(n.id), tostring(n.tag))
    end
    return table.concat(t, ",")
  end
  return sig(res) == sig(res_space)
end)())
check("bullets: bare marker line is literal text", (function()
  -- A marker is stripped only when followed by whitespace; a lone "-"
  -- stays literal text (and forms its own root at indent 0).
  local r = parser.parse({ "- [HEAD] x", "-", "    - [Ground] y" })
  return #r.roots == 2 and r.roots[2].text == "-" and #r.roots[2].children == 1
end)())

-- ── fixture: examples/col1_15-20.discourse ─────────────────────────────────
local f = io.open(repo .. "/examples/col1_15-20.discourse", "r")
check("fixture file exists", f ~= nil)
if f then
  local lines = {}
  for line in f:lines() do
    lines[#lines + 1] = line
  end
  f:close()

  res = parser.parse(lines)
  check("fixture: 2 roots", #res.roots == 2)
  check("fixture: roots are HEAD 1 and 2",
    res.roots[1].tag == "HEAD" and res.roots[1].id == "1"
    and res.roots[2].tag == "HEAD" and res.roots[2].id == "2")
  check("fixture: root 1 has 4 children (Ground, 3×Series); Restatement nests under Ground",
    #res.roots[1].children == 4 and #res.roots[1].children[1].children == 2)

  -- Pre-order id sequence for the whole fixture.
  local flat = parser.flatten(res.roots)
  local ids = {}
  for _, n in ipairs(flat) do
    ids[#ids + 1] = n.id
  end
  local expected_ids = {
    "1",  -- [HEAD] col 1:15
    "1a", --   [Ground]
    "1b", --     [Explanation] (grouping)
    "1c", --       [Series] in heaven and on earth
    "1d", --       [Series] visible and invisible
    "1e", --         [Series] whether thrones
    "1f", --         [Series] or dominions
    "1g", --         [Series] or rulers
    "1h", --         [Series] or authorities
    "1i", --     [Restatement] (Ground's child: a restatement of it)
    "1j", --   [Series] And he is before all things
    "1k", --   [Series] and in him all things hold together
    "1l", --   [Series] And he is the head of the body
    "2",  -- [HEAD] col 1:16
    "2a", --   [Explanation] that in everything
    "2b", --     [Ground] For in him all the fullness
    "2c", --     [Ground] and through him to reconcile
    "2d", --       [Explanation] whether on earth or in heaven
    "2e", --       [Means] making peace by the blood
  }
  local id_match = #ids == #expected_ids
  if id_match then
    for i = 1, #expected_ids do
      if ids[i] ~= expected_ids[i] then
        id_match = false
        print(("      id mismatch at %d: got %s, want %s"):format(i, tostring(ids[i]), expected_ids[i]))
        break
      end
    end
  else
    print(("      count mismatch: got %d, want %d"):format(#ids, #expected_ids))
  end
  check("fixture: full pre-order id sequence", id_match)

  -- Grouping node detection on the fixture.
  local expl = res.roots[1].children[1].children[1]
  check("fixture: [Explanation] grouping node", expl.tag == "Explanation" and expl.text == "" and #expl.children == 2)

  -- Every node has a source line mapping; untagged check.
  local all_mapped = true
  for _, n in ipairs(flat) do
    if type(n.line_index) ~= "number" or n.line_index < 1 then
      all_mapped = false
      break
    end
  end
  check("fixture: every node has line_index", all_mapped)

  -- Normalized lines: 1:1 with input, no trailing whitespace.
  check("fixture: normalized lines 1:1", #res.lines == #lines)
  local trailing = false
  for _, l in ipairs(res.lines) do
    if l:match("%s$") then
      trailing = true
      break
    end
  end
  check("fixture: no trailing whitespace in normalized lines", not trailing)
end

-- ── Margin glyph decoration (DESIGN decision 1) ─────────────────────
-- Literal margin glyphs in the file are decoration: the parser strips the
-- leading glyph run and reads structure from the remaining scale, so glyphed
-- and glyph-free sources parse to the same tree.
local function sig(res)
  local t = {}
  for _, n in ipairs(res.roots) do
    local function walk(node, d)
      t[#t + 1] = ("%d|%s|%s"):format(d, tostring(n.tag), n.text or "")
      for _, c in ipairs(node.children) do
        walk(c, d + 1)
      end
    end
    walk(n, 0)
  end
  return table.concat(t, ",")
end
local res_glyph = parser.parse({
  "┌─ [HEAD] root",
  "│  ├─ [Ground] two spaces",
  "│  └─ [Ground] two spaces",
})
local res_plain = parser.parse({
  "[HEAD] root",
  "   [Ground] two spaces",
  "   [Ground] two spaces",
})
check("glyphs: decoration parses same structure as plain", sig(res_glyph) == sig(res_plain),
  sig(res_glyph) .. " vs " .. sig(res_plain))

-- ── Horizontal Tree grammar (DESIGN.md; writer-consistent margins) ────
res = parser.parse({ "┌─ alpha", "└─ beta" })
check("htree: equal pair parses as two roots", #res.roots == 2)
res = parser.parse({ "─┬─ alpha", " └─ beta" })
check("htree: trunk/branch subordinates support under head",
  #res.roots == 1 and res.roots[1].children[1] and res.roots[1].children[1].text == "beta")
res = parser.parse({ " ┌─ alpha", "─┴─ beta" })
check("htree: trunk on second line subordinates first under it",
  #res.roots == 1 and res.roots[1].text == "beta"
  and res.roots[1].children[1] and res.roots[1].children[1].text == "alpha")
res = parser.parse({ "─[ACT]┬─ alpha", "      └─[mn]─ beta" })
check("htree: margin labels become node tags",
  res.roots[1].tag == "ACT" and res.roots[1].children[1]
  and res.roots[1].children[1].tag == "mn")
res = parser.parse({
  "─┬─ The Lord is not slow to fulfill his promise",
  "[Restatement]  └─ as some count slowness,",
})
check("htree: leading [TAG] before margin glyph parses as margin tag",
  res.roots[1].children[1] ~= nil
  and res.roots[1].children[1].tag == "Restatement"
  and res.roots[1].children[1].text == "as some count slowness,",
  vim.inspect(res.roots))

-- ── summary ──────────────────────────────────────────────────────────
print(("ss_parser_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
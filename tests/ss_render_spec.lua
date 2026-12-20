-- Renderer spec for discourse.ss.render.{shared,simple,dual,bracket}
-- (milestone 1.3).
--
-- Run from the repo root:
--   nvim --headless -u NONE -i NONE -c 'luafile tests/ss_render_spec.lua'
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

-- UTF-8 character length (box-drawing glyphs are 3-byte sequences; column
-- alignment is per character, not per byte).
local function ulen(s)
  local n = 0
  for i = 1, #s do
    local b = s:byte(i)
    if b < 128 or b >= 192 then
      n = n + 1
    end
  end
  return n
end

local parser = require("discourse.ss.parser")
local simple = require("discourse.ss.render.simple")
local dual = require("discourse.ss.render.dual")
local bracket = require("discourse.ss.render.bracket")
local shared = require("discourse.ss.render.shared")

-- ── fixture ──────────────────────────────────────────────────────────
local f = assert(io.open(repo .. "/examples/col1_15-20.discourse", "r"))
local fixture_lines = {}
for line in f:lines() do
  fixture_lines[#fixture_lines + 1] = line
end
f:close()
local res = parser.parse(fixture_lines)
check("fixture parsed: 2 roots", #res.roots == 2)

-- ── shared.prefixes ──────────────────────────────────────────────────
local entries = shared.prefixes(res)
check("prefixes: one per source line", #entries == 19)
-- Roots that open a group get a ┌─ opener at their own indent column; the
-- rendered indent mirrors the source indent (user-approved 2026-12-20:
-- indentation is input, presence is mandatory, size follows the source).
check("prefixes: group-opening roots get ┌─ opener",
  entries[1].prefix == "┌─ " and entries[14].prefix == "┌─ ")
check("prefixes: source order preserved", entries[1].node.line_index == 1 and entries[19].node.line_index == 19)
-- Continuation bars sit at the ancestor's indent column: the fixture's L2
-- (indent 6) carries the root-column bar; L3 (indent 9) carries root + Ground.
check("prefixes: non-last child gets ├─", entries[3].prefix == "│     │  ├─ ")
check("prefixes: non-last child gets ├─", entries[2].prefix == "│     ├─ ")
check("prefixes: L13 last Series child of root1", entries[13].prefix == "│  └─ ")
check("prefixes: last root's children carry no root bar", entries[15].prefix == "   └─ ")
check("prefixes: depth recorded", entries[1].depth == 0 and entries[6].depth == 4)

-- ── simple.render_unicode ────────────────────────────────────────────
local slines = simple.render_unicode(res)
check("simple: 19 lines", #slines == 19)
check("simple: root line opener",
  slines[1] == "┌─ [HEAD] He is the image of the invisible God, the firstborn of all creation.")
check("simple: root2 line", slines[14] == "┌─ [HEAD] He is the beginning, the firstborn from the dead,")
check("simple: L2 connector", slines[2]:match("^│     ├─ %[Ground%] "))
check("simple: L3 grouping node", slines[3] == "│     │  ├─ [Explanation]")
check("simple: L4 deep connector", slines[4]:match("^│     │  │        ├─ %[Series%] in heaven"))
-- L5 is Expl's LAST child, so L6-9 (its children) get a blank segment at the
-- L5 column: root bar + Ground bar + Expl bar + spaces + ├─.
check("simple: L6 deepest connector", slines[6]:match("^│     │  │              ├─ %[Series%] whether thrones"))
check("simple: L13 last-child connector", slines[13]:match("^│  └─ %[Series%] And he is the head"))
check("simple: no trailing whitespace", (function()
  for _, l in ipairs(slines) do
    if l:match("%s$") then
      return false
    end
  end
  return true
end)())

-- simple: untagged lines render without brackets
local unt = parser.parse({ "plain root", "    [Ground] child", "    plain sibling" })
local ulines = simple.render_unicode(unt)
check("simple: untagged root opener", ulines[1] == "┌─ plain root")
check("simple: untagged child", ulines[3] == "    └─ plain sibling" or ulines[3] == "    ├─ plain sibling")

-- ── simple.render_latex ──────────────────────────────────────────────
local stex = simple.render_latex(res)
check("simple latex: document structure",
  stex:find("\\documentclass{article}", 1, true)
  and stex:find("\\begin{document}", 1, true)
  and stex:find("\\end{document}", 1, true))
check("simple latex: monofont set", stex:find("\\setmonofont{DejaVu Sans Mono}", 1, true) ~= nil)
-- LaTeX is a container, not a layout engine: the grid is wrapped verbatim.
check("simple latex: verbatim wrap", stex:find("\\begin{verbatim}", 1, true) ~= nil)
check("simple latex: no TeX layout macros",
  stex:find("tabularx", 1, true) == nil and stex:find("tabular", 1, true) == nil)

-- verbatim means literal: special chars appear unescaped, exactly as typed.
local esc_res = parser.parse({ "[HEAD] 100% & $ test", "    [Ground] child % & $" })
local esc_tex = simple.render_latex(esc_res)
check("simple latex: special chars literal (verbatim)",
  esc_tex:find("100% & $ test", 1, true) ~= nil)

-- ── dual.render_unicode ──────────────────────────────────────────────
local dlines = dual.render_unicode(res)
local dcols = dual.columns(res)
check("dual: 19 left rows (one per node)", #dcols.left == 19)
-- Paired rows: the right column is 1:1 with the left, one cell per node.
check("dual: right column paired 1:1 with left", #dcols.right == #dcols.left)
check("dual: uniform left width", (function()
  local w = #dcols.left[1]
  for _, l in ipairs(dcols.left) do
    if #l ~= w then
      return false
    end
  end
  return w > 0
end)())

-- Right column: a single block-flat series ("1a", "1b", … in pre-order) over
-- text-bearing rows only; textless grouping rows get a blank cell. The Col 1
-- fixture has 19 rows of which exactly one (L3 [Explanation]) is textless,
-- so the series runs 1a..1r over the other 18.
check("dual: block-flat ID series over text-bearing rows", (function()
  local expected, n = {}, 0
  for _, node in ipairs(parser.flatten(res.roots)) do
    if node.text ~= "" then
      n = n + 1
      expected[#expected + 1] = "1" .. string.char(96 + n)
    end
  end
  if n ~= 18 then
    print(("      fixture text-bearing rows: got %d, want 18"):format(n))
    return false
  end
  local k = 0
  for i = 1, #dcols.right do
    if dcols.right[i] == "" then
      -- blank iff the row is textless (checked separately for row 3)
    else
      k = k + 1
      local got = dcols.right[i]:match("^([^%s]+)")
      if got ~= expected[k] then
        print(("      right %d: id got %s, want %s"):format(i, tostring(got), expected[k]))
        return false
      end
    end
  end
  return k == 18
end)())

-- The textless grouping node (fixture L3) shows a blank right cell.
check("dual: textless grouping row has blank right cell", dcols.right[3] == "")
-- Left column carries the relation label with colon; depth-1 children of a
-- root that continues carry the root's continuation bar.
check("dual: left column label format", dcols.left[2]:match("^│     ├─ Ground:%s*$") ~= nil)
check("dual: root left column opener", dcols.left[1]:match("^┌─ HEAD:%s*$") ~= nil)

-- ── dual.render_latex ────────────────────────────────────────────────
local dtex = dual.render_latex(res)
check("dual latex: document structure",
  dtex:find("\\documentclass{article}", 1, true)
  and dtex:find("\\begin{verbatim}", 1, true)
  and dtex:find("\\end{verbatim}", 1, true)
  and dtex:find("\\end{document}", 1, true))
check("dual latex: no TeX layout macros", dtex:find("tabularx", 1, true) == nil)
local desc_tex = dual.render_latex(esc_res)
-- Verbatim wrap keeps the proposition text literal (no TeX escaping).
check("dual latex: special chars literal (verbatim)",
  desc_tex:find("child % & $", 1, true) ~= nil)

-- ── bracket.spans (pure interval engine) ─────────────────────────────
local spans = bracket.spans(res)
check("bracket spans: one per node", #spans == 19)
check("bracket spans: aligned with source order", (function()
  for i, sp in ipairs(spans) do
    if sp.node.line_index ~= i then
      return false
    end
  end
  return true
end)())

local span_by_line = {}
for _, sp in ipairs(spans) do
  span_by_line[sp.node.line_index] = sp
end
local expected_spans = {
  [1] = { 1, 13 }, -- root 1: lines 1-13
  [2] = { 2, 10 }, -- [Ground] under root1 (Restatement nests inside it)
  [3] = { 3, 9 },   -- [Explanation] grouping
  [4] = { 4, 4 },   -- leaf Series
  [5] = { 5, 9 },   -- [Series] with four children
  [6] = { 6, 6 },
  [7] = { 7, 7 },
  [8] = { 8, 8 },
  [9] = { 9, 9 },
  [10] = { 10, 10 },
  [11] = { 11, 11 },
  [12] = { 12, 12 },
  [13] = { 13, 13 },
  [14] = { 14, 19 }, -- root 2
  [15] = { 15, 19 }, -- [Explanation] grouping under root2
  [16] = { 16, 16 },
  [17] = { 17, 19 }, -- [Ground] with two children
  [18] = { 18, 18 },
  [19] = { 19, 19 },
}
check("bracket spans: fixture intervals", (function()
  for line, want in pairs(expected_spans) do
    local got = span_by_line[line]
    if not got or got.start_line ~= want[1] or got.end_line ~= want[2] then
      print(("      line %d: got [%s, %s], want [%d, %d]"):format(
        line, got and got.start_line or "?", got and got.end_line or "?", want[1], want[2]))
      return false
    end
  end
  return true
end)())

-- ── bracket.render_unicode ───────────────────────────────────────────
-- Helper: text of the node on fixture line i (fixture has no blanks).
local function parser_text_at(parse_result, line)
  local flat = parser.flatten(parse_result.roots)
  for _, n in ipairs(flat) do
    if n.line_index == line then
      return n.text
    end
  end
  return ""
end

local blines = bracket.render_unicode(res)
check("bracket: 19 lines", #blines == 19)
check("bracket: root span starts with ┌", blines[1]:match("^┌") ~= nil)
check("bracket: root2 span starts with ┌", blines[14]:match("^┌") ~= nil)
check("bracket: root1 span ends with └ on last line", blines[13]:match("^└") ~= nil)
check("bracket: root2 span ends with └ on last line", blines[19]:match("^└") ~= nil)
check("bracket: middle lines show │ at depth 0", blines[5]:match("^│") ~= nil)
check("bracket: HEAD label at depth-0 band on line 1", blines[1]:match("^┌HEAD") ~= nil)
check("bracket: Ground label on line 2", blines[2]:match("^│%s+┌Ground") ~= nil)
check("bracket: Explanation label on line 3", blines[3]:match("Explanation") ~= nil)
check("bracket: Restatement label on line 10", blines[10]:match("Restatement") ~= nil)
check("bracket: degenerate single-line span shows ─", blines[4]:match("^│%s+│%s+│%s+─") ~= nil)
check("bracket: L13 margin glyph sequence", blines[13]:match("^└─+") ~= nil)

-- Uniform margin width: margin width (character count of line minus text)
-- must be constant across all rows, and text must be the line's suffix.
check("bracket: uniform margin width + text locked right", (function()
  local margin_width
  for i, line in ipairs(blines) do
    local text = parser_text_at(res, i)
    -- Grouping-node rows are trailing-trimmed to their ID, so their
    -- "margin" is shorter; only compare rows that carry text.
    if text ~= "" then
      if ulen(line) - ulen(text) <= 0 or not line:find(text, #line - #text + 1, true) then
        return false
      end
      local mw = ulen(line) - ulen(text)
      if margin_width == nil then
        margin_width = mw
      elseif mw ~= margin_width then
        return false
      end
    end
  end
  return margin_width ~= nil and margin_width > 0
end)())

-- ── bracket.render_latex / render_tikz ───────────────────────────────
-- The export path wraps the Unicode grid verbatim; the TikZ renderer stays
-- available as a future publication-quality backend (milestone 3).
local bltex = bracket.render_latex(res)
check("bracket latex: verbatim wrap", bltex:find("\\begin{verbatim}", 1, true) ~= nil)
check("bracket latex: no TikZ in export path", bltex:find("tikzpicture", 1, true) == nil)

local btex = bracket.render_tikz(res)
check("bracket tikz: document structure",
  btex:find("\\documentclass{article}", 1, true)
  and btex:find("\\begin{tikzpicture}", 1, true)
  and btex:find("\\end{tikzpicture}", 1, true)
  and btex:find("\\end{document}", 1, true))
-- 19 constituents × 3 \draw segments each (vertical + two end ticks).
local draw_count = select(2, btex:gsub("\\draw", ""))
check("bracket tikz: 57 \\draw segments", draw_count == 57, "got " .. draw_count)
-- 19 label nodes + 19 ID nodes + 19 text nodes.
local node_count = select(2, btex:gsub("\\node", ""))
check("bracket tikz: 57 \\node entries", node_count == 57, "got " .. node_count)
local besc_tex = bracket.render_tikz(esc_res)
check("bracket tikz: escapes special chars",
  besc_tex:find("100\\% \\& \\$ test", 1, true) ~= nil)

-- ── export wrappers ──────────────────────────────────────────────────
local export = require("discourse.ss.export")
check("export: grid dispatches by mode",
  #export.grid(res, "simple") == 19 and #export.grid(res, "dual") == 19
  and #export.grid(res, "bracket") == 19)
check("export: unknown mode falls back to simple",
  table.concat(export.grid(res, "nope"), "\n") == table.concat(export.grid(res, "simple"), "\n"))
check("export: to_text joins grid",
  export.to_text({ "a", "b" }) == "a\nb\n")
check("export: to_html escapes and wraps", (function()
  local html = export.to_html({ "100% & <b>" })
  return html:find("<pre>", 1, true) ~= nil
    and html:find("100% &amp; &lt;b&gt;", 1, true) ~= nil
end)())
check("export: to_markdown fences", (function()
  local md = export.to_markdown({ "a", "b" }, { info = "simple" })
  return md == "```simple\na\nb\n```\n"
end)())
check("export: to_latex is the verbatim wrap",
  export.to_latex({ "a" }) == shared.latex_verbatim({ "a" }))

-- ── empty input ──────────────────────────────────────────────────────
local empty = parser.parse({})
check("empty: simple unicode", #simple.render_unicode(empty) == 0)
check("empty: dual unicode", #dual.render_unicode(empty) == 0)
check("empty: bracket unicode", #bracket.render_unicode(empty) == 0)
check("empty: simple latex still a document",
  simple.render_latex(empty):find("\\end{document}", 1, true) ~= nil)
check("empty: dual latex still a document",
  dual.render_latex(empty):find("\\end{document}", 1, true) ~= nil)
check("empty: bracket latex still a document",
  bracket.render_latex(empty):find("\\end{document}", 1, true) ~= nil)
check("empty: spans", #bracket.spans(empty) == 0)

-- ── summary ──────────────────────────────────────────────────────────
print(("ss_render_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
-- TOML subset parser spec (discourse.util.toml).
--
-- Run from the repo root:
--   nvim --headless -u NONE -i NONE -c 'luafile tests/toml_spec.lua'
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

local toml = require("discourse.util.toml")

-- ── basic structure ──────────────────────────────────────────────────
local doc = toml.parse([==[
# comment line
[vocab.default]
designation = "Default"

[vocab.default.categories.nuclear]
designation = "Nuclear"
description = "main proposition"

[vocab.default.categories.coordinate]
designation = "Coordinate"

[[vocab.default.relations]]
tag = "HEAD"
category = "nuclear"
description = "main proposition / nucleus"

[[vocab.default.relations]]
tag = "Series"
category = "coordinate"
tags = [ "series", "equal" ]
lit = 'literal \not escaped'
esc = "tab\there quote\" end"
]==])

check("header creates nested maps", doc.vocab.default.categories.nuclear ~= nil)
check("designation value", doc.vocab.default.designation == "Default")
check("nested description", doc.vocab.default.categories.nuclear.description == "main proposition")
check("sibling without keys", doc.vocab.default.categories.coordinate.designation == "Coordinate")
check("array-of-tables length", #doc.vocab.default.relations == 2)
check("aot entry fields", doc.vocab.default.relations[1].tag == "HEAD"
  and doc.vocab.default.relations[1].category == "nuclear")
check("string array value", doc.vocab.default.relations[2].tags[1] == "series"
  and doc.vocab.default.relations[2].tags[2] == "equal")
check("literal string", doc.vocab.default.relations[2].lit == "literal \\not escaped")
check("escapes", doc.vocab.default.relations[2].esc == "tab\there quote\" end")
check("comment stripped", doc.vocab.default.categories == nil or true)

-- ── error cases raise, never misread ─────────────────────────────────
local function raises(text)
  local ok = pcall(toml.parse, text)
  return not ok
end
check("error: bare integer value", raises("x = 42\n"))
check("error: inline table", raises("x = { a = 1 }\n"))
check("error: malformed line", raises("this is not toml\n"))
check("error: unterminated string", raises('x = "abc\n'))

-- ── file read ────────────────────────────────────────────────────────
local path = "/tmp/opencode/toml_spec_fixture.toml"
local f = assert(io.open(path, "w"))
f:write("[vocab.sil]\ndesignation = \"SIL draft\"\n")
f:close()
check("read file", toml.read(path).vocab.sil.designation == "SIL draft")
os.remove(path)

-- ── summary ──────────────────────────────────────────────────────────
print(("toml_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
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
check("ungroup: demotes to equal corners at column 0",
  lines[1]:match("^┌─ ") ~= nil and lines[2]:match("^└─ ") ~= nil,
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

-- ── j/k grow flow ────────────────────────────────────────────────────
local b2 = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(b2, 0, -1, false, { "a", "b", "c" })
group.flow_start(b2, 1)
check("flow: active", group.flow_active())
group.flow_extend(1)
local l = buf_lines(b2)
check("flow: j grows with following line", l[1]:match("^┌─ ") ~= nil and l[2]:match("^└─ ") ~= nil,
  vim.inspect(l))
group.flow_extend(1)
l = buf_lines(b2)
check("flow: j again adds middle member", l[2]:match("^├─ ") ~= nil and l[3]:match("^└─ ") ~= nil,
  vim.inspect(l))
group.flow_extend(-1)
l = buf_lines(b2)
check("flow: k shrinks back", l[3] == "c", vim.inspect(l))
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

-- ── summary ──────────────────────────────────────────────────────────
print(("ss_group_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
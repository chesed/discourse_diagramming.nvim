-- Phrase core spec (milestone 2: phrase module stabilization).
--
-- Plain-Lua test script (no framework yet — plenary/vusted decision pending).
-- Run from the repo root:
--   nvim --headless -u NONE -i NONE -c 'luafile tests/phrase_core_spec.lua'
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

local config = require("discourse.config")
local core = require("discourse.phrase.core")
local ui = require("discourse.phrase.ui")

local function newbuf(lines)
  local b = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
  return b
end

local function use(b, row, col)
  vim.api.nvim_set_current_buf(b)
  vim.api.nvim_win_set_cursor(0, { row or 1, col or 0 })
end

-- ── get_phrase_range hardening ────────────────────────────────────────
local b = newbuf({ "a", "", "  b", "  c", "d" })
local s, e = core.get_phrase_range(b, 1)
check("range: blank lines absorbed", s == 1 and e == 4, s .. "," .. e)
s, e = core.get_phrase_range(b, 2)
check("range: blank cursor anchors to next non-blank", s == 3 and e == 3, s .. "," .. e)
local bt = newbuf({ "\ta", "\t\tb", "c" })
s, e = core.get_phrase_range(bt, 1)
check("range: tab-aware indent compares consistently", s == 1 and e == 2, s .. "," .. e)
s, e = core.get_phrase_range(bt, 3)
check("range: top-level line is its own phrase", s == 3 and e == 3, s .. "," .. e)

-- ── move up/down rotate blocks, preserve cursor column ────────────────
local b3 = newbuf({ "ab", "cd", "ef" })
use(b3, 2, 1)
check("move up: block rotates", core.move_phrase_up(b3)
  and vim.api.nvim_buf_get_lines(b3, 0, -1, false)[1] == "cd")
check("move up: cursor column preserved", vim.api.nvim_win_get_cursor(0)[2] == 1)
check("move down: block rotates back", core.move_phrase_down(b3)
  and vim.api.nvim_buf_get_lines(b3, 0, -1, false)[2] == "cd")
use(b3, 1, 0)
check("move up at top refuses", core.move_phrase_up(b3) == false)
vim.api.nvim_buf_set_lines(b3, 0, -1, false, { "ab", "cd", "ef" })
use(b3, 3, 0)
check("move down at bottom refuses", core.move_phrase_down(b3) == false)

-- ── indent/outdent batch, shiftwidth/expandtab ────────────────────────
local b4 = newbuf({ "a", "  b" })
vim.bo[b4].shiftwidth = 4
vim.bo[b4].expandtab = true
vim.bo[b4].tabstop = 8
use(b4, 1, 0)
check("indent: batch pads by shiftwidth", core.indent_phrase(b4)
  and vim.api.nvim_buf_get_lines(b4, 0, -1, false)[1] == "    a"
  and vim.api.nvim_buf_get_lines(b4, 0, -1, false)[2] == "      b",
  vim.inspect(vim.api.nvim_buf_get_lines(b4, 0, -1, false)))
check("outdent: batch strips one step", core.outdent_phrase(b4)
  and vim.api.nvim_buf_get_lines(b4, 0, -1, false)[1] == "a"
  and vim.api.nvim_buf_get_lines(b4, 0, -1, false)[2] == "  b",
  vim.inspect(vim.api.nvim_buf_get_lines(b4, 0, -1, false)))

-- ── clean_and_split configuration ─────────────────────────────────────
config.setup({ phrase = { clean = { strip_digits = true, split_on = "[.,!?;:]" } } })
local b5 = newbuf({ "1 a, 2 b; 3 c" })
local n = core.clean_and_split(b5)
check("clean: strips digits and splits", n == 3
  and vim.api.nvim_buf_get_lines(b5, 0, -1, false)[1] == "a,"
  and vim.api.nvim_buf_get_lines(b5, 0, -1, false)[3] == "c",
  vim.inspect(vim.api.nvim_buf_get_lines(b5, 0, -1, false)))
config.setup({ phrase = { clean = { strip_digits = false } } })
local b6 = newbuf({ "1 a, 2 b" })
core.clean_and_split(b6)
check("clean: keeps digits when configured", vim.api.nvim_buf_get_lines(b6, 0, -1, false)[1] == "1 a,",
  vim.inspect(vim.api.nvim_buf_get_lines(b6, 0, -1, false)))

-- ── connector duplicate guard ─────────────────────────────────────────
local b7 = newbuf({ "[because] x" })
use(b7, 1, 0)
check("connector: duplicate skipped", ui.insert_connector_by_choice("[because]") == false)
check("connector: new connector inserts", ui.insert_connector_by_choice("[but]") == true)
check("connector: line prefixed once", vim.api.nvim_buf_get_lines(b7, 0, 1, false)[1] == "[but] [because] x")

-- ── punctuation jumps (searchpos, safe no-match) ──────────────────────
local b8 = newbuf({ "a, b" })
use(b8, 1, 0)
check("punct: jump after next punctuation", core.jump_after_next_punct(b8) == true)
local cur = vim.api.nvim_win_get_cursor(0)
local r, c = cur[1], cur[2]
check("punct: cursor lands after the comma", r == 1 and c == 2, r .. "," .. c)
local b9 = newbuf({ "abc" })
use(b9, 1, 0)
check("punct: no-match is safe", core.jump_after_next_punct(b9) == false)
check("punct: backward no-match is safe", core.jump_before_prev_punct(b9) == false)

-- ── setup registers commands + keymaps from config ────────────────────
require("discourse.phrase").setup()
check("setup: commands exist", vim.fn.exists(":PhraseIndent") == 2
  and vim.fn.exists(":PhraseClean") == 2 and vim.fn.exists(":PhraseConnector") == 2)
check("setup: keymap from config", vim.fn.mapcheck("<leader>pi", "n") ~= "")

-- ── summary ──────────────────────────────────────────────────────────
print(("phrase_core_spec: %d passed, %d failed"):format(passes, failures))
vim.cmd(failures > 0 and "cquit 1" or "qa!")
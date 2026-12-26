--- Relationship picker: place or replace `[Tag]` on the current line or on a
--- visual selection.
---
--- Design decisions (user-approved 2026-12-24):
---   * insert-mode trigger: "[" opens the picker ONLY at tag position (start
---     of line content, after indentation); mid-line brackets stay literal;
---     cancelling the picker leaves no stray character
---   * visual selection applies/replaces the tag across every selected line
---     in a single undo entry (one nvim_buf_set_text call)
---   * ad-hoc tags ("+ New tag") merge session-only and remind you to persist
---   * after applying, the cursor stays on the line (insert flow resumes at
---     the proposition-text position)

local taxonomy = require("discourse.taxonomy")
local env = require("discourse.util.env")
local util_picker = require("discourse.util.picker")

local M = {}

--- Sentinel picker entry for ad-hoc tag creation.
M.NEW_TAG = "+ New tag"

--- Pure: apply `tag` at tag position of one line.
---   * Plain / old-DSL lines (no box-drawing margin glyphs): inserts "[Tag] "
---     after leading whitespace, or replaces an existing "[OldTag]" in place.
---   * Horizontal Tree margin lines: places/replaces "[Tag]" inside the
---     margin right after the junction glyph (never prepended before glyphs).
---@param line string
---@param tag string
---@return string
function M.apply_to_line(line, tag)
  local parser = require("discourse.ss.parser")
  local run, w, vcol, _, existing_tag = parser._scan_margin(line)
  local has_box = run:find("┌", 1, true) ~= nil
    or run:find("└", 1, true) ~= nil
    or run:find("├", 1, true) ~= nil
    or run:find("┐", 1, true) ~= nil
    or run:find("┘", 1, true) ~= nil
    or run:find("┤", 1, true) ~= nil
    or run:find("┬", 1, true) ~= nil
    or run:find("┴", 1, true) ~= nil
    or run:find("┼", 1, true) ~= nil
    or run:find("─", 1, true) ~= nil
    or run:find("│", 1, true) ~= nil

  if has_box then
    if existing_tag then
      -- Replace the existing [OldTag] token inside the margin run.
      local replaced = run:gsub("%[" .. existing_tag:gsub("([%-%%%.%+%*%?%[%]%^%$%(%)])", "%%%1") .. "%]", "[" .. tag .. "]", 1)
      return replaced .. line:sub(w + 1)
    end
    -- Insert [tag] immediately after the junction glyph (at vcol) if present,
    -- otherwise at the end of the margin run.
    local rest = line:sub(w + 1)
    if vcol ~= nil then
      local byte_pos = vim.str_byteindex(run, vcol + 1)
      local after_j = byte_pos + 1
      local n = #run
      while after_j <= n and run:byte(after_j) >= 0x80 and run:byte(after_j) < 0xC0 do
        after_j = after_j + 1
      end
      return run:sub(1, after_j - 1) .. "[" .. tag .. "]" .. run:sub(after_j) .. rest
    end
    return run .. "[" .. tag .. "] " .. rest
  end

  local indent, rest = line:match("^(%s*)(.*)$")
  local _, tag_end = rest:find("^%[([%w_%-]+)%]")
  if tag_end then
    return indent .. "[" .. tag .. "]" .. rest:sub(tag_end + 1)
  end
  return indent .. "[" .. tag .. "] " .. rest
end

--- Pure: column (0-based byte index) just past the inserted "[Tag] " prefix,
--- for cursor placement in the insert flow.
---@param line string the line as authored (pre-apply)
---@param tag string
---@return integer
function M.text_column(line, tag)
  local indent = #line:match("^%s*")
  return indent + #tag + 3
end

--- Apply `tag` to rows [first_row, last_row] (1-based inclusive) of `bufnr`
--- as a single undo entry. For Horizontal Tree margin lines, re-emits the
--- block margins so every line's dash fill and text column stay aligned.
---@param bufnr integer
---@param first_row integer
---@param last_row integer
---@param tag string
function M.apply_range(bufnr, first_row, last_row, tag)
  local group = require("discourse.ss.group")
  local lines = vim.api.nvim_buf_get_lines(bufnr, first_row - 1, last_row, false)
  local out = {}
  local any_margin = false
  for _, line in ipairs(lines) do
    if group._line_has_margin(line) then
      any_margin = true
    end
    out[#out + 1] = M.apply_to_line(line, tag)
  end
  local last_len = #(lines[#lines] or "")
  vim.api.nvim_buf_set_text(bufnr, first_row - 1, 0, last_row - 1, last_len, out)
  if any_margin then
    group.apply(bufnr, first_row, last_row, "refresh")
  end
end

--- Picker items: active-vocabulary relations in declaration order, then the
--- ad-hoc entry. Category column shows the dotted-path designations.
---@return string[]
function M.items()
  taxonomy.ensure()
  local out = {}
  for _, rel in ipairs(taxonomy.relations()) do
    out[#out + 1] = ("[%s] — %s: %s"):format(rel.tag, taxonomy.category_path(rel), rel.description or rel.desc or "")
  end
  out[#out + 1] = M.NEW_TAG
  return out
end

--- True when the current buffer is an ss container: a .discourse file, or a
--- buffer whose cursor sits in a LaTeX env / Markdown fence block.
---@return boolean
function M.in_ss_buffer()
  if vim.fn.expand("%:e") == "discourse" then
    return true
  end
  local block = env.resolve(0)
  return block ~= nil and block.kind ~= "buffer"
end

--- Open the relationship picker. `on_tag(tag)` receives the chosen tag
--- (including ad-hoc created ones); `on_cancel` receives cancellation.
--- The ad-hoc "+ New tag" flow prompts for tag/category/description,
--- merges session-only, then calls on_tag.
---@param on_tag fun(tag: string)
---@param on_cancel fun()|nil
function M.select_relation(on_tag, on_cancel)
  taxonomy.ensure()

  local function create_then_apply()
    vim.ui.input({ prompt = "New tag: " }, function(tag)
      if not tag or tag == "" then
        return
      end
      local paths = taxonomy.all_category_paths()
      local function commit(category, desc)
        taxonomy.ensure_category(category)
        taxonomy.merge_relationships({ { tag = tag, category = category, description = desc or "" } })
        vim.notify(
          ("discourse: tag [%s] added for this session — add it to your setup() config to persist"):format(tag),
          vim.log.levels.WARN
        )
        on_tag(tag)
      end
      if #paths == 0 then
        vim.ui.input({ prompt = "Category id path: " }, function(cat)
          if cat and cat ~= "" then
            commit(cat, nil)
          end
        end)
        return
      end
      vim.ui.select(paths, { prompt = "Category: " }, function(category)
        if not category then
          return
        end
        vim.ui.input({ prompt = "Description: " }, function(desc)
          commit(category, desc)
        end)
      end)
    end)
  end

  util_picker.select({
    items = M.items(),
    prompt = "Relationship: ",
    on_choice = function(choice)
      if choice == M.NEW_TAG then
        create_then_apply()
        return
      end
      local tag = choice:match("^%[([%w_%-]+)%]")
      if tag then
        on_tag(tag)
      end
    end,
    on_cancel = on_cancel,
  })
end

--- Open the picker and apply the chosen tag to the target range.
---@param opts table|nil { resume_insert: boolean|nil, first_row: integer|nil, last_row: integer|nil,
---                        line1: integer|nil, line2: integer|nil (user-command range) }
function M.pick(opts)
  opts = opts or {}
  local bufnr = vim.api.nvim_get_current_buf()
  local first, last
  local cmd_first, cmd_last = opts.line1, opts.line2
  if cmd_first and cmd_first > 0 and (cmd_last or 0) >= cmd_first then
    first, last = cmd_first, cmd_last
  elseif opts.first_row and opts.last_row then
    first, last = opts.first_row, opts.last_row
  elseif vim.fn.mode():match("[vV\022]") then
    first, last = vim.fn.line("'<"), vim.fn.line("'>")
  else
    local row = vim.fn.line(".")
    first, last = row, row
  end

  M.select_relation(function(tag)
    local group = require("discourse.ss.group")
    local lines = vim.api.nvim_buf_get_lines(bufnr, first - 1, last, false)
    local any_margin = false
    for _, line in ipairs(lines) do
      if group._line_has_margin(line) then
        any_margin = true
        break
      end
    end
    -- Standalone label dialog on 2+ lines groups ungrouped lines first (unless
    -- the user is tagging plain old-DSL lines with inline "[Tag]" prefixes via
    -- apply_range). Any margin line also routes through the nested tree engine.
    local plain_old_dsl = (not any_margin) and (#lines > 0) and (lines[1]:match("^%s*%[") ~= nil)
    if (last > first and not plain_old_dsl) or any_margin then
      group.apply_relation(bufnr, first, last, tag)
    else
      M.apply_range(bufnr, first, last, tag)
    end
    if opts.resume_insert then
      local line = vim.api.nvim_buf_get_lines(bufnr, first - 1, first, false)[1] or ""
      vim.api.nvim_win_set_cursor(0, { first, M.text_column(line, tag) })
      vim.cmd("startinsert")
    end
  end, opts.resume_insert and function()
    -- Cancelled: leave no stray "[" behind; keep typing if we came from it.
    vim.cmd("startinsert")
  end or nil)
end

--- Install the insert-mode "[" trigger (tag position only). Idempotent.
function M.install_insert_trigger()
  if M._trigger_installed then
    return
  end
  M._trigger_installed = true
  vim.api.nvim_create_autocmd("InsertCharPre", {
    callback = function()
      if vim.v.char ~= "[" then
        return
      end
      if not M.in_ss_buffer() then
        return
      end
      -- Tag position = only whitespace before the cursor on this line.
      local line = vim.api.nvim_get_current_line()
      if line:match("^%s*$") == nil then
        return
      end
      vim.v.char = "" -- cancel the literal insertion; the picker supplies the tag
      vim.schedule(function()
        M.pick({ resume_insert = true })
      end)
    end,
  })
end

--- Apply the configured keymaps (normal + visual). Idempotent per session via
--- vim.keymap.set's overwrite semantics.
function M.setup_keymaps()
  local km = require("discourse.config").get("ss").keymaps or {}
  local function map(key, fn, desc)
    if type(key) == "string" and key ~= "" then
      vim.keymap.set({ "n", "v" }, key, fn, { desc = desc })
    end
  end
  map(km.pick_relation, M.pick, "ss: pick relationship")
  map(km.group, function()
    require("discourse.ss.group").open_for_selection()
  end, "ss: group selection (single line: j/k flow; range: group dialog)")
  map(km.ungroup, function()
    require("discourse.ss.group").ungroup_current()
  end, "ss: ungroup selection")
end

return M
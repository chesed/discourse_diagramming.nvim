--- Reusable scratch-buffer preview manager (single active preview).
---
--- Lifecycle contract:
---   * The preview buffer is a non-modifiable scratch (buftype=nofile,
---     undolevels disabled). nvim_buf_set_lines refuses non-modifiable
---     buffers, so set_lines() toggles 'modifiable' around each update —
---     end state is always modifiable=false, matching the scratch contract.
---   * One preview at a time; open() replaces any existing one.
---   * Closing the window (by any means) resets state via a one-shot
---     WinClosed autocmd; buffers are wiped on hide (bufhidden=wipe).
---
--- Focus policy: previews do NOT steal focus by default (opts.focus), so
--- live TextChanged-driven updates never yank the cursor out of the source.

local M = {}

---@class discourse.preview.Options
---@field layout "float"|"split" window layout (default "float")
---@field title string|nil float window title
---@field width integer|number|nil absolute columns, or 0<w<1 fraction of editor width (default 0.6)
---@field height integer|number|nil absolute rows, or 0<h<1 fraction of editor height (default 0.6)
---@field focus boolean|nil focus the preview window on open (default false)
---@field wrap boolean|nil line wrapping (default false)
---@field filetype string|nil filetype for syntax highlighting in the preview buffer

---@type { win: integer?, buf: integer? }
local state = { win = nil, buf = nil }

local function is_valid_handle(handle)
  return type(handle) == "number" and handle > 0
end

local function win_valid(win)
  return is_valid_handle(win) and vim.api.nvim_win_is_valid(win)
end

local function buf_valid(buf)
  return is_valid_handle(buf) and vim.api.nvim_buf_is_valid(buf)
end

--- Resolve a dimension spec (absolute or fraction) against a total.
---@param value integer|number|nil
---@param total number editor columns or lines
---@param default_frac number fallback fraction of total
---@return integer
local function resolve_dim(value, total, default_frac)
  if type(value) == "number" and value > 0 then
    if value < 1 then
      return math.max(1, math.floor(total * value))
    end
    return math.max(1, math.floor(value))
  end
  return math.max(1, math.floor(total * default_frac))
end

--- Create the scratch buffer (non-modifiable, unlisted, no undo history).
---@return integer buf
local function create_scratch_buf()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  vim.bo[buf].undolevels = -1
  return buf
end

--- Apply window-local display options common to both layouts.
---@param win integer
---@param opts discourse.preview.Options
local function set_win_options(win, opts)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].cursorline = true
  vim.wo[win].signcolumn = "no"
  vim.wo[win].spell = false
  vim.wo[win].foldenable = false
  vim.wo[win].wrap = opts.wrap == true
end

--- Open (or replace) the preview window with empty content.
---@param opts discourse.preview.Options|nil
---@return integer win window handle
function M.open(opts)
  opts = opts or {}
  M.close()

  state.buf = create_scratch_buf()
  if opts.filetype then
    vim.bo[state.buf].filetype = opts.filetype
  end

  if opts.layout == "split" then
    local prev_win = vim.api.nvim_get_current_win()
    vim.cmd("botright vertical split")
    state.win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(state.win, state.buf)
    vim.api.nvim_win_set_width(state.win, resolve_dim(opts.width, vim.o.columns, 0.4))
    set_win_options(state.win, opts)
    if opts.focus ~= true then
      vim.api.nvim_set_current_win(prev_win)
    end
  else
    local width = resolve_dim(opts.width, vim.o.columns, 0.6)
    local height = resolve_dim(opts.height, vim.o.lines, 0.6)
    local win_config = {
      relative = "editor",
      row = math.floor((vim.o.lines - height) / 2),
      col = math.floor((vim.o.columns - width) / 2),
      width = width,
      height = height,
      style = "minimal",
      border = "rounded",
    }
    if opts.title then
      win_config.title = opts.title
      win_config.title_pos = opts.title_pos or "center"
    end
    state.win = vim.api.nvim_open_win(state.buf, opts.focus == true, win_config)
    set_win_options(state.win, opts)
  end

  -- Reset state when the user closes the preview window by any means.
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(state.win),
    once = true,
    callback = function()
      local win, buf = state.win, state.buf
      state.win, state.buf = nil, nil
      if win_valid(win) then
        -- window may already be gone; buffer wipe handled by bufhidden
        pcall(vim.api.nvim_win_close, win, true)
      end
      if buf_valid(buf) then
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
      end
    end,
  })

  return state.win
end

--- Replace the preview content. No-op (returns false) when closed.
---@param lines string[]
---@return boolean ok
function M.set_lines(lines)
  if not M.is_open() then
    return false
  end
  local buf = state.buf
  vim.bo[buf].modifiable = true
  local ok = pcall(vim.api.nvim_buf_set_lines, buf, 0, -1, false, lines or {})
  vim.bo[buf].modifiable = false
  if ok then
    vim.bo[buf].modified = false
  end
  return ok
end

--- Close the preview window and wipe its buffer. Safe to call when closed.
function M.close()
  local win, buf = state.win, state.buf
  state.win, state.buf = nil, nil
  if win_valid(win) then
    pcall(vim.api.nvim_win_close, win, true)
  end
  if buf_valid(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
end

--- Toggle the preview open/closed.
---@param opts discourse.preview.Options|nil used when opening
function M.toggle(opts)
  if M.is_open() then
    M.close()
  else
    M.open(opts)
  end
end

---@return boolean
function M.is_open()
  return win_valid(state.win) and buf_valid(state.buf)
end

---@return integer window handle, or 0 when closed
function M.get_win()
  return state.win or 0
end

---@return integer buffer handle, or 0 when closed
function M.get_buf()
  return state.buf or 0
end

return M
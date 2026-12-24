--- Live preview wiring for the ss module.
---
--- Keeps a scratch window (discourse.util.preview) in sync with the source
--- buffer: opens on :SSPreview and re-renders on TextChangedI / TextChanged /
--- InsertLeave. The preview never steals focus, so editing stays in the source.
---
--- The source-buffer handle is captured on open; wiping the source buffer
--- closes the preview (BufWipeout/BufDelete cleanup).

local util_preview = require("discourse.util.preview")
local export = require("discourse.ss.export")

local M = {}

---@type integer|nil nvim augroup id guarding the source-buffer autocmds
local augroup = nil
---@type integer|nil source buffer handle the preview is attached to
local src_buf = nil

--- Render the ss block under `bufnr` in its resolved mode.
---@param bufnr integer
---@return string[] lines
local function render_lines(bufnr)
  local ss = require("discourse.ss")
  local res = ss.resolve_buffer(bufnr)
  return export.grid(res, ss.mode(bufnr))
end

--- Re-render the open preview from `bufnr`. No-op (false) when closed.
---@param bufnr integer|nil source buffer handle
---@return boolean ok
function M.update(bufnr)
  if not util_preview.is_open() then
    return false
  end
  local ok = util_preview.set_lines(render_lines(bufnr or vim.api.nvim_get_current_buf()))
  if ok then
    vim.bo[util_preview.get_buf()].modified = false
  end
  return ok
end

--- Attach live-update autocmds to the source buffer.
---@param bufnr integer
local function attach(bufnr)
  if augroup then
    vim.api.nvim_del_augroup_by_id(augroup)
  end
  augroup = vim.api.nvim_create_augroup("discourse_ss_preview", { clear = true })
  vim.api.nvim_create_autocmd({ "TextChangedI", "TextChanged", "InsertLeave" }, {
    group = augroup,
    buffer = bufnr,
    callback = function()
      M.update(bufnr)
    end,
  })
  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = augroup,
    buffer = bufnr,
    callback = function()
      M.close()
    end,
  })
end

--- Detach autocmds (preview may stay open as a static snapshot).
function M.detach()
  if augroup then
    vim.api.nvim_del_augroup_by_id(augroup)
    augroup = nil
  end
  src_buf = nil
end

--- Toggle the live preview for the current buffer.
---@param opts table|nil discourse.preview.Options overrides
---@return boolean open true when the preview ended up open
function M.toggle(opts)
  if util_preview.is_open() then
    M.detach()
    util_preview.close()
    return false
  end

  local bufnr = vim.api.nvim_get_current_buf()
  src_buf = bufnr
  local ss = require("discourse.ss")
  util_preview.open(vim.tbl_extend("force", {
    title = "discourse: " .. ss.mode(bufnr),
    filetype = "discourse",
  }, opts or {}))
  util_preview.set_lines(render_lines(bufnr))
  attach(bufnr)
  return true
end

---@return boolean
function M.is_open()
  return util_preview.is_open()
end

---@return integer buffer handle, or 0 when closed
function M.get_buf()
  return util_preview.get_buf()
end

--- Close the preview and detach. Safe when closed.
function M.close()
  M.detach()
  util_preview.close()
end

---@return integer source buffer handle, or 0 when none
function M.source_buf()
  return src_buf or 0
end

return M
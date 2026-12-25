--- ss module: mode resolution, buffer parsing, and the export commands.
---
--- Mode precedence (PLANS 1.5): environment option flag (\begin{discourse-ss}
--- [mode=...]) > buffer-local override (b:discourse_mode, set by :SSMode) >
--- setup() default (discourse.config ss.mode).
---
--- User commands (:SSPreview, :SSMode, :SSExport*) are bootstrapped by
--- plugin/discourse.lua; setup() only merges configuration and the
--- relationship taxonomy.

local config = require("discourse.config")
local ss_config = require("discourse.ss.config")
local parser = require("discourse.ss.parser")
local env = require("discourse.util.env")
local export = require("discourse.ss.export")

local M = {}

--- Parse the ss block under the cursor (whole-buffer fallback for .discourse files).
---@param bufnr integer|nil defaults to the current buffer
---@return discourse.ss.ParseResult
function M.resolve_buffer(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block = env.resolve(bufnr)
  return parser.parse(block.inner)
end

--- Resolved diagram mode for a buffer (precedence: env flag > buffer-local >
--- config default). Unknown names fall back to the config default.
---@param bufnr integer|nil defaults to the current buffer
---@return string
function M.mode(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local block = env.resolve(bufnr)
  local env_mode = block.opts and block.opts.mode
  if type(env_mode) == "string" and export.renderers[env_mode] then
    return env_mode
  end
  local ok, buf_mode = pcall(vim.api.nvim_buf_get_var, bufnr, "discourse_mode")
  if ok and type(buf_mode) == "string" and export.renderers[buf_mode] then
    return buf_mode
  end
  local default_mode = config.get("ss").mode
  if type(default_mode) == "string" and export.renderers[default_mode] then
    return default_mode
  end
  return "simple"
end

--- Write one export kind for the current buffer to latex.output_dir.
---@param kind "text"|"html"|"markdown"|"latex"
---@return string|nil path written, nil on failure
function M.export_command(kind)
  local res = M.resolve_buffer(0)
  local mode = M.mode(0)
  local grid = export.grid(res, mode)

  -- Default export location: next to the source file (user decision
  -- 2026-12-19). Scratch/unamed buffers fall back to latex.output_dir.
  local src = vim.api.nvim_buf_get_name(0)
  local outdir
  if src ~= "" then
    outdir = vim.fn.fnamemodify(src, ":p:h")
  else
    outdir = config.get("latex").output_dir
  end
  if vim.fn.isdirectory(outdir) == 0 then
    vim.fn.mkdir(outdir, "p")
  end
  local name = vim.fn.fnamemodify(src, ":t")
  name = (name:gsub("%.[^%.]+$", ""))
  if name == "" then
    name = "ss"
  end

  local path, content
  if kind == "text" then
    path, content = outdir .. "/" .. name .. ".txt", export.to_text(grid)
  elseif kind == "html" then
    path, content = outdir .. "/" .. name .. ".html", export.to_html(grid, { title = name, monofont = nil })
  elseif kind == "markdown" then
    path, content = outdir .. "/" .. name .. ".md", export.to_markdown(grid, { info = mode })
  elseif kind == "latex" then
    path, content = outdir .. "/" .. name .. ".tex", export.to_latex(grid)
  else
    vim.api.nvim_err_writeln(("discourse: unknown export kind %q"):format(tostring(kind)))
    return nil
  end

  local f = io.open(path, "w")
  if not f then
    vim.api.nvim_err_writeln(("discourse: could not write %s"):format(path))
    return nil
  end
  f:write(content)
  f:close()
  vim.notify(("discourse: exported %s mode %s → %s"):format(kind, mode, path))
  return path
end

--- Set the buffer-local mode override (:SSMode). Empty/nil reports the
--- current resolved mode. Unknown names are rejected with an error message.
---@param mode string|nil "simple"|"dual"|"bracket"|nil
---@return string|nil the mode in effect, nil on rejection
function M.set_mode(mode)
  if mode == nil or mode == "" then
    vim.notify(("discourse: mode = %s"):format(M.mode(0)), vim.log.levels.INFO)
    return nil
  end
  if not export.renderers[mode] then
    vim.api.nvim_err_writeln(
      ("discourse: unknown mode %q (simple|dual|bracket)"):format(mode)
    )
    return nil
  end
  vim.api.nvim_buf_set_var(0, "discourse_mode", mode)
  -- Refresh an open live preview so the switch is visible immediately.
  local preview = require("discourse.ss.preview")
  if preview.is_open() then
    preview.update(0)
  end
  return mode
end

--- Plugin setup: merge the relationship taxonomy. User commands are
--- bootstrapped by plugin/discourse.lua, not here.
---@param opts table|nil { ss = { relationships = ... } }
function M.setup(opts)
  local ss_opts = opts and opts.ss
  if ss_opts and ss_opts.relationships then
    ss_config.merge_relationships(ss_opts.relationships)
  end
  -- Picker triggers: insert-mode "[" (tag position only) + configured keymap.
  local picker = require("discourse.ss.picker")
  picker.install_insert_trigger()
  picker.setup_keymaps()
end

return M
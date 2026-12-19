--- LaTeX export pipeline: special-character escaping, file writing,
--- asynchronous compilation via jobstart, and PDF viewer launch.
---
--- Compilation runs the configured compiler (config.latex.compiler) with
--- -output-directory pointed at config.latex.output_dir, so build artifacts
--- never pollute the source tree.

local config = require("discourse.config")

local M = {}

--- LaTeX text-mode escape table. Applied via gsub function replacement,
--- which avoids % / \ interpretation pitfalls in replacement strings.
local escapes = {
  ["\\"] = "\\textbackslash{}",
  ["{"] = "\\{",
  ["}"] = "\\}",
  ["$"] = "\\$",
  ["%"] = "\\%",
  ["&"] = "\\&",
  ["#"] = "\\#",
  ["_"] = "\\_",
  ["~"] = "\\textasciitilde{}",
  ["^"] = "\\textasciicircum{}",
}

--- Escape all LaTeX special characters in `text` for text-mode use.
--- Idempotency is NOT guaranteed (escaping twice double-escapes); escape
--- exactly once, at the point of embedding into a document.
---@param text string|nil
---@return string
function M.escape(text)
  if text == nil or text == "" then
    return ""
  end
  return (text:gsub("[\\{}$%%&#_~^]", function(c)
    return escapes[c]
  end))
end

--- Ensure a directory exists (mkdir -p semantics).
---@param dir string
---@return boolean ok
function M.ensure_dir(dir)
  if vim.fn.isdirectory(dir) == 1 then
    return true
  end
  return vim.fn.mkdir(dir, "p") == 1
end

--- Join a filename into the configured latex output directory,
--- creating the directory if needed.
---@param name string filename (e.g. "diagram.tex")
---@return string|nil absolute path, or nil on failure
function M.output_path(name)
  local dir = config.get("latex").output_dir
  if not M.ensure_dir(dir) then
    vim.notify("discourse: cannot create output dir " .. dir, vim.log.levels.ERROR)
    return nil
  end
  return dir .. "/" .. name
end

--- Write content to a path (creating parent directories).
---@param path string
---@param content string
---@return boolean ok
function M.write(path, content)
  local dir = vim.fn.fnamemodify(path, ":h")
  if not M.ensure_dir(dir) then
    return false
  end
  local f = io.open(path, "w")
  if not f then
    vim.notify("discourse: cannot write " .. path, vim.log.levels.ERROR)
    return false
  end
  f:write(content)
  f:close()
  return true
end

--- Launch the configured PDF viewer for `pdf`.
--- If config.latex.viewer contains "%s", it is substituted with the
--- shell-escaped path; otherwise the path is appended.
---@param pdf string
function M.open_pdf(pdf)
  local viewer = config.get("latex").viewer
  if viewer == nil or viewer == "" then
    return
  end
  local cmd
  if viewer:find("%%s", 1, true) then
    cmd = viewer:gsub("%%s", vim.fn.shellescape(pdf))
  else
    cmd = viewer .. " " .. vim.fn.shellescape(pdf)
  end
  vim.fn.jobstart(cmd, { detach = true })
end

---@class discourse.latex.CompileOpts
---@field on_success fun(pdf: string)|nil called on exit code 0
---@field on_error fun(code: integer, log_path: string)|nil called on failure
---@field open_pdf boolean|nil open the PDF via viewer on success (default: true)

--- Compile a .tex file asynchronously.
--- The tex content is written to config.latex.output_dir/<name>, where
--- <name> is derived from `tex_path`'s basename.
---@param tex_path string path to write the .tex source (usually from output_path())
---@param content string full LaTeX document body
---@param opts discourse.latex.CompileOpts|nil
---@return boolean ok true if the compile job was launched
function M.compile(tex_path, content, opts)
  opts = opts or {}
  if not M.write(tex_path, content) then
    return false
  end

  local latex_cfg = config.get("latex")
  local compiler = latex_cfg.compiler
  local output_dir = vim.fn.fnamemodify(tex_path, ":h")
  local base = vim.fn.fnamemodify(tex_path, ":t:r")
  local pdf_path = output_dir .. "/" .. base .. ".pdf"
  local log_path = output_dir .. "/" .. base .. ".log"

  local cmd = {
    compiler,
    "-interaction=nonstopmode",
    "-halt-on-error",
    "-output-directory=" .. output_dir,
    tex_path,
  }

  local job_id = vim.fn.jobstart(cmd, {
    cwd = output_dir,
    stdout_buffered = true,
    stderr_buffered = true,
    on_exit = function(_, code)
      vim.schedule(function()
        if code == 0 then
          vim.notify("discourse: compiled " .. pdf_path, vim.log.levels.INFO)
          if opts.open_pdf ~= false then
            M.open_pdf(pdf_path)
          end
          if opts.on_success then
            opts.on_success(pdf_path)
          end
        else
          vim.notify(
            ("discourse: %s failed (exit %d); see %s"):format(compiler, code, log_path),
            vim.log.levels.ERROR
          )
          if opts.on_error then
            opts.on_error(code, log_path)
          end
        end
      end)
    end,
  })

  if job_id == -1 then
    vim.notify("discourse: failed to launch " .. compiler, vim.log.levels.ERROR)
    return false
  end
  return true
end

return M
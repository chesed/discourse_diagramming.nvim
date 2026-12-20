--- Export wrappers over the rendered Unicode grid.
---
--- The grid (a string[] of pre-aligned monospace lines) is the canonical
--- artifact; every export here is a thin wrapper around those exact bytes —
--- none of them recomputes layout. LaTeX is an output container, never a
--- layout engine (approved pipeline swap, 2026-12-19).
---
--- Pure module: no vim API touched, so it is unit-testable headlessly.

local simple = require("discourse.ss.render.simple")
local dual = require("discourse.ss.render.dual")
local bracket = require("discourse.ss.render.bracket")
local shared = require("discourse.ss.render.shared")

local M = {}

---@type table<string, { render_unicode: fun(res: discourse.ss.ParseResult): string[] }>
M.renderers = {
  simple = simple,
  dual = dual,
  bracket = bracket,
}

--- Dispatch a parse result to the renderer for `mode` and return the grid.
--- Unknown modes fall back to "simple".
---@param res discourse.ss.ParseResult
---@param mode string|nil "simple" | "dual" | "bracket"
---@return string[]
function M.grid(res, mode)
  local renderer = M.renderers[mode] or M.renderers.simple
  return renderer.render_unicode(res)
end

--- Plain-text export: the grid joined by newlines, trailing newline included.
---@param grid string[]
---@return string
function M.to_text(grid)
  return table.concat(grid, "\n") .. "\n"
end

--- Escape the three characters that are special in HTML text content.
---@param s string
---@return string
local function html_escape(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

--- Standalone HTML document: the grid inside a <pre> block, monospace CSS.
---@param grid string[]
---@param opts table|nil { title = string, monofont = string }
---@return string
function M.to_html(grid, opts)
  opts = opts or {}
  local title = opts.title or "discourse diagram"
  local mono = opts.monofont or shared.MONOFONT
  local rows = {}
  for _, line in ipairs(grid) do
    rows[#rows + 1] = html_escape(line)
  end
  return table.concat({
    "<!DOCTYPE html>",
    '<html lang="en">',
    "<head>",
    '<meta charset="utf-8">',
    ("<title>%s</title>"):format(html_escape(title)),
    "<style>",
    ("body { background: #fafafa; color: #111; margin: 2em; }"):format(),
    ("pre { font-family: %s, monospace; font-size: 14px; line-height: 1.35; }"):format(mono),
    "</style>",
    "</head>",
    "<body>",
    "<pre>",
    table.concat(rows, "\n"),
    "</pre>",
    "</body>",
    "</html>",
  }, "\n") .. "\n"
end

--- LaTeX export: the grid wrapped in a monospace verbatim environment.
---@param grid string[]
---@param opts table|nil { monofont = string }
---@return string
function M.to_latex(grid, opts)
  return shared.latex_verbatim(grid, opts)
end

--- Markdown export: the grid inside a fenced code block (info string defaults
--- to the mode name so notes readers get syntax-highlighting hints). Output
--- ends with a single newline after the closing fence (standard file form).
---@param grid string[]
---@param opts table|nil { info = string }
---@return string
function M.to_markdown(grid, opts)
  opts = opts or {}
  local info = opts.info or "discourse"
  return table.concat({
    "```" .. info,
    table.concat(grid, "\n"),
    "```",
  }, "\n") .. "\n"
end

return M
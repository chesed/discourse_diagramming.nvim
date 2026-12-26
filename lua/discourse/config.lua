--- Shared plugin-wide configuration defaults and resolution.
---
--- Public schema (see README.md / AGENTS.md):
---   require("discourse").setup({
---     latex  = { compiler, viewer, output_dir },
---     ss     = { enabled, mode, keymaps, relationships },
---     phrase = { enabled, ... },
---   })

local M = {}

---@class discourse.LatexConfig
---@field compiler string "lualatex" | "pdflatex"
---@field viewer string shell command template for opening PDFs
---@field output_dir string directory for generated .tex/.pdf artifacts

---@class discourse.SsConfig
---@field enabled boolean
---@field mode "simple" | "dual" | "bracket"
---@field keymaps table<string, string|false>

---@class discourse.Config
---@field latex discourse.LatexConfig
---@field ss discourse.SsConfig
---@field phrase table

M.defaults = {
  latex = {
    compiler = "lualatex", -- or "pdflatex"
    viewer = "xdg-open",
    output_dir = "/tmp/discourse_diagramming",
  },
  ss = {
    enabled = true,
    mode = "simple", -- "simple" | "dual" | "bracket"
    taxonomy = "default", -- active vocabulary name (see taxonomy.toml)
    label_style = "abbrev", -- "abbrev" | "full" (HEAD uppercase, support lowercase)
    bracket_labels = false, -- true wraps margin labels as [H]/[rst]; false uses bare H/rst
    keymaps = {
      pick_relation = "<leader>sr",
      group = "<leader>ss",
      ungroup = "<leader>su",
    },
  },
  phrase = {
    enabled = true,
    punct = "[.,!?;:]",
    clean = {
      strip_digits = true, -- remove verse numbers when cleaning
      split_on = "[.,!?;:]", -- split pattern for clean_and_split
    },
    connectors = {
      "->",
      "[because]",
      "[although]",
      "[therefore]",
      "[but]",
      "[and]",
      "[if]",
      "[since]",
      "[while]",
      "[unless]",
    },
    keymaps = {
      indent = "<leader>pi",
      outdent = "<leader>po",
      move_up = "<leader>pu",
      move_down = "<leader>pd",
      connector = "<leader>pc",
      ["break"] = "<leader>ps",
      next_punct = "<leader>pf",
      prev_punct = "<leader>pb",
      clean = "<leader>pclean",
    },
  },
}

---@type discourse.Config
M.options = vim.deepcopy(M.defaults)

--- Deep-merge user options over the currently resolved options.
---@param opts table|nil
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", M.options, opts or {})
end

--- Resolve options for a section (e.g. "latex", "ss") or the whole table.
---@param section string|nil
---@return table
function M.get(section)
  if section then
    return M.options[section] or {}
  end
  return M.options
end

return M
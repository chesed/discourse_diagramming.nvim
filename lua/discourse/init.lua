--- Public entry point: require("discourse").setup(opts).
---
--- Module loading (ss/phrase commands, keymaps, autocommands) is wired in
--- Milestone 1.5 via plugin/discourse.lua; this file stays minimal for now.

local config = require("discourse.config")
local taxonomy = require("discourse.taxonomy")

local M = {}

--- Deep-merge user options into the plugin defaults.
---@param opts table|nil see README.md for the schema
function M.setup(opts)
  config.setup(opts)

  -- Vocabulary orchestration: load the taxonomy file (default: repo
  -- taxonomy.toml, or ss.taxonomy_file), activate the requested vocabulary,
  -- then merge any user-supplied relationship entries session-only.
  taxonomy.ensure()
  local ss_opts = opts and opts.ss
  if ss_opts and ss_opts.taxonomy_file then
    taxonomy.load(ss_opts.taxonomy_file)
  end
  if ss_opts and ss_opts.taxonomy then
    taxonomy.set_active(ss_opts.taxonomy)
  end
  if ss_opts and ss_opts.relationships then
    taxonomy.merge_relationships(ss_opts.relationships)
  end

  -- phrase module: commands + keymaps from resolved config (disabled by
  -- phrase.enabled = false)
  if (config.get("phrase") or {}).enabled ~= false then
    require("discourse.phrase").setup(opts)
  end
end

--- Currently resolved options (whole table, or one section by name).
---@param section string|nil
---@return table
function M.options(section)
  return config.get(section)
end

return M
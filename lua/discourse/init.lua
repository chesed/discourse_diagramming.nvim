--- Public entry point: require("discourse").setup(opts).
---
--- Module loading (ss/phrase commands, keymaps, autocommands) is wired in
--- Milestone 1.5 via plugin/discourse.lua; this file stays minimal for now.

local config = require("discourse.config")

local M = {}

--- Deep-merge user options into the plugin defaults.
---@param opts table|nil see README.md for the schema
function M.setup(opts)
  config.setup(opts)

  -- Forward the ss relationship taxonomy to the ss module registry
  -- (merge-by-tag). The ss module itself is only loaded when the user
  -- supplies ss options, keeping startup cheap for phrase-only users.
  local ss_opts = opts and opts.ss
  if ss_opts and ss_opts.relationships then
    require("discourse.ss.config").merge_relationships(ss_opts.relationships)
  end
end

--- Currently resolved options (whole table, or one section by name).
---@param section string|nil
---@return table
function M.options(section)
  return config.get(section)
end

return M
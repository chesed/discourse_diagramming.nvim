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
end

--- Currently resolved options (whole table, or one section by name).
---@param section string|nil
---@return table
function M.options(section)
  return config.get(section)
end

return M
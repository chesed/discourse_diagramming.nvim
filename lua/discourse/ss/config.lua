--- ss module configuration: DEPRECATED relationship shims.
---
--- Relationship vocabularies now live in `discourse.taxonomy` (loaded from
--- taxonomy.toml). This module keeps its former API as thin delegating shims so
--- existing callers keep working; new code should use `discourse.taxonomy`.

local taxonomy = require("discourse.taxonomy")

local M = {}

---@class discourse.ss.Relation
---@field tag string canonical tag as written in `[Tag]`
---@field category string dotted category id path (see taxonomy.toml)
---@field desc string short description shown in the relationship picker
---@field latex string|nil optional LaTeX formatting override

--- Merge entries into the active vocabulary by tag.
---@deprecated use discourse.taxonomy.merge_relationships
---@param entries discourse.ss.Relation[]|nil
function M.merge_relationships(entries)
  taxonomy.merge_relationships(entries)
end

--- Exact-tag lookup in the active vocabulary.
---@deprecated use discourse.taxonomy.find_relationship
---@param tag string
---@return discourse.ss.Relation|nil
function M.find_relationship(tag)
  return taxonomy.find_relationship(tag)
end

--- Reload the active taxonomy file.
---@deprecated use discourse.taxonomy.reset
function M.reset_relationships()
  taxonomy.reset()
end

return M
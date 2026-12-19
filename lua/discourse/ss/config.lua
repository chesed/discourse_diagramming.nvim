--- ss module configuration: the default relationship taxonomy and lookup
--- helpers.
---
--- Plugin-wide options (latex compiler/viewer, ss.mode, keymaps) live in
--- `discourse.config` (shared). This module owns only the ss-specific
--- relationship registry. User entries supplied via
--- `require("discourse").setup({ ss = { relationships = { ... } } })` are
--- merged into the defaults by `tag` (see `M.merge_relationships`).

local M = {}

---@class discourse.ss.Relation
---@field tag string canonical tag as written in `[Tag]`
---@field category string "nuclear" | "coordinate" | "subordinate"
---@field desc string short description shown in the relationship picker
---@field latex string|nil optional LaTeX formatting override

---@type discourse.ss.Relation[]
M.default_relationships = {
  { tag = "HEAD", category = "nuclear", desc = "Main proposition / nucleus" },
  { tag = "Series", category = "coordinate", desc = "Coordinate item in a series" },
  { tag = "Ground", category = "subordinate", desc = "Reason or basis (gar / hoti)" },
  { tag = "Inference", category = "subordinate", desc = "Logical conclusion (oun / ara)" },
  { tag = "Means", category = "subordinate", desc = "Instrument or agency" },
  { tag = "Purpose", category = "subordinate", desc = "Intended goal (hina)" },
  { tag = "Explanation", category = "subordinate", desc = "Clarification or epexegetical" },
  { tag = "Restatement", category = "coordinate", desc = "Saying the same thing in other words" },
  { tag = "Concession", category = "subordinate", desc = "Contrary circumstance (although)" },
  { tag = "Contraexpectation", category = "nuclear", desc = "Unexpected outcome (nevertheless)" },
}

---@type discourse.ss.Relation[]
M.relationships = vim.deepcopy(M.default_relationships)

--- Merge user relationship entries into the registry, keyed by `tag`:
--- an entry with an existing tag replaces that default in place (position
--- preserved); new tags are appended. Entries without a tag are ignored.
---@param entries discourse.ss.Relation[]|nil
function M.merge_relationships(entries)
  if not entries then
    return
  end
  for _, entry in ipairs(entries) do
    if entry.tag then
      local replaced = false
      for i, existing in ipairs(M.relationships) do
        if existing.tag == entry.tag then
          M.relationships[i] = vim.tbl_extend("force", existing, entry)
          replaced = true
          break
        end
      end
      if not replaced then
        M.relationships[#M.relationships + 1] = entry
      end
    end
  end
end

--- Exact-tag lookup. DSL tags are case-sensitive as written by the user;
--- this returns nil for unknown tags (the parser itself accepts free-form
--- tags — the registry only drives the picker and optional validation).
---@param tag string
---@return discourse.ss.Relation|nil
function M.find_relationship(tag)
  for _, rel in ipairs(M.relationships) do
    if rel.tag == tag then
      return rel
    end
  end
  return nil
end

--- Restore the registry to factory defaults (tests, reload flows).
function M.reset_relationships()
  M.relationships = vim.deepcopy(M.default_relationships)
end

return M
--- Relationship vocabularies (taxonomy), loaded from a TOML file.
---
--- A vocabulary is a named set: a hierarchical category tree plus its
--- relationship tags. The picker lists the ACTIVE vocabulary; users switch via
--- config ss.taxonomy and supply their own file via ss.taxonomy_file.
---
--- File shape (see taxonomy.toml in the repo root for a worked example):
---   [vocab.<name>]                  designation = "display name"
---   [vocab.<name>.categories.<id>] designation / description; children are
---                                    nested under further headers
---   [[vocab.<name>.relations]]      tag / category (dotted id path) / description
---
--- A category node's children are any keys besides `designation`/`description`.

local toml = require("discourse.util.toml")

local M = {}

---@type table<string, { designation: string, categories: table, relations: table[] }>
M.vocabularies = {}
M.active = "default"
M.file = nil

--- Repo-root taxonomy.toml, derived from this module's own source path.
---@return string
function M.default_path()
  local src = debug.getinfo(1, "S").source:sub(2)
  -- .../lua/discourse/taxonomy.lua -> repo root
  local dir = src
  for _ = 1, 3 do
    dir = vim.fn.fnamemodify(dir, ":h")
  end
  return dir .. "/taxonomy.toml"
end

--- Load a taxonomy file, replacing the whole vocabulary set.
---@param path string|nil defaults to the repo taxonomy.toml
---@return table<string, table> vocabularies
function M.load(path)
  path = path or M.default_path()
  local data = toml.read(path) or {}
  local vocabs = data.vocab or {}
  M.vocabularies = {}
  for name, v in pairs(vocabs) do
    M.vocabularies[name] = {
      designation = v.designation or name,
      categories = v.categories or {},
      relations = v.relations or {},
    }
  end
  M.file = path
  if not M.vocabularies[M.active] then
    -- fall back to the alphabetically first vocabulary rather than an empty UI
    local names = vim.tbl_keys(M.vocabularies)
    table.sort(names)
    local prev = M.active
    M.active = names[1] or M.active
    if M.active ~= prev then
      vim.notify(
        ("discourse: vocabulary %q not in %s; using %q"):format(prev, path, tostring(M.active)),
        vim.log.levels.WARN
      )
    end
  end
  return M.vocabularies
end

---@return table|nil active vocabulary
function M.active_vocab()
  return M.vocabularies[M.active]
end

--- Activate a vocabulary by name; errors (notify) on unknown names.
---@param name string
---@return boolean ok
function M.set_active(name)
  if M.vocabularies[name] then
    M.active = name
    return true
  end
  vim.notify(("discourse: unknown vocabulary %q"):format(tostring(name)), vim.log.levels.ERROR)
  return false
end

---@return table[] relations of the active vocabulary
function M.relations()
  local vocab = M.active_vocab()
  return vocab and vocab.relations or {}
end

--- Children of a category node: table-valued keys (scalar keys like
--- designation/description/attach are the node's own metadata). Sorted.
---@param node table
---@return string[]
function M.category_children(node)
  local out = {}
  for key, value in pairs(node or {}) do
    if type(value) == "table" then
      out[#out + 1] = key
    end
  end
  table.sort(out)
  return out
end

--- Resolve a dotted category id path ("subordinate.restatement") to a node.
---@param path string
---@return table|nil
function M.find_category(path)
  local node = M.active_vocab() and M.active_vocab().categories
  if not node then
    return nil
  end
  for part in path:gmatch("[^%.]+") do
    if type(node) ~= "table" then
      return nil
    end
    node = node[part]
  end
  return node
end

--- All category id paths in the active vocabulary, sorted (intermediates
--- included: a parent id is itself a valid category).
---@return string[]
function M.all_category_paths()
  local out = {}
  local function walk(node, prefix)
    for _, child in ipairs(M.category_children(node)) do
      local path = prefix == "" and child or (prefix .. "." .. child)
      out[#out + 1] = path
      walk(node[child], path)
    end
  end
  local vocab = M.active_vocab()
  walk(vocab and vocab.categories or {}, "")
  table.sort(out)
  return out
end

--- Display path for a relation's category: designations joined by " › ".
--- Falls back to the raw id path when the category is unknown.
---@param rel table
---@return string
function M.category_path(rel)
  local id = rel and rel.category
  if not id or id == "" then
    return "—"
  end
  local node = M.find_category(id)
  if not node then
    return id
  end
  local parts = {}
  local cur = M.active_vocab().categories
  for part in id:gmatch("[^%.]+") do
    cur = cur[part]
    parts[#parts + 1] = cur.designation or part
  end
  return table.concat(parts, " › ")
end

--- Create missing category nodes for a dotted id path (session-local).
---@param path string
---@return table|nil the created/found node
function M.ensure_category(path)
  if not path or path == "" then
    return nil
  end
  local vocab = M.active_vocab()
  if not vocab then
    return nil
  end
  local cur = vocab.categories
  for part in path:gmatch("[^%.]+") do
    if type(cur) ~= "table" then
      return nil
    end
    if cur[part] == nil then
      cur[part] = { designation = part }
    end
    cur = cur[part]
  end
  return cur
end

--- Merge entries into the ACTIVE vocabulary by tag: an existing tag is replaced
--- in place, a new tag appends. Entries without a tag are ignored.
---@param entries table[]
function M.merge_relationships(entries)
  local vocab = M.active_vocab()
  if not vocab then
    return
  end
  for _, entry in ipairs(entries or {}) do
    if entry.tag then
      local replaced = false
      for i, existing in ipairs(vocab.relations) do
        if existing.tag == entry.tag then
          vocab.relations[i] = vim.tbl_extend("force", existing, entry)
          replaced = true
          break
        end
      end
      if not replaced then
        vocab.relations[#vocab.relations + 1] = entry
      end
    end
  end
end

--- Exact-tag lookup in the active vocabulary.
---@param tag string
---@return table|nil
function M.find_relationship(tag)
  for _, rel in ipairs(M.relations()) do
    if rel.tag == tag then
      return rel
    end
  end
  return nil
end

--- Attachment rule for a relation: how grouping treats a selection labeled
--- with it. Resolution order: relation's own `attach` > nearest category
--- `attach` walking up the category path > "child-of-previous".
--- Rules: "root" (selection becomes root-level group), "sibling" (selection
--- stays at the anchor's level), "child-of-previous" (selection indents one
--- level under the anchor, via its grouping line).
---@param rel table
---@return string
function M.attach_for(rel)
  if rel and rel.attach then
    return rel.attach
  end
  local id = rel and rel.category
  if not id or id == "" then
    return "child-of-previous"
  end
  local parts = {}
  for part in id:gmatch("[^%.]+") do
    parts[#parts + 1] = part
  end
  local vocab = M.active_vocab()
  local node = vocab and vocab.categories
  for i = #parts, 1, -1 do
    local path = table.concat(parts, ".", 1, i)
    local cat = M.find_category(path)
    if cat and cat.attach then
      return cat.attach
    end
  end
  return "child-of-previous"
end

--- Fallback abbreviations for common discourse labels when a relation entry
--- does not supply explicit `head_abbrev` / `support_abbrev`.
local DEFAULT_ABBREV = {
  head = "H",
  action = "ACT",
  manner = "mn",
  restatement = "rst",
  orientation = "ori",
  ground = "gnd",
  inference = "inf",
  means = "mns",
  purpose = "pur",
  result = "res",
  explanation = "exp",
  concession = "csv",
  concessive = "csv",
  contraexpectation = "ctx",
  series = "ser",
  progression = "prg",
  alternative = "alt",
  comparison = "cmp",
  negative = "neg",
  positive = "pos",
  question = "q",
  answer = "ans",
  idea = "id",
  bilateral = "bil",
  conditional = "cnd",
  temporal = "tmp",
  locative = "loc",
  situation = "sit",
  response = "rsp",
}

---@param raw string|nil
---@return string|nil
local function default_abbrev(raw)
  if not raw or raw == "" then
    return nil
  end
  local key = raw:lower()
  if DEFAULT_ABBREV[key] then
    return DEFAULT_ABBREV[key]
  end
  if #raw <= 3 then
    return raw
  end
  return raw:sub(1, 3)
end

--- Resolve pair labels and default head placement for a relation tag.
--- Casing is enforced universally: HEAD = ALL CAPS, support = all lowercase.
---@param rel table|nil relation entry from the active vocabulary
---@param style "abbrev"|"full"|nil defaults to config ss.label_style ("abbrev")
---@param fallback_tag string|nil raw tag string when rel is nil
---@return { head: "first"|"last"|"equal", head_label: string|nil, support_label: string|nil }
function M.pair_labels(rel, style, fallback_tag)
  if not style then
    local cfg = require("discourse.config").get("ss")
    style = (cfg and cfg.label_style) or "abbrev"
  end
  local tag = (rel and rel.tag) or fallback_tag or ""
  local attach = rel and M.attach_for(rel) or "child-of-previous"

  -- Determine default head placement.
  local head_dir = rel and rel.head or nil
  if not head_dir then
    if attach == "sibling" and not tag:find("-", 1, true) then
      head_dir = "equal"
    elseif tag:lower():match("%-head$") or tag:lower():match("^orientation") then
      head_dir = "last"
    else
      head_dir = "first"
    end
  end

  local head_full = rel and rel.head_full or nil
  local head_abbrev = rel and rel.head_abbrev or nil
  local supp_full = rel and rel.support_full or nil
  local supp_abbrev = rel and rel.support_abbrev or nil

  if not head_full or not supp_full then
    local a, b = tag:match("^([^%-]+)%-(.+)$")
    if a and b then
      if head_dir == "last" then
        supp_full = supp_full or a
        head_full = head_full or b
      else
        head_full = head_full or a
        supp_full = supp_full or b
      end
    elseif head_dir == "equal" then
      supp_full = supp_full or tag
    elseif tag:upper() == "HEAD" then
      head_full = head_full or "HEAD"
    else
      head_full = head_full or "HEAD"
      supp_full = supp_full or tag
    end
  end

  head_abbrev = head_abbrev or default_abbrev(head_full)
  supp_abbrev = supp_abbrev or default_abbrev(supp_full)

  local h_raw = (style == "full") and head_full or head_abbrev
  local s_raw = (style == "full") and supp_full or supp_abbrev

  return {
    head = head_dir,
    head_label = (head_dir ~= "equal" and h_raw and h_raw ~= "") and h_raw:upper() or nil,
    support_label = (s_raw and s_raw ~= "") and s_raw:lower() or nil,
  }
end

--- Reload the file (tests, reload flows).
function M.reset()
  M.load(M.file or M.default_path())
end

--- Lazy-load the default taxonomy file on first use.
function M.ensure()
  if next(M.vocabularies) == nil then
    M.load()
  end
end

return M
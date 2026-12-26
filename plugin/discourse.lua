--- Bootstrap for discourse_diagramming.nvim.
---
--- Registers the ss user commands; every handler lazy-requires its module on
--- first invocation so startup stays cheap. No keymaps are hardcoded here:
--- keymaps belong in the user's config (see README).

if vim.g.loaded_discourse_diagramming then
  return
end
vim.g.loaded_discourse_diagramming = true

local MODES = { "simple", "dual", "bracket" }

---@param arg_lead string
---@return string[]
local function complete_mode(arg_lead)
  local out = {}
  for _, mode in ipairs(MODES) do
    if mode:find(arg_lead, 1, true) == 1 then
      out[#out + 1] = mode
    end
  end
  return out
end

vim.api.nvim_create_user_command("SSPreview", function()
  require("discourse.ss.preview").toggle()
end, { desc = "Toggle the live ss diagram preview" })

vim.api.nvim_create_user_command("SSMode", function(cmd)
  require("discourse.ss").set_mode(cmd.args)
end, {
  nargs = "?",
  complete = function(arg_lead)
    return complete_mode(arg_lead)
  end,
  desc = "Set (or report) the buffer-local ss diagram mode",
})

vim.api.nvim_create_user_command("SSPickRelation", function(cmd)
  require("discourse.ss.picker").pick(cmd)
end, { desc = "Open the relationship picker", range = true })

vim.api.nvim_create_user_command("SSGroup", function(cmd)
  local first, last = require("discourse.ss.group").selection_range()
  if first == last then
    require("discourse.ss.group").flow_start(0, first)
  else
    require("discourse.ss.group").dialog_open(0, first, last)
  end
end, { desc = "Group the selection (single line: j/k flow; range: group dialog)", range = true })

vim.api.nvim_create_user_command("SSSubHeadFirst", function()
  local first, last = require("discourse.ss.group").selection_range()
  require("discourse.ss.group").apply(0, first, last, "head-first")
end, { desc = "Group the selection: first line is the head, rest subordinate below" })

vim.api.nvim_create_user_command("SSSubHeadLast", function()
  local first, last = require("discourse.ss.group").selection_range()
  require("discourse.ss.group").apply(0, first, last, "head-last")
end, { desc = "Group the selection: last line is the head, rest subordinate above" })

vim.api.nvim_create_user_command("SSUngroup", function()
  local first, last = require("discourse.ss.group").selection_range()
  require("discourse.ss.group").apply(0, first, last, "ungroup")
end, { desc = "Move the selection one level out", range = true })

vim.api.nvim_create_user_command("SSSwapHead", function()
  local first, last = require("discourse.ss.group").selection_range()
  require("discourse.ss.group").apply(0, first, last, "swap")
end, { desc = "Exchange head/support roles between the selection's end lines", range = true })

vim.api.nvim_create_user_command("SSRefresh", function()
  require("discourse.ss.group").apply(0, 1, vim.api.nvim_buf_line_count(0), "refresh")
end, { desc = "Re-emit the buffer's margins from its parsed structure" })

for _, kind in ipairs({ "text", "html", "markdown", "latex" }) do
  local name = "SSExport" .. kind:sub(1, 1):upper() .. kind:sub(2)
  vim.api.nvim_create_user_command(name, function()
    require("discourse.ss").export_command(kind)
  end, { desc = ("Export the ss diagram as %s"):format(kind) })
end
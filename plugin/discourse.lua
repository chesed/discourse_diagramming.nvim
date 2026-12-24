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

for _, kind in ipairs({ "text", "html", "markdown", "latex" }) do
  local name = "SSExport" .. kind:sub(1, 1):upper() .. kind:sub(2)
  vim.api.nvim_create_user_command(name, function()
    require("discourse.ss").export_command(kind)
  end, { desc = ("Export the ss diagram as %s"):format(kind) })
end
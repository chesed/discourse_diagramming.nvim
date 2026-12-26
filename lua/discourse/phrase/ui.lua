--- phrase UI: connector selection and insertion.
---
--- Connector list comes from config (phrase.connectors); selection routes
--- through discourse.util.picker so telescope/snacks work when installed;
--- insertion guards against duplicates (a connector already at line start is
--- not prepended again).

local config = require("discourse.config")
local picker = require("discourse.util.picker")

local M = {}

--- Configured connector list.
---@return string[]
function M.get_connectors()
  local cfg = config.get("phrase") or {}
  return cfg.connectors or {}
end

--- Prepend `choice` to the cursor line unless it already starts with it.
---@param choice string
---@return boolean inserted false when a duplicate was skipped
function M.insert_connector_by_choice(choice)
  local b = vim.api.nvim_get_current_buf()
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local line = vim.api.nvim_buf_get_lines(b, row - 1, row, false)[1]
  if not line then
    return false
  end
  if line:match("^" .. vim.pesc(choice) .. "%s") then
    return false
  end
  vim.api.nvim_buf_set_lines(b, row - 1, row, false, { choice .. " " .. line })
  return true
end

--- Open the connector picker; invokes on_choice with the selection.
---@param on_choice fun(choice: string)
function M.choose_connector(on_choice)
  picker.select({
    items = M.get_connectors(),
    prompt = "Select a connector: ",
    on_choice = function(choice)
      on_choice(choice)
    end,
  })
end

return M
--- Thin wrapper around vim.ui.select.
---
--- telescope.nvim and snacks.nvim transparently replace vim.ui.select with
--- their own pickers, so routing through this wrapper keeps every module
--- compatible with whichever UI is installed. The wrapper's job is small on
--- purpose: normalize cancellation and provide a sane default formatter.

local M = {}

---@class discourse.picker.Options
---@field items any[] candidate list
---@field prompt string|nil picker prompt text
---@field format_item fun(item: any): string|nil custom formatter (see default below)
---@field on_choice fun(item: any, idx: integer|nil) invoked with the selection; never called on cancel
---@field on_cancel fun()|nil invoked when the user cancels (nil choice)

--- Default formatter: strings pass through, tables expose .label/.name/[1].
---@param item any
---@return string
local function default_format(item)
  if type(item) == "string" then
    return item
  end
  if type(item) == "table" then
    return item.label or item.name or tostring(item[1] or "")
  end
  return tostring(item)
end

--- Show a selection UI. Cancellation (choice == nil) invokes opts.on_cancel
--- when provided, so callers that need cancel semantics can have them.
---@param opts discourse.picker.Options
function M.select(opts)
  vim.ui.select(opts.items or {}, {
    prompt = opts.prompt or "Select:",
    format_item = opts.format_item or default_format,
  }, function(choice, idx)
    if choice == nil then
      if opts.on_cancel then
        opts.on_cancel()
      end
      return
    end
    if opts.on_choice then
      opts.on_choice(choice, idx)
    end
  end)
end

return M
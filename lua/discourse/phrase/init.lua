--- phrase module bootstrap: commands and keymaps.
---
--- Keymaps and commands are registered by setup() from resolved config
--- (phrase.keymaps), never at require time, so a user who disables the
--- module or remaps keys is never fought by startup side effects.

local core = require("discourse.phrase.core")
local ui = require("discourse.phrase.ui")
local config = require("discourse.config")

local M = {}

--- Register phrase commands and keymaps from resolved config.
---@param opts table|nil optional overrides (merged into config by the caller)
function M.setup(opts)
  if opts then
    config.setup(opts)
  end
  local k = (config.get("phrase") or {}).keymaps or {}

  local function command(name, fn)
    pcall(vim.api.nvim_del_user_command, name)
    vim.api.nvim_create_user_command(name, fn, {})
  end

  command("PhraseIndent", function() core.indent_phrase() end)
  command("PhraseOutdent", function() core.outdent_phrase() end)
  command("PhraseMoveUp", function() core.move_phrase_up() end)
  command("PhraseMoveDown", function() core.move_phrase_down() end)
  command("PhraseBreak", function() core.break_line() end)
  command("PhraseNextPunct", function() core.jump_after_next_punct() end)
  command("PhrasePrevPunct", function() core.jump_before_prev_punct() end)
  command("PhraseClean", function() core.clean_and_split() end)
  command("PhraseConnector", function()
    ui.choose_connector(function(choice)
      ui.insert_connector_by_choice(choice)
    end)
  end)

  local function map(key, name, desc)
    if type(key) == "string" and key ~= "" then
      pcall(vim.keymap.del, "n", key)
      vim.keymap.set("n", key, "<cmd>" .. name .. "<CR>", { desc = desc })
    end
  end
  map(k.indent, "PhraseIndent", "phrase: indent block")
  map(k.outdent, "PhraseOutdent", "phrase: outdent block")
  map(k.move_up, "PhraseMoveUp", "phrase: move block up")
  map(k.move_down, "PhraseMoveDown", "phrase: move block down")
  map(k.connector, "PhraseConnector", "phrase: insert connector")
  map(k["break"], "PhraseBreak", "phrase: break line")
  map(k.next_punct, "PhraseNextPunct", "phrase: jump after next punctuation")
  map(k.prev_punct, "PhrasePrevPunct", "phrase: jump before previous punctuation")
  map(k.clean, "PhraseClean", "phrase: clean and split")
end

return M
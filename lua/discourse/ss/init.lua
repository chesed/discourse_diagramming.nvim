local M = {}
local parser = require("bracketing.parser")
local renderer = require("bracketing.renderer")
local config = require("bracketing.config")

function M.setup(opts)
	config.setup(opts)

	vim.api.nvim_create_user_command("BracketingRender", function()
		M.render_buffer()
	end, {})
end

function M.render_buffer()
	local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	local root_nodes = parser.parse(lines)
	local tex_content = renderer.render(root_nodes)

	local output_dir = vim.fn.expand("%:p:h")
	if vim.fn.isdirectory(output_dir) == 0 then
		vim.fn.mkdir(output_dir, "p")
	end

	local base_name = "bracketing_output"
	local tex_file = output_dir .. "/" .. base_name .. ".tex"
	local pdf_file = output_dir .. "/" .. base_name .. ".pdf"

	local f = io.open(tex_file, "w")
	if f then
		f:write(tex_content)
		f:close()
	else
		vim.api.nvim_err_writeln("Could not write to " .. tex_file)
		return
	end

	-- Compile
	local cmd = string.format("cd %s && %s %s", output_dir, config.options.compiler, tex_file)
	vim.fn.jobstart(cmd, {
		on_exit = function(_, exit_code)
			if exit_code == 0 then
				vim.notify("Bracketing: Render successful")
				local view_cmd = string.format("%s %s", config.options.viewer, pdf_file)
				vim.fn.jobstart(view_cmd)
			else
				vim.api.nvim_err_writeln("Bracketing: LaTeX compilation failed")
			end
		end,
		stdout_buffered = true,
		stderr_buffered = true,
	})
end

return M

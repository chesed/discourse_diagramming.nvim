local M = {}

M.defaults = {
  compiler = "pdflatex",
  viewer = "xdg-open",
  output_dir = "/tmp/bracketing",
}

M.options = {}

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", M.defaults, opts or {})
end

return M

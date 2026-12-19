local M = {}

function M.render(root_nodes)
  local lines = {}
  table.insert(lines, "\\documentclass{article}")
  table.insert(lines, "\\usepackage[utf8]{inputenc}")
  table.insert(lines, "\\usepackage{tikz}")
  table.insert(lines, "\\usepackage[margin=1in]{geometry}")
  table.insert(lines, "\\begin{document}")
  table.insert(lines, "\\pagestyle{empty}")
  table.insert(lines, "\\begin{tikzpicture}[yscale=-0.8, xscale=1.5]")

  local max_depth = 0
  local function find_max_depth(nodes, depth)
    for _, node in ipairs(nodes) do
      if depth > max_depth then max_depth = depth end
      find_max_depth(node.children, depth + 1)
    end
  end
  find_max_depth(root_nodes, 0)

  local text_x = max_depth + 1

  local function render_node(node, depth)
    local y = node.line_index
    local x = depth

    -- Draw horizontal line to text
    table.insert(lines, string.format("  \\draw (%f, %d) -- (%f, %d);", x, y, text_x, y))
    
    -- Render text
    -- Escape LaTeX special characters in node.text if necessary, but for now just use it
    local escaped_text = node.text:gsub("([&%%$#{}_])", "\\%1")
    table.insert(lines, string.format("  \\node[anchor=west] at (%f, %d) {%s};", text_x, y, escaped_text))

    if #node.children > 0 then
      local first_child_y = node.children[1].line_index
      local last_child_y = node.children[#node.children].line_index
      local child_x = depth + 0.5

      -- Vertical bracket spanning all children
      table.insert(lines, string.format("  \\draw (%f, %d) -- (%f, %d);", child_x, first_child_y, child_x, last_child_y))

      -- Connection from parent to bracket
      -- Draw horizontal from parent to the x-coord of the bracket
      table.insert(lines, string.format("  \\draw (%f, %d) -- (%f, %d);", child_x - 0.5, y, child_x, y))
      
      -- If the first child is below the parent, draw a vertical line from parent's Y to first child's Y
      if first_child_y > y then
        table.insert(lines, string.format("  \\draw (%f, %d) -- (%f, %d);", child_x, y, child_x, first_child_y))
      elseif first_child_y < y then
        -- This shouldn't happen with standard indentation, but for safety:
        table.insert(lines, string.format("  \\draw (%f, %d) -- (%f, %d);", child_x, y, child_x, first_child_y))
      end

      for _, child in ipairs(node.children) do
        -- Horizontal line from bracket to child
        table.insert(lines, string.format("  \\draw (%f, %d) -- (%f, %d);", child_x, child.line_index, child_x + 0.5, child.line_index))
        
        -- Label on the horizontal line
        if child.label then
          local escaped_label = child.label:gsub("([&%%$#{}_])", "\\%1")
          table.insert(lines, string.format("  \\node[above, font=\\scriptsize] at (%f, %d) {%s};", child_x + 0.25, child.line_index, escaped_label))
        end

        render_node(child, depth + 1)
      end
    end
  end

  for _, root in ipairs(root_nodes) do
    render_node(root, 0)
  end

  table.insert(lines, "\\end{tikzpicture}")
  table.insert(lines, "\\end{document}")

  return table.concat(lines, "\n")
end

return M

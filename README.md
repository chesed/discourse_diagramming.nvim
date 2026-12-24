# discourse_diagramming.nvim

A unified Neovim plugin for exegetical and discourse-diagramming tools, including Semantic Structure, thought flow, and syntactical diagrams.

> **Status:** Early consolidation. The first module targeted for feature completeness is **`ss`** (Semantic Structure diagrams). See [PLANS.md](PLANS.md) for the roadmap and [AGENTS.md](AGENTS.md) for architecture and contributor/agent guidelines.

## Modules

| Module | Status | Description |
| :--- | :--- | :--- |
| **`ss`** | Priority #1 (in design) | Semantic Structure diagrams from an indentation-and-tag DSL, with 3 render modes (Simple tree, Dual-column display, Biblearc left-bracketing), live preview, relationship picker, and text/HTML/Markdown/LaTeX export over a canonical Unicode grid. |
| **`phrase`** | Migrating | Thought-flow phrasing tools: block indent/outdent/move, logical connectors, punctuation navigation, and text cleanup. |
| *Future* | Planned | Additional diagramming tools (e.g., arcing, chiasm, sentence flow) as sibling modules under `lua/discourse/<module>/`. |

## Installation (`lazy.nvim`)

```lua
{
  "chesed/discourse_diagramming.nvim",
  opts = {
    latex = {
      compiler = "lualatex", -- or "pdflatex"
      viewer = "xdg-open",
      output_dir = "/tmp/discourse_diagramming",
    },
    ss = {
      enabled = true,
      mode = "simple", -- "simple" | "dual" | "bracket"
      keymaps = {
        pick_relation = "<leader>sr",
      },
    },
    phrase = {
      enabled = true,
    },
  },
}
```

## `ss` — Semantic Structure Diagrams

Write indentation-based propositions with bracketed relation tags in any of these containers — all funnel into the same parser:

- a standalone `.discourse` file (whole buffer),
- a LaTeX `\begin{discourse-ss}[mode=...] ... \end{discourse-ss}` environment.
- a fenced Markdown ```` ```discourse-ss ```` block,
- nested Markdown bullet lists (`- `, `* `, `1. ` markers are stripped; indentation is the hierarchy).

```text
[HEAD] He is the image of the invisible God, the firstborn of all creation.
      [Ground] For by him all things were created,
         [Explanation]
            [Series] in heaven and on earth,
            [Series] visible and invisible,
               [Series] whether thrones
               [Series] or dominions
               [Series] or rulers
               [Series] or authorities
      [Restatement] all things were created through him and for him.
```

### Commands

Available (registered by `plugin/discourse.lua` at startup):

- `:SSPreview` — toggle the live preview window (re-renders on `TextChanged` / `InsertLeave`)
- `:SSMode {simple|dual|bracket}` — set the buffer-local render mode (tab completion; no arg reports current)
- `:SSExportText` — write the rendered grid to `<name>.txt`
- `:SSExportHtml` — write the grid inside a `<pre>` block + mono CSS
- `:SSExportMarkdown` — write the grid inside a fenced code block
- `:SSExportLatex` — write the grid wrapped in a monospace verbatim environment

All four write **next to the source file** by default; scratch/unamed buffers fall back to `latex.output_dir`.

Planned (milestone 1.5):

- `:SSPreview` — toggle live preview split/float (updates on `TextChanged` / `InsertLeave`)
- `:SSMode {simple|dual|bracket}` — switch or cycle the active render mode
- `:SSPickRelation` — open the interactive relationship picker (`vim.ui.select`)

### Mode Resolution Precedence

1. Environment option flag (e.g., `\begin{discourse-ss}[mode=bracket]`)
2. Buffer-local override (`:SSMode`)
3. `setup()` default (`ss.mode`)

## Requirements

- Neovim >= 0.9
- Optional: `telescope.nvim` or `snacks.picker` (enhanced `vim.ui.select` UI)
- Optional: `lualatex` or `pdflatex` + a PDF viewer (for `:SSExportLatex`)

## Documentation

- [PLANS.md](PLANS.md) — Roadmap & feature-completion checklist (`ss` first)
- [AGENTS.md](AGENTS.md) — Unified plugin architecture & local agent instructions
- [ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md) — Detailed specification for the `ss` module

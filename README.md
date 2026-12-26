# discourse_diagramming.nvim

A unified Neovim plugin for exegetical and discourse-diagramming tools, including Semantic Structure, thought flow, and syntactical diagrams.

> **Status:** Early consolidation. The first module targeted for feature completeness is **`ss`** (Semantic Structure diagrams). See [PLANS.md](PLANS.md) for the roadmap and [AGENTS.md](AGENTS.md) for architecture and contributor/agent guidelines.

## Modules

| Module | Status | Description |
| :--- | :--- | :--- |
| **`ss`** | Priority #1 (in design) | Semantic Structure diagrams from an indentation-and-tag DSL, with 3 render modes (Simple tree, Dual-column display, Biblearc left-bracketing), live preview, relationship picker, and text/HTML/Markdown/LaTeX export over a canonical Unicode grid. |
| **`phrase`** | Stabilized (Milestone 2) | Thought-flow phrasing tools: block indent/outdent/move, logical connectors, punctuation navigation, and text cleanup; keymaps + commands from `phrase.keymaps` config. |
| *Future* | Planned | Additional diagramming tools (e.g., arcing, chiasm, sentence flow) as sibling modules under `lua/discourse/<module>/`. |

## Installation (`lazy.nvim`)

```lua
{
  "chesed/discourse_diagramming.nvim",
  branch = "master",      -- repo default branch may lag; pin explicitly
  main = "discourse",     -- lazy's module-name inference cannot guess this
  opts = {
    latex = {
      compiler = "lualatex", -- or "pdflatex"
      viewer = "xdg-open",
      output_dir = "/tmp/discourse_diagramming", -- scratch/unamed buffers only;
                                                 -- named buffers export beside their file
    },
    ss = {
      enabled = true,
      mode = "simple", -- "simple" | "dual" | "bracket"
      taxonomy = "default", -- default | biblearc | sil | your own via taxonomy_file
      keymaps = {
        pick_relation = "<leader>sr",
        group = "<leader>ss",
        ungroup = "<leader>su",
      },
    },
    phrase = {
      enabled = true,
    },
  },
}
```

Local development instead of a GitHub fetch (edits take effect on restart):

```lua
{
  dir = "/path/to/discourse_diagramming.nvim",
  name = "discourse_diagramming.nvim",
  main = "discourse",
  lazy = false,
  config = function(_, opts)
    require("discourse").setup(opts)
  end,
  opts = { ... },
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
- `:SSPickRelation` — relationship picker: place or replace `[Tag]` on the cursor line or across a visual selection; also triggered by `<leader>sr` (config `ss.keymaps.pick_relation`) and by typing `[` at tag position in insert mode
- `:SSGroup` — bottom-up grouping: on a single line enters the `j`/`k` grow-flow (`j` adds the next line, `k` removes one, `<CR>` confirms, `<Esc>` restores); on a visual range opens the float **group dialog** (`j`/`k` cursor line, `h`/`l` demote/promote prominence, `<CR>` writes back, `<Esc>`/`q` cancels, `g` graduates to the picker)
- `:SSSubHeadFirst` / `:SSSubHeadLast` — group the selection as a subordinate node with the head on the first / last line
- `:SSUngroup` — move the selection one level out
- `:SSExportText` — write the rendered grid to `<name>.txt`
- `:SSExportHtml` — write the grid inside a `<pre>` block + mono CSS
- `:SSExportMarkdown` — write the grid inside a fenced code block
- `:SSExportLatex` — write the grid wrapped in a monospace verbatim environment

All four write **next to the source file** by default; scratch/unamed buffers fall back to `latex.output_dir`.

Relationship vocabularies live in `taxonomy.toml` (default / biblearc / sil);
switch with `ss.taxonomy`, supply your own file with `ss.taxonomy_file`.

The file itself is the diagram: the left margin carries the Horizontal Tree
grammar (lead-in, junction glyphs, `[TAG]`, dash fill — see DESIGN.md). The
grouping commands maintain those margins; alignment is compact-left /
aligned-right by construction.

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

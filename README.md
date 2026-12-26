# discourse_diagramming.nvim

A unified Neovim plugin for exegetical and discourse-diagramming tools: Semantic Structure diagrams, thought-flow phrasing, and (eventually) syntactical diagrams — under one `discourse` namespace and one `require("discourse").setup()`.

> **Status:** `ss` is feature-complete (Milestone 1 + the 2026-12 margin-grammar redesign); `phrase` is stabilized (Milestone 2). All test suites green. See [PLANS.md](PLANS.md) for the roadmap, [DESIGN.md](DESIGN.md) for the formal margin grammar, and [AGENTS.md](AGENTS.md) for architecture and contributor/agent guidelines.

## Design philosophy

- **The file *is* the diagram.** You author plain text in any buffer; the left margin carries the structure (tree glyphs, `[TAG]` labels, dash fill) — the Horizontal Tree grammar. The grouping commands maintain those margins; nothing is ever hand-aligned.
- **Text-first, keyboard-only.** No GUI, no dedicated file type required — any text buffer is a valid diagram source (`.discourse`, LaTeX environments, Markdown fences, and plain scratch buffers all funnel into the same parser).
- **Bottom-up authoring.** Units first, grouping second, labeling last — or never. You should never need to know the final shape of a diagram upfront; `:SSGroup` grows it under the cursor, one line at a time.
- **One canonical artifact.** The Unicode grid rendered in your editor is the same set of bytes that lands on disk and embeds in your documents. LaTeX is an output container, never a layout engine.
- **Structure is the truth.** Grouping is indentation + margin glyphs; labels (`[TAG]`) are optional inline prefixes drawn from a swappable TOML vocabulary. Unlabeled groups are valid and stay valid.

## Modules

| Module | Status | Description |
| :--- | :--- | :--- |
| **`ss`** | Feature-complete (Milestone 1 + redesign) | Semantic Structure diagrams from the margin-grammar DSL, with 3 render modes (Simple tree, Dual-column display, Biblearc left-bracketing), live preview, relationship picker over TOML vocabularies, bottom-up grouping commands, and text/HTML/Markdown/LaTeX export over a canonical Unicode grid. |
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
      -- keymaps = { indent = "<leader>pi", outdent = "<leader>po", ... }
      -- connectors = { "->", "[because]", ... }, clean = { strip_digits = true, split_on = "[.,!?;:]" },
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
- `:SSGroup` — bottom-up grouping: on a single line enters the `j`/`k` grow-flow (`j` grows the group, `k` shrinks it, `<CR>` confirms, `<Esc>` restores); on a visual range opens the float **group dialog** (`j`/`k` cursor line, `h`/`l` demote/promote prominence, `<CR>` writes back, `<Esc>`/`q` cancels, `g` graduates to the picker); also on `<leader>ss`
- `:SSSubHeadFirst` / `:SSSubHeadLast` — group the selection as a subordinate node with the head on the first / last line
- `:SSSwapHead` — exchange head/support roles between the selection's end lines (order swap)
- `:SSUngroup` — move the selection one level out (`<leader>su`)
- `:SSRefresh` — re-emit the buffer's margins from its parsed structure (repair after hand edits)
- `:SSExportText` — write the rendered grid to `<name>.txt`
- `:SSExportHtml` — write the grid inside a `<pre>` block + mono CSS
- `:SSExportMarkdown` — write the grid inside a fenced code block
- `:SSExportLatex` — write the grid wrapped in a monospace verbatim environment

All exports write **next to the source file** by default; scratch/unamed buffers fall back to `latex.output_dir`.

Relationship vocabularies live in `taxonomy.toml` (default / biblearc / sil);
switch with `ss.taxonomy`, supply your own file with `ss.taxonomy_file`.

The file itself is the diagram: the left margin carries the Horizontal Tree
grammar (lead-in, junction glyphs, `[TAG]`, dash fill — see DESIGN.md). The
grouping commands maintain those margins; alignment is compact-left /
aligned-right by construction.

### Mode Resolution Precedence

1. Environment option flag (e.g., `\begin{discourse-ss}[mode=bracket]`)
2. Buffer-local override (`:SSMode`)
3. `setup()` default (`ss.mode`)

## `phrase` — Thought-Flow Phrasing

Block-level editing tools for plain-text buffers: shift/rotate the phrase block
under the cursor, insert logical connectors, navigate punctuation, and clean
verse numbers out of running text. Commands: `:PhraseIndent`, `:PhraseOutdent`,
`:PhraseMoveUp`, `:PhraseMoveDown`, `:PhraseBreak`, `:PhraseNextPunct`,
`:PhrasePrevPunct`, `:PhraseConnector`, `:PhraseClean`. Default keymaps (`<leader>pi` etc.) are configurable via `phrase.keymaps`; set any key to `false`/`""` to disable it. `phrase.clean.strip_digits` / `split_on` configure `:PhraseClean`.

## Requirements

- Neovim >= 0.9
- Optional: `telescope.nvim` or `snacks.picker` (enhanced `vim.ui.select` UI)
- Optional: `lualatex` or `pdflatex` + a PDF viewer (for `:SSExportLatex`)

## Documentation

- [PLANS.md](PLANS.md) — Roadmap & feature-completion checklist
- [DESIGN.md](DESIGN.md) — The Horizontal Tree margin grammar & grouping interaction model
- [AGENTS.md](AGENTS.md) — Unified plugin architecture & local agent instructions
- [ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md) — Detailed specification for the `ss` module
- `doc/discourse.txt` — `:help discourse` (commands, DSL, configuration)

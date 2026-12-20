# Project Specification: Neovim Discourse & SSA Diagram Plugin

> **Naming note:** this spec uses `ssa` naming throughout; the implementation uses
> `ss` naming everywhere (commands `:SS*`, environments `\begin{discourse-ss}` /
> module path `lua/discourse/ss/`) per AGENTS.md. See §5 for the
> approved implementation decisions that supersede parts of this spec.

## Project Overview
Build a Neovim plugin in Lua (with optional LuaLaTeX export/compilation support) that parses a simple indentation-and-tag DSL inside a designated environment (LaTeX `\begin{discourse-ss}[mode=...] ... \end{discourse-ss}` — fenced ```` ```discourse-ss ```` blocks in Markdown, nested Markdown bullet lists, or a bare `.discourse` buffer) and renders three distinct semantic/discourse diagram formats based on user-selected options:

1. **Simple SSA Diagram** (right-indented tree with relation labels and propositions inline)
2. **Dual-Column SSA Display** (synchronized two-column layout: structural hierarchy/relations tree on the left, aligned propositions/text on the right)
3. **Biblearc-Style Left-Bracketing Diagram** (linear text fixed on the right, with stacked orthogonal left-margin brackets `┌`, `├`, `└`, `─` and relation labels enclosing projective intervals)

The plugin must also provide an interactive **Relationship Picker** (supporting Telescope, `vim.ui.select`, or completion sources) populated from a user-configurable dictionary of discourse relationships.

---

## 1. Input DSL Specification
Users type minimal, human-readable text where hierarchy is determined strictly by leading indentation and semantic roles are enclosed in square brackets:

```text
\begin{discourse-ss}[mode=dual]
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
   [Series] And he is before all things, 
   [Series] and in him all things hold together.
   [Series] And he is the head of the body, the church. 
[HEAD] He is the beginning, the firstborn from the dead, 
   [Explanation] that in everything he might be preeminent.
      [Ground] For in him all the fullness of God was pleased to dwell,
      [Ground] and through him to reconcile to himself all things, 
            [Explanation] whether on earth or in heaven, 
         [Means] making peace by the blood of his cross.
\end{discourse-ss}
```

### Parser & AST Requirements
* **Stack-Based Indentation Tree:** Parse leading whitespace (`spaces` or expanded `tabs`) to determine parent-child depth.
* **Empty Grouping/Container Nodes:** A line with `[Tag]` and empty text (e.g., `[Explanation]`) acts as a structural grouping node spanning all indented children beneath it.
* **Coordinate / Multinuclear Siblings:** Repeated coordinate tags at the same indent level (e.g., `[Series]`) are siblings under the same parent rather than nested subordinates.
* **Auto-Numbering / Proposition IDs:** Automatically assign flat per-root proposition IDs (`1a`, `1b`, `2a`, etc. — the root number is the verse, the letter the clause within it; flat, not hierarchical) when generating Dual-Column SSA or Bracketing outputs, while allowing optional manual IDs if supplied by the user (manual syntax `[TAG:ID]`).

---

## 2. Three Output Modes & Option Selection
Users must be able to select the output mode via:
1. Plugin setup defaults (`require("discourse").setup({ ss = { mode = "simple" | "dual" | "bracket" } })`)
2. Environment/block option flags (e.g., `\begin{discourse-ss}[mode=bracket]`)
3. Interactive Neovim command / toggle (`:SSMode`, `:SSPreview`, `:SSExport*` — implemented names per AGENTS.md)

### Mode 1: Simple SSA Diagram
* Single-column right-indented Unicode/LaTeX tree.
* Format per line: `<tree_connectors> [<Relation>] <Proposition Text>`
* Example:
  ```text
  [HEAD] He is the image of the invisible God, the firstborn of all creation.
  ├─ [Ground] For by him all things were created,
  │  ├─ [Explanation]
  │  │  ├─ [Series] in heaven and on earth,
  ```

### Mode 2: Dual-Column SSA Display
* Paired-row two-column view (rendered in a preview split/float or exported as a verbatim-wrapped monospace block; **not** a TeX table — see §5).
* **Left Column (`STRUCTURAL HIERARCHY & RELATIONS`):** Displays the tree branches and relation labels (`├─ Ground:`, `│  └─ Means:`); roots get no connector.
* **Right Column (`PROPOSITIONAL DISPLAY`):** Displays flat per-root proposition IDs (`1a`, `1b`) and text rows, paired 1:1 with the left column's rows: each clause row carries its own ID on the same row; root rows have an empty right cell; grouping (textless) nodes show an ID-only right cell.

### Mode 3: Biblearc Left-Bracketing Diagram (No Arcing)
* Linear source text remains unindented in a fixed right-hand column in original reading order.
* Left margin renders orthogonal, projective brackets (`┌`, `├`, `└`, `─`) spanning from the first leaf of a constituent to its last leaf, with the relation label positioned at the bracket stem/junction.
* Supports both **Neovim Unicode preview** and export; the export path wraps the Unicode grid verbatim (monospace alignment). The TikZ backend (`render_tikz`) is kept as a future publication-quality renderer (milestone 3), off the default export path.

---

## 3. User-Defined Relationship Picker
* **Configuration Schema:** Users define their custom taxonomy of relationships in `setup()`, grouped by category (e.g., *Nuclear/Head*, *Coordinate*, *Subordinate/Support*) with optional short descriptions and LaTeX formatting overrides:
  ```lua
  relationships = {
    { tag = "HEAD", category = "nuclear", desc = "Main proposition / nucleus" },
    { tag = "Series", category = "coordinate", desc = "Coordinate item in a series" },
    { tag = "Ground", category = "subordinate", desc = "Reason or basis (gar / hoti)" },
    { tag = "Inference", category = "subordinate", desc = "Logical conclusion (oun / ara)" },
    { tag = "Means", category = "subordinate", desc = "Instrument or agency" },
    { tag = "Purpose", category = "subordinate", desc = "Intended goal (hina)" },
    { tag = "Explanation", category = "subordinate", desc = "Clarification or epexegetical" },
    { tag = "Restatement", category = "coordinate", desc = "Saying the same thing in other words" },
    { tag = "Concession", category = "subordinate", desc = "Contrary circumstance (although)" },
    { tag = "Contraexpectation", category = "nuclear", desc = "Unexpected outcome (nevertheless)" },
  }
  ```
* **Picker UX:**
  * Triggered via command (`:SSPickRelation`), keymap (e.g., `<leader>sr`), or typing `[` inside an `ss` environment.
  * Uses `vim.ui.select` (automatically integrating with `telescope.nvim` or `snacks.picker` if installed) showing `[Tag] — Category: Description`.
  * Selecting a relation either inserts `[Tag] ` at the cursor or replaces an existing `[OldTag]` on the current line.

---

## 4. Architecture & Deliverables
Organize the plugin into clean, modular Lua files (implemented paths, per AGENTS.md `ss` naming):
* `lua/discourse/config.lua` — Shared plugin-wide defaults (latex compiler/viewer/output_dir, ss.mode).
* `lua/discourse/util/` — shared helpers: `indent.lua`, `env.lua`, `latex.lua`, `picker.lua`, `preview.lua`.
* `lua/discourse/ss/config.lua` — ss mode settings and user-defined relationship registry.
* `lua/discourse/ss/parser.lua` — Indentation lexer and AST builder supporting empty grouping nodes and multi-root blocks.
* `lua/discourse/ss/render/shared.lua` — shared tree-connector prefixes + the verbatim-wrap LaTeX wrapper.
* `lua/discourse/ss/render/simple.lua` — Mode 1 Unicode renderer (+ verbatim LaTeX export).
* `lua/discourse/ss/render/dual.lua` — Mode 2 paired-row two-column Unicode renderer (+ verbatim LaTeX export).
* `lua/discourse/ss/render/bracket.lua` — Mode 3 projective left-bracketing layout engine (interval span calculation + Unicode output; TikZ backend deferred).
* `lua/discourse/ss/export.lua` — export wrappers over the rendered grid: `to_text`, `to_html`, `to_markdown`, `to_latex`.
* `lua/discourse/ss/picker.lua` — Interactive relationship picker (`vim.ui.select` + inline tag replacement).
* `lua/discourse/ss/preview.lua` — Live floating window / split buffer preview that updates on `TextChanged` / `InsertLeave` inside `ss` environments.
* `plugin/discourse.lua` — User commands (`:SSPreview`, `:SSMode`, `:SSPickRelation`, `:SSExportText|Html|Markdown|Latex`).

---

## 5. Implementation Decisions Log (approved 2026-12-19)

Decisions that supersede or refine the spec body above; recorded here so the
spec, README, PLANS, and AGENTS.md stay in line with one another.

1. **Naming:** implemented under `ss` naming everywhere (commands `:SS*`, module
   path `lua/discourse/ss/`, environments `\begin{discourse-ss}).
   This spec keeps `ssa` prose where historical.
2. **Grid is canonical:** the renderers produce a pre-aligned Unicode character
   grid; that grid IS the readable artifact. Every export (text, HTML `<pre>`,
   markdown fence, LaTeX verbatim) wraps those exact bytes — none recomputes
   layout. LaTeX is an output container, never a layout engine: the `tabularx`
   column logic for Mode 2 is removed from the export path (it produced an
   unfixable "! Extra alignment tab" failure under LuaLaTeX).
3. **Mode 2 pairing:** paired rows — each clause ID travels with its own node's
   row; root rows have an empty right cell; grouping nodes show an ID-only cell.
   (Supersedes the "line-for-line locked" tabularx reading of Mode 2.)
4. **Mode 3 export:** verbatim wrap of the Unicode grid; the TikZ backend
   (`render_tikz`) is retained but deferred to milestone 3 as a publication
   quality option, off the default export path.
5. **Proposition IDs:** flat per root — the root number is the verse, the letter
   the clause within it (`1a`, `1b`, …, `2a`, …); manual override `[TAG:ID]`
   unchanged.
6. **Markdown input:** fenced ```` ```discourse-ss ```` blocks and nested bullet lists are
   first-class containers; the parser strips list markers (`- `, `* `, `+ `,
   `1. `, `1) `) so bullets and space-indentation parse identically.
7. **Export commands:** `:SSExportText`, `:SSExportHtml`, `:SSExportMarkdown`,
   `:SSExportLatex` (registered by `ss.setup`; bootstrap via
   `plugin/discourse.lua` at milestone 1.5).
8. **Export location:** by default next to the source file; scratch/unamed
   buffers fall back to `latex.output_dir`.
9. **Lua pattern caveat:** Lua patterns have no alternation operator (`|` is a
   literal character); multi-form matching must be sequential or code-side.
10. **Render conventions (2026-12-20):** rendered leading whitespace mirrors
   the source indent column (indentation is input; presence mandatory, size a
   preference); roots never flatten to column 0; group-opening roots get a
   `┌─` opener; dual right column = single block-flat ID series over
   text-bearing rows; no header row. Matches `examples/gal2_15-16_*-target`.

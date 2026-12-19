# Project Specification: Neovim Discourse & SSA Diagram Plugin

## Project Overview
Build a Neovim plugin in Lua (with optional LuaLaTeX export/compilation support) that parses a simple indentation-and-tag DSL inside a designated environment (e.g., `\begin{ssa} ... \end{ssa}` in LaTeX or fenced ````ssa` blocks in Markdown) and renders three distinct semantic/discourse diagram formats based on user-selected options:

1. **Simple SSA Diagram** (right-indented tree with relation labels and propositions inline)
2. **Dual-Column SSA Display** (synchronized two-column layout: structural hierarchy/relations tree on the left, aligned propositions/text on the right)
3. **Biblearc-Style Left-Bracketing Diagram** (linear text fixed on the right, with stacked orthogonal left-margin brackets `┌`, `├`, `└`, `─` and relation labels enclosing projective intervals)

The plugin must also provide an interactive **Relationship Picker** (supporting Telescope, `vim.ui.select`, or completion sources) populated from a user-configurable dictionary of discourse relationships.

---

## 1. Input DSL Specification
Users type minimal, human-readable text where hierarchy is determined strictly by leading indentation and semantic roles are enclosed in square brackets:

```text
\begin{ssa}[mode=dual]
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
\end{ssa}
```

### Parser & AST Requirements
* **Stack-Based Indentation Tree:** Parse leading whitespace (`spaces` or expanded `tabs`) to determine parent-child depth.
* **Empty Grouping/Container Nodes:** A line with `[Tag]` and empty text (e.g., `[Explanation]`) acts as a structural grouping node spanning all indented children beneath it.
* **Coordinate / Multinuclear Siblings:** Repeated coordinate tags at the same indent level (e.g., `[Series]`) are siblings under the same parent rather than nested subordinates.
* **Auto-Numbering / Proposition IDs:** Automatically assign hierarchical proposition IDs (`1a`, `1b`, `2a`, etc.) when generating Dual-Column SSA or Bracketing outputs, while allowing optional manual IDs if supplied by the user.

---

## 2. Three Output Modes & Option Selection
Users must be able to select the output mode via:
1. Plugin setup defaults (`require("ssa").setup({ mode = "simple" | "dual" | "bracket" })`)
2. Environment/block option flags (e.g., `\begin{ssa}[mode=bracket]`)
3. Interactive Neovim command / toggle (`:SSAMode`, `:SSAPreview`, `:SSAExportLatex`)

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
* Synchronized two-column view (rendered in a preview split/float or compiled to LaTeX `tabularx`/`longtable` / `forest`).
* **Left Column (`STRUCTURAL HIERARCHY & RELATIONS`):** Displays the tree branches and relation labels (`├─ Ground:`, `│  └─ Means:`) with empty grouping nodes occupying their own header row.
* **Right Column (`PROPOSITIONAL DISPLAY`):** Displays aligned proposition IDs (`1a`, `1b`) and text rows, vertically locked line-for-line with the left column.

### Mode 3: Biblearc Left-Bracketing Diagram (No Arcing)
* Linear source text remains unindented in a fixed right-hand column in original reading order.
* Left margin renders orthogonal, projective brackets (`┌`, `├`, `└`, `─`) spanning from the first leaf of a constituent to its last leaf, with the relation label positioned at the bracket stem/junction.
* Supports both **Neovim Unicode/extmark preview** and **LuaLaTeX/TikZ (`tikzmark` or tabular grid) export**.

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
  * Triggered via command (`:SSAPickRelation`), keymap (e.g., `<leader>sr`), or typing `[` inside an `ssa` environment.
  * Uses `vim.ui.select` (automatically integrating with `telescope.nvim` or `snacks.picker` if installed) showing `[Tag] — Category: Description`.
  * Selecting a relation either inserts `[Tag] ` at the cursor or replaces an existing `[OldTag]` on the current line.

---

## 4. Architecture & Deliverables
Organize the plugin into clean, modular Lua files:
* `lua/ssa/config.lua` — Default options, mode settings, and user-defined relationship registry.
* `lua/ssa/parser.lua` — Indentation lexer and AST builder supporting empty grouping nodes and multi-root blocks.
* `lua/ssa/render/simple.lua` — Mode 1 Unicode & LaTeX renderer.
* `lua/ssa/render/dual.lua` — Mode 2 synchronized two-column Unicode & LaTeX renderer.
* `lua/ssa/render/bracket.lua` — Mode 3 projective left-bracketing layout engine (interval span calculation + Unicode/TikZ output).
* `lua/ssa/picker.lua` — Interactive relationship picker (`vim.ui.select` + inline tag replacement).
* `lua/ssa/preview.lua` — Live floating window / split buffer preview that updates on `TextChanged` / `InsertLeave` inside `ssa` environments.
* `plugin/ssa.lua` — User commands (`:SSAPreview`, `:SSAMode`, `:SSAPickRelation`, `:SSAExportLatex`).

# PLANS.md — `discourse_diagramming.nvim`

## Goal Order
1. **Consolidate** the repository into one unified Neovim plugin (`lua/discourse/`).
2. **Ship `ss` feature-complete first** — every requirement from [ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md) (implemented under `ss` naming) working, documented, and tested.
3. **Stabilize `phrase`** — migrate and fix backlog items from `phrase-nvim/nextsteps.md`.
4. **Add future diagram modules** as siblings under `lua/discourse/<module>/`.

---

## Step 0: Repository Consolidation (after root `git init`)
- [x] Add `.gitignore` (`*.aux`, `*.log`, `*.pdf`, `*.swp`, `.swap/`, `bracketing_output.*`).
- [x] Remove stale `.swap/` folders and untracked `semantic/bracketing_output.*` build artifacts.
- [x] Move files into the unified layout:
  - [x] `semantic/example.bracketing` → `examples/col1_15-20.discourse`
  - [x] `semantic/lua/bracketing/*` → migrate into `lua/discourse/ss/`
  - [x] `phrase-nvim/lua/phrase-nvim/*` → `lua/discourse/phrase/`
  - [x] Move `phrase-nvim/plugin/phrase-nvim.lua` → `lua/discourse/phrase/init.lua` (to be refactored into `setup()` + `plugin/discourse.lua`)
- [x] Remove empty legacy `semantic/` and `phrase-nvim/` directories (with user confirmation).

---

## Milestone 1: `ss` Module — Feature Complete (Priority #1)

> **Definition of Done for `ss`:** A user can open `examples/col1_15-20.discourse`, a LaTeX `\begin{discourse-ss}[mode=...] ... \end{discourse-ss}` block, a Markdown ```` ```discourse-ss ```` block, or nested bullet lists; pick/replace relation tags interactively; live-preview all three modes (`simple`, `dual`, `bracket`) in Neovim; export any mode to text/HTML/markdown/verbatim-LaTeX; and run passing unit tests for the parser and all three renderers.

### 1.1 Shared Foundation (`lua/discourse/config.lua`, `lua/discourse/util/`)
- [x] `config.lua` — shared defaults (`latex.compiler`, `latex.viewer`, `latex.output_dir`, indent settings).
- [x] `util/indent.lua` — tab expansion, leading-whitespace measurement, stack helpers.
- [x] `util/env.lua` — detect `\begin{discourse-ss}[opts] ... \end{discourse-ss}` and fenced ```` ```discourse-ss ... ``` ```` blocks, returning line bounds, parsed option flags (e.g., `mode=bracket`), and inner lines; fall back to full buffer for `.discourse` files.
- [x] `util/latex.lua` — special-character escaping, writing `.tex` to `output_dir`, async compilation via `vim.fn.jobstart`, PDF viewer launch, and `vim.notify` error reporting.
- [x] `util/picker.lua` — thin `vim.ui.select` wrapper compatible with `telescope.nvim` / `snacks.picker`.
- [x] `util/preview.lua` — reusable non-modifiable scratch float/split preview buffer manager.

### 1.2 `ss` Config & Parser (`lua/discourse/ss/config.lua`, `lua/discourse/ss/parser.lua`)
- [x] Default `mode = "simple"` and full default `relationships` registry (`HEAD`, `Series`, `Ground`, `Inference`, `Means`, `Purpose`, `Explanation`, `Restatement`, `Concession`, `Contraexpectation`) with `tag`, `category`, `desc`, and optional LaTeX overrides.
- [x] Stack-based indentation AST builder supporting:
  - [x] Normalized whitespace (spaces and expanded tabs).
  - [x] Empty grouping/container nodes (e.g., `[Explanation]` with no inline text) — represented as a node with `text == ""`; renderers detect grouping nodes structurally.
  - [x] Coordinate / multinuclear siblings at the same indent level (e.g., repeated `[Series]`).
  - [x] Multi-root blocks (multiple `[HEAD]` nodes).
  - [x] Auto-assigned hierarchical proposition IDs (`1a`, `1b`, `2a`, …) with optional manual ID override — manual syntax `[TAG:ID]` (part after first colon inside brackets; documented in `parser.lua` header).
  - [x] Source line mapping preserved on every node (`line_index`, 1:1 with input incl. blanks).
- [x] Unit tests in `tests/ss_parser_spec.lua` covering `examples/col1_15-20.discourse` and edge cases (54 checks, run: `nvim --headless -u NONE -i NONE -c 'luafile tests/ss_parser_spec.lua'`).

### 1.3 Three Renderers (`lua/discourse/ss/render/`)
Each renderer exposes `render_unicode(ast, opts)` (`string[]`) and `render_latex(ast, opts)` (`string`).
- [x] **Mode 1 — `simple.lua`:** right-indented tree with `├─`, `│`, `└─` connectors (`[<Relation>] <Text>`) — Unicode & LaTeX (last children get `└─`, per standard convention; the spec's Mode-1 example draws `├─` uniformly — PLANS wins).
- [x] **Mode 2 — `dual.lua`:** paired-row two-column display — left = tree hierarchy + relation label (`├─ Ground:`), right = flat per-root clause IDs (`1a`, `1b` = verse + clause letters) + text, paired 1:1 with the left rows; root rows have an empty right cell; grouping nodes show an ID-only right cell (user-confirmed 2026-12-19) — Unicode & LaTeX (verbatim wrap).
- [x] **Mode 3 — `bracket.lua`:** pure interval-span engine (`M.spans`, source-line coordinates) + unindented linear text on the right with stacked orthogonal left-margin brackets (`┌`, `├`, `└`, `─`) and relation labels at the bracket stems — Unicode & TikZ LaTeX. Span convention: a constituent's bracket covers [own line .. last line of its subtree], so every text row shows its full bracket context (for textless grouping nodes this coincides with the spec's "first leaf to last leaf"). The export path wraps the Unicode grid verbatim; the TikZ backend (`render_tikz`) is kept as a future publication-quality renderer (milestone 3), off the default export path.
- [x] Unit tests in `tests/ss_render_spec.lua` verifying alignment, IDs, and bracket spans on `examples/col1_15-20.discourse` (69 checks). Shared connector logic in `render/shared.lua`. All three LaTeX outputs are verbatim wraps of the grid and compile with lualatex (verified 2026-12-19).

### Pipeline & container decisions (2026-12-19, user-approved)
- [x] The Unicode grid is the **canonical artifact**; every export is a thin wrapper over those exact bytes — none recomputes layout. LaTeX is an output container, never a layout engine (`tabularx` column logic removed from the export path).
- [x] `lua/discourse/ss/export.lua`: `to_text`, `to_html` (`<pre>` + mono CSS), `to_markdown` (fenced block), `to_latex` (verbatim wrap). Export commands `:SSExportText|Html|Markdown|Latex` registered by `plugin/discourse.lua`.
- [x] Input surfaces all funnel into the same parser: bare `.discourse` buffer, fenced ```` ```discourse-ss ```` block, nested-bullet Markdown (list markers stripped by the parser), and LaTeX env `\begin{discourse-ss}`.
- [x] Export location: next to the source file by default; scratch/unamed buffers fall back to `latex.output_dir`.
- [x] Render conventions (2026-12-20, user-approved, matching `examples/gal2_15-16_*-target`): rendered leading whitespace mirrors the source indent column (indentation is input — presence is mandatory, size follows the source); roots are never flattened to column 0; a root that opens a group gets a `┌─` opener; dual right column carries a single block-flat ID series (`1a`, `1b`, …) over text-bearing rows only; no header row.
- [x] Parser quirk worth remembering: **Lua patterns have no alternation operator** — `|` is a literal character; multi-form matching must be sequential or code-side comparisons.

### 1.4 Relationship Picker (`lua/discourse/ss/picker.lua`)
- [x] Uses `discourse.util.picker` displaying `[Tag] — Category: Description`.
- [x] Inserts `[Tag] ` at cursor or replaces an existing `[OldTag]` on the current line; visual selection applies across every selected line in one undo entry.
- [x] Triggered by `:SSPickRelation`, configurable keymap (`<leader>sr`), and `[` insert-mode trigger strictly at tag position inside `ss` containers.
- [x] Ad-hoc tags ("+ New tag"): session-only merge + reminder to persist (user-approved 2026-12-24).

### 1.6 Vocabularies (TOML taxonomies)
- [x] `lua/discourse/util/toml.lua` — minimal TOML subset reader (headers, array-of-tables, basic/literal strings, string arrays; errors on unsupported values).
- [x] `lua/discourse/taxonomy.lua` — vocabulary load/activation, category tree, attach resolution, session merge.
- [x] `taxonomy.toml` — shipped vocabularies: `default` (Piper-style, today's set), `biblearc` (the 18 logical relationships with their category hierarchy), `sil` (draft from Longstaff ch. 8 — review pending).
- [x] Config: `ss.taxonomy` (active vocabulary), `ss.taxonomy_file` (override path).

### 1.7 Structural grouping — bottom-up nested Horizontal Tree (`lua/discourse/ss/tree.lua`, `group.lua`)
Rebuilt 2026-12-26 around the true nested constituency band model (see
DESIGN.md for exact canonical examples):
- [x] `tree.lua`: recursive `Group`/`Leaf` band parser & renderer, lossless round-trip, subgroup-preserving `wrap_range`/`unwrap`/`swap_head`/`expand_to_whole_nodes`, `to_ast()` bridge for `:SSPreview` / `:SSExport*`.
- [x] Decoupled `:SSGroup` (visual selection → float dialog over top-level child units; `<CR>` applies equal prominence; `h` head / `l` support / `=` equal / `s` swap / `g` graduate to label picker).
- [x] Single-line `:SSGroup` grow-flow: `j` groups downward (next line), `k` groups upward (previous line), atomic around subgroups, `g` graduates to label picker, `<CR>` confirms, `<Esc>` cancels.
- [x] Standalone `:SSPickRelation`: groups 2+ ungrouped lines first, then applies pair labels; inner subgroups preserved untouched.
- [x] Pair labels & casing: HEAD = ALL CAPS, support = lowercase; `ss.label_style = "abbrev" | "full"` (default `"abbrev"`, `H` for `HEAD`), `ss.bracket_labels = false | true`.
- [x] `:SSUngroup` peels only the outer wrapper; `:SSSwapHead` mirrors head-first ↔ head-last; `:SSRefresh` repairs legacy `[TAG] └─` lines and realigns margins.
- [x] Tests green: parser 66, render 70, group 43 (incl. full 2 Pet 3:8 nested walkthrough), picker 37 (incl. standalone auto-group), phrase 22, toml 15.
- [ ] Complete explicit pair metadata across remaining `biblearc` / `sil` entries in `taxonomy.toml` (and SIL review with user).
- [ ] Optional `:SSLabelStyle {abbrev|full}` command for live toggling.
- [ ] Drive future publication-grade TikZ/PNG/PDF renderer directly from `tree.parse()`.

### 1.5 Live Preview, Commands & Integration
- [x] `lua/discourse/ss/preview.lua` — updates preview buffer on `TextChanged` / `InsertLeave` inside `ss` blocks or `.discourse` files (with clean close/toggle).
- [x] `lua/discourse/ss/init.lua` & `plugin/discourse.lua` — wire commands:
  - [x] `:SSPreview`
  - [x] `:SSMode {simple|dual|bracket}` (with tab completion)
  - [x] `:SSPickRelation` (lands with 1.4)
  - [x] `:SSExportText` / `:SSExportHtml` / `:SSExportMarkdown` / `:SSExportLatex` (registered by `plugin/discourse.lua`)
- [x] Enforce mode precedence: env option flag (`\begin{discourse-ss}[mode=...]`) > buffer-local override (`:SSMode`) > `setup()` default.
- [x] End-to-end smoke check on `examples/col1_15-20.discourse` across all 3 modes (Unicode preview + PDF export).
- [x] Add `doc/discourse.txt` help section covering `ss` config, DSL, and commands.

---

## Milestone 2: `phrase` Module — Stabilization (Priority #2)
- [x] Reuse `discourse.util.indent` and `discourse.util.picker`.
- [x] Fix `move_phrase_up` / `move_phrase_down` to swap actual line ranges and preserve cursor column.
- [x] Harden `get_phrase_range` against blank lines and mixed tabs/spaces.
- [x] Batch edits in `indent_phrase` / `outdent_phrase` respecting `shiftwidth` / `expandtab`.
- [x] Guard connector insertion against duplicates.
- [x] Rewrite punctuation jumps with `vim.fn.searchpos` and safe no-match handling.
- [x] Make `clean_and_split` configurable (do not unconditionally strip digits).
- [x] Move keymaps out of `plugin/` into `setup(opts)`.
- [x] Add unit tests in `tests/phrase_core_spec.lua`.

---

## Milestone 3: Future Modules & Polish
- [ ] Add linting/formatting config (`stylua.toml`, `.luacheckrc`) and CI workflow.
- [ ] Expand `doc/discourse.txt` as additional modules are added.

### Long-term input→render vision (user, 2026-12-19)
These diagrams usually live inside other documents, so the eventual shape is:
- [ ] **LaTeX:** user authors the DSL inside a `\begin{discourse}` environment in their document; the compiled PDF renders the canonical unicode grid or a prettier image (TikZ backend). The input surface half already exists today (`\begin{discourse-ss}` blocks are scanned from any buffer).
- [ ] **Markdown:** user authors the DSL in a fenced code block and any markdown renderer displays the canonical output inside that block. The export half already exists (`:SSExportMarkdown` emits the grid fenced).
- Deferred by user decision: "we're worrying about this later" — not milestone 1 scope.

### Candidate Future Diagram Modules (`lua/discourse/<module>/`)
1. **`arc` — Arcing (Propositional Arcs):** Connects sequential propositions with labeled arcs (e.g., Ground, Inference, Series, Restatement) using the shared `ss` AST/proposition IDs, rendered as Unicode arcs in Neovim and TikZ curves in LaTeX.
2. **`chiasm` — Chiasm & Concentric Symmetry:** Maps mirrored pairs (`A / B / C / B' / A'`) with automatic pairing validation, level highlighting, and balanced indented or TikZ-bracketed export.
3. **`sentence` — Sentence Flow / Clause Block Diagramming:** Breaks a sentence into main clause spine (subject–verb–object) with dependent clauses, participles, and modifiers indented beneath the word they modify.
4. **`syntax` — Grammatical / Syntactical Trees:** Reed-Kellogg or constituency-style clause trees labeling grammatical roles (S, V, DO, IO, modifier, apposition) for close Greek/Hebrew/English syntax work.
5. **`outline` — Macro-Outline & Pericope Map:** Passage-level structural outlines with verse-range spans, section headings, and theme summaries, exportable to Markdown tables or LaTeX summary boxes.
6. **`logic` — Argument / Logic Flow Graphs:** Directed graphs of premises, warrants, inferences, and conclusions with support/objection edges (useful for epistles and dense arguments).
7. **`prominence` — Discourse Features & Prominence:** Annotates foreground vs. background clauses, participant tracking, topic/focus shifts, and verbal aspect contours across a passage (Levinsohn/Runge style).
8. **`parallel` — Parallel / Synoptic Alignment:** Synchronized multi-column comparison for parallel accounts, OT quotations in the NT, or translation comparisons with lexical-echo highlighting.
9. **`narrative` — Narrative Timeline & Plot Arc:** Tracks scenes, temporal markers, setting shifts, and dramatic progression (exposition → rising action → climax → resolution) in narrative texts.
10. **`lexical` — Lexical Chains & Wordplay Map:** Links repeated words, cognates, motifs, and semantic domains across a passage, with visual connection markers and frequency summaries.

# AGENTS.md — `discourse_diagramming.nvim`

## Purpose
This repository unifies multiple Neovim exegetical / discourse-diagramming tools into a **single Neovim plugin** under the `discourse` Lua namespace:

- **`ss`** — Semantic Structure Analysis & Discourse Diagrams (priority #1, migrated from `semantic/` and rebuilt per [ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md)).
- **`phrase`** — Thought-flow phrasing (migrated from `phrase-nvim/`, backlog in PLANS.md Milestone 2).
- **Future modules** — Additional diagramming tools (e.g., arcing, chiasm, sentence flow) added as sibling directories under `lua/discourse/<module>/`.

Before making code changes, read [ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md) in full.

---

## Current Repository State (Consolidated)
Root git is initialized on `master` (origin `https://github.com/chesed/discourse_diagramming.nvim`).
Step 0 consolidation is complete: the legacy `semantic/` and `phrase-nvim/` trees were
migrated into the unified layout (`lua/discourse/ss/`, `lua/discourse/util/`,
`examples/col1_15-20.discourse`) and removed. The phrase backlog that lived in
`phrase-nvim/nextsteps.md` now lives in PLANS.md (Milestone 2).

Status (2026-12-26): Milestone 1 (`ss`) feature-complete, including the 2026-12
margin-grammar redesign (Horizontal Tree grammar — see DESIGN.md): glyph-tolerant
parser, margin writer, group/ungroup/subordinate/swap/refresh commands, j/k
grow-flow, float group dialog, TOML vocabularies (`taxonomy.toml`). Milestone 2
(`phrase`) stabilized: batched block ops, tab-aware ranges, configurable clean,
setup()-registered keymaps. All six test suites green (parser 65, render 70,
group 30, picker 32, phrase 22, toml 15). Commits are local until the user pushes.

Still pending (user-owned / deferred): attach-rule wiring from the picker into
subordination direction, SIL vocabulary review, Milestone 3 polish (stylua/
luacheck/CI), and the long-term LaTeX/Markdown input-surface vision. Untracked
leftovers intentionally kept: `Screenshot_*.png` reference, `examples/*.md` /
`examples/*.tex` export artifacts.

---

## Target Architecture

All Lua code lives under `lua/discourse/` to avoid Neovim `package.path` collisions, keep shared infrastructure centralized, and expose a single `require("discourse").setup(opts)` entry point.

```text
discourse_diagramming.nvim/
├── AGENTS.md                        # This file
├── README.md                         # Unified plugin docs (lazy.nvim spec, modules, philosophy)
├── DESIGN.md                         # Horizontal Tree margin grammar & grouping interaction model
├── .gitignore                        # Ignore *.aux, *.log, *.pdf, *.swp, .swap/
├── ssa-neovim-plugin-spec.md          # Authoritative spec for the ss module (uses `ssa` naming; implement as `ss`)
├── PLANS.md                           # Feature roadmap and completion criteria
├── taxonomy.toml                      # Relationship vocabularies: default / biblearc / sil
├── doc/
│   └── discourse.txt                  # :help discourse (commands, DSL, phrase, configuration)
├── examples/
│   └── *.discourse                    # Fixtures (col1_15-20, 2pet3_8-10, ...)
├── plugin/
│   └── discourse.lua                  # Minimal command/bootstrap registration (no hardcoded keymaps)
├── lua/
│   └── discourse/
│       ├── init.lua                   # Public API: setup(opts), wires ss + phrase
│       ├── config.lua                 # Shared defaults (latex, ss, phrase keymaps/punct/clean/connectors)
│       ├── taxonomy.lua               # Vocabulary load/activation, category tree, attach resolution
│       ├── util/                      # Shared helpers used across modules
│       │   ├── env.lua                # Active-block detection (\begin{discourse-ss}, ```discourse-ss fences)
│       │   ├── indent.lua             # Tab expansion, indent measurement (pure, testable)
│       │   ├── latex.lua              # LaTeX escaping, async compilation, PDF viewer launch
│       │   ├── picker.lua             # Reusable vim.ui.select wrapper (Telescope/Snacks compatible)
│       │   ├── preview.lua            # Reusable live float/split preview buffer manager
│       │   └── toml.lua               # Minimal TOML subset reader (headers, array-of-tables, strings)
│       ├── ss/                        # Module 1: Semantic Structure Analysis
│       │   ├── init.lua               # Mode resolution, buffer parsing, :SSExport* dispatch
│       │   ├── config.lua             # DEPRECATED relationship shims → discourse.taxonomy
│       │   ├── parser.lua             # Margin-grammar AST builder (V/trunk, space-proxy, auto-IDs)
│       │   ├── writer.lua             # Margin layout: compact-left / aligned-right emission
│       │   ├── group.lua              # Group modes (equal/head-first/head-last/ungroup/swap/refresh),
│       │   │                          # j/k grow-flow, float group dialog, selection_range (marks)
│       │   ├── export.lua             # Export wrappers over the grid: text / html / markdown / latex-verbatim
│       │   ├── picker.lua             # Relationship picker & inline [Tag] insert/replace
│       │   ├── preview.lua            # TextChanged / InsertLeave live preview wiring
│       │   └── render/
│       │       ├── shared.lua         # Shared tree-connector prefixes + verbatim LaTeX wrap
│       │       ├── simple.lua         # Mode 1: right-indented tree (Unicode + verbatim LaTeX)
│       │       ├── dual.lua           # Mode 2: paired-row 2-column display (Unicode + verbatim LaTeX)
│       │       └── bracket.lua        # Mode 3: Biblearc left-bracketing (Unicode; TikZ backend deferred)
│       └── phrase/                    # Module 2: Thought-flow phrasing (Milestone 2, stabilized)
│           ├── init.lua               # setup(opts): :Phrase* commands + keymaps from resolved config
│           ├── core.lua               # Tab-aware ranges, batched block ops, punct jumps, clean/split
│           └── ui.lua                 # Connector picker (delegates to discourse.util.picker; dup guard)
└── tests/                             # Plain-Lua headless specs (no framework yet; plenary/vusted pending)
    ├── ss_parser_spec.lua              # 65 checks
    ├── ss_render_spec.lua              # 70 checks
    ├── ss_group_spec.lua               # 30 checks
    ├── ss_picker_spec.lua              # 32 checks
    ├── phrase_core_spec.lua            # 22 checks
    └── toml_spec.lua                   # 15 checks
```

### Namespace Mapping vs. Spec
[ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md) uses `ssa` naming and top-level `lua/ssa/...` paths. Implement those exact files **under `lua/discourse/ss/`** (using `ss` instead of `ssa` everywhere: commands, environments, file extensions, and config keys), and extract shared helpers into `lua/discourse/util/`. Do not create top-level `lua/ssa/`, `lua/ss/`, or `lua/phrase-nvim/`.

### Public Setup Schema
```lua
require("discourse").setup({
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
    relationships = {
      -- default taxonomy from ssa-neovim-plugin-spec.md
    },
  },
  phrase = {
    enabled = true,
    -- tabstop, connectors, punctuation_pattern, keymaps
  },
})
```

### Adding Future Modules
Every new diagram type should:
1. Live in `lua/discourse/<name>/` with at least `init.lua` and `config.lua`.
2. Reuse `lua/discourse/util/` instead of duplicating indent, env-detection, LaTeX, picker, or preview code.
3. Register its config defaults under `discourse.setup({ <name> = ... })` and gate commands/keymaps cleanly.
4. Keep `plugin/discourse.lua` free of unconditional keymaps or heavy `require()` calls at startup.

---

## Step-by-Step Instructions for the Local Agent

### Step 0: Consolidate Repo Layout (after root `git init` is done)
1. Ensure `.gitignore` ignores:
   ```gitignore
   *.aux
   *.log
   *.pdf
   *.swp
   .swap/
   bracketing_output.*
   ```
2. Remove stale build artifacts and swap directories from tracking (do not commit them):
   - `semantic/.swap/`
   - `semantic/bracketing_output.{aux,log,pdf,tex}`
   - `phrase-nvim/.swap/`
3. Move existing files into the unified structure using `git mv` (preserving history if the sub-repos were imported via `git subtree` / merge; otherwise move cleanly after removing the nested `.git/` folders only with user confirmation):
   - `semantic/example.bracketing` → `examples/col1_15-20.discourse`
   - `semantic/lua/bracketing/*` → temporary reference or migrate directly into `lua/discourse/ss/` and `lua/discourse/util/latex.lua`
   - `phrase-nvim/lua/phrase-nvim/{core,ui}.lua` → `lua/discourse/phrase/{core,ui}.lua`
   - `phrase-nvim/plugin/phrase-nvim.lua` → fold commands into `lua/discourse/phrase/init.lua` and bootstrap from `plugin/discourse.lua`
   - Fold `phrase-nvim/nextsteps.md` into your Phase 2 checklist, then remove the empty `semantic/` and `phrase-nvim/` directories.

---

### Phase 1: Design & Build the `ss` Module (Priority #1 — Feature Complete First)
Follow [ssa-neovim-plugin-spec.md](ssa-neovim-plugin-spec.md) strictly (using `ss` naming instead of `ssa`) and track progress in [PLANS.md](PLANS.md). Build in this order so each milestone is independently testable:

1. **Shared Foundation (`lua/discourse/config.lua`, `lua/discourse/util/`)**
   - `indent.lua`: tab expansion (`expandtab`/`tabstop`), leading whitespace measurement, stack-based parent lookup helpers.
   - `env.lua`: detect whether cursor is inside `\begin{discourse-ss}[opts] ... \end{discourse-ss}` (LaTeX) or fenced ```` ```discourse-ss ... ``` ```` (Markdown), returning line bounds, parsed option flags (e.g., `mode=bracket`), and inner lines. If not inside a block, allow operating on the full buffer (e.g., `.discourse` files like `examples/col1_15-20.discourse`).
   - `latex.lua`: LaTeX special-character escaping, writing output to `output_dir` (not polluting the source directory by default), async compilation with `vim.fn.jobstart`, and error reporting via `vim.notify`.
   - `picker.lua`: thin `vim.ui.select` wrapper (works seamlessly with `telescope.nvim` or `snacks.picker` when installed).
   - `preview.lua`: reusable floating window / vertical split preview buffer helper (manage buffer reuse, clean close, non-modifiable scratch buffer).

2. **SS Config & Parser (`lua/discourse/ss/config.lua`, `lua/discourse/ss/parser.lua`)**
   - Default `mode = "simple"` and the default `relationships` registry (`HEAD`, `Series`, `Ground`, `Inference`, `Means`, `Purpose`, `Explanation`, `Restatement`, `Concession`, `Contraexpectation`) with `tag`, `category`, `desc`, and optional LaTeX overrides.
   - Stack-based indentation AST builder supporting:
     - Normalized whitespace (spaces or expanded tabs).
     - Empty grouping/container nodes (e.g., `[Explanation]` with no inline text) spanning all indented children beneath them.
     - Coordinate/multinuclear siblings (repeated tags like `[Series]` at the same indent level remain siblings under the same parent).
     - Multi-root blocks (multiple `[HEAD]` nodes).
     - Auto-assigned hierarchical proposition IDs (`1a`, `1b`, `2a`, …) with optional manual ID override if present.
     - Preservation of source line mapping for preview sync / error reporting.
   - Write unit tests in `tests/ss_parser_spec.lua` covering `examples/col1_15-20.discourse`.

3. **Three Renderers (`lua/discourse/ss/render/`)**
   Each renderer should expose `render_unicode(ast, opts)` (returns `string[]`) and `render_latex(ast, opts)` (returns `string`). Implement Unicode output first, then LaTeX:
   - **`simple.lua` (Mode 1 — Simple SS Diagram):** Single-column right-indented tree with `├─`, `│`, `└─` connectors and `[<Relation>] <Text>`.
   - **`dual.lua` (Mode 2 — Dual-Column SS Display):** Paired-row two-column layout: left column shows structural hierarchy & relation labels (`├─ Ground:`); right column shows flat per-root proposition IDs (`1a`, `1b` = verse + clause letters) and text, paired 1:1 with the left rows (root rows have an empty right cell; grouping nodes show an ID-only cell). LaTeX export is a verbatim wrap of the Unicode grid — no TeX column logic (approved pipeline swap, 2026-12-19).
   - **`bracket.lua` (Mode 3 — Biblearc Left-Bracketing):** Unindented linear text fixed on the right; left margin draws orthogonal projective brackets (`┌`, `├`, `└`, `─`) spanning each constituent's first to last leaf, with relation label at the stem/junction. Keep interval-span calculation pure and separate from formatting so both Unicode and TikZ/`tikzmark` LaTeX output share it.
   - Write unit tests in `tests/ss_render_spec.lua` verifying alignment and bracket spans on `examples/col1_15-20.discourse`.

4. **Relationship Picker (`lua/discourse/ss/picker.lua`)**
   - Uses `discourse.util.picker` displaying `[Tag] — Category: Description`.
   - Selecting an item either inserts `[Tag] ` at the cursor or replaces an existing `[OldTag]` on the current line.
   - Triggerable via `:SSPickRelation`, configured keymap (`<leader>sr`), and optional `[` insert-mode trigger strictly inside `ss` environments.

5. **Live Preview & Commands (`lua/discourse/ss/preview.lua`, `lua/discourse/ss/init.lua`, `plugin/discourse.lua`)**
   - Update preview on `TextChanged` / `InsertLeave` (debounced if needed) inside `ss` environments or `.discourse` buffers.
   - Commands:
     - `:SSPreview` — toggle live preview split/float.
     - `:SSMode {simple|dual|bracket}` — switch/cycle active render mode (with completion).
     - `:SSPickRelation` — open relationship picker.
     - `:SSExportText` / `:SSExportHtml` / `:SSExportMarkdown` / `:SSExportLatex` — write the rendered grid wrapped for each target (`.txt`, `<pre>` HTML, fenced block, verbatim `.tex`) to `output_dir`.
   - Mode resolution precedence: environment option flag (`\begin{discourse-ss}[mode=...]`) > buffer-local override (`:SSMode`) > `setup()` default.

---

### Phase 2: Stabilize the `phrase` Module (Priority #2)
After Phase 1 is working and tested, migrate and fix the issues recorded in PLANS.md (Milestone 2):
- Reuse `discourse.util.indent` and `discourse.util.picker`.
- Fix `move_phrase_up` / `move_phrase_down` to swap actual line ranges and preserve cursor column.
- Make `get_phrase_range` robust against blank lines and mixed tabs/spaces.
- Batch line edits in `indent_phrase` / `outdent_phrase` (respecting `shiftwidth`/`expandtab`).
- Guard connector insertion against duplicates.
- Make punctuation jumps use `vim.fn.searchpos` with safe no-match handling.
- Make `clean_and_split` configurable so it doesn't unconditionally strip digits.
- Move keymaps out of `plugin/` into `setup(opts)` so they are opt-in/customizable.

---

## Coding & Verification Conventions
- Keep Lua modules small, pure, and testable where possible (separate parsing/layout math from `vim.api` buffer I/O).
- Use LuaLS annotations (`---@class`, `---@param`, `---@return`) consistent with existing `parser.lua`.
- Do not hardcode user keymaps inside `plugin/discourse.lua`.
- Keep LaTeX outputs out of the repository root; write generated files to `config.latex.output_dir`.
- Follow existing formatting (`stylua` if present) and verify there are no global leaks (`luacheck` if present).
- Always ask the user before deleting legacy directories, rewriting git history, or changing public API names.

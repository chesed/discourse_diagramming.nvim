# DESIGN.md — Grouping & labeling interaction model (redesign)

Status: **approved 2026-12-25** (decisions below). Supersedes PLANS 1.7 and the
grouping portions of AGENTS.md architecture. Implementation lands on master in
chunks; DESIGN.md is updated as each chunk lands.

## Approved decisions

1. **Margin glyphs are literal in the file** (mockup A). The buffer carries
   `┌└├│─` margin characters while you edit; the parser treats them as
   structure-neutral decoration and derives level from the glyph-run width
   (width/3), so glyphed and glyph-free lines parse to the same structure.
2. **Labels are inline prefixes on member lines** (head tag on the head line,
   support tag on the support span's first line). Unlabeled groups are
   indentation-only; grouping never writes a wrapper line.
3. **Straight on master** (no feature branch).
4. Group dialog = float with per-line prominence; Enter applies defaults;
   a key graduates to the label dialog. Single-line SSGroup: j/k grows live,
   Enter applies, Esc cancels.
5. Pairs drive both members' prominence (head flush, support indented) via the
   taxonomy attach rule; order is swappable.
6. Any text buffer is a source; no dedicated file or environment required.

## Goals

- **Text-first, keyboard-only.** Any buffer is a diagram source; no GUI, no
  dedicated file or LaTeX environment required. Neovim *is* the authoring layer;
  a second layer formats output prettily (bracket render, LaTeX export).
- **Bottom-up.** Units first, grouping second, labeling last — or never.
  The user should never need to know the final shape in advance.
- **Groups are first-class.** An n-ary node (usually a pair, sometimes longer),
  optionally labeled. Unlabeled groups are valid and stay valid.
- **Decoupled structure/label.** Grouping never touches labels; labeling is a
  separate dialog reachable from the group dialog or standalone.

## Source representation

- **Unit** = one line (a proposition). Splitting is ordinary editing.
- **Group** = a contiguous run of lines nested one indent level deeper than its
  parent. Nesting depth *is* prominence (flush vs indented); equal prominence =
  equal indent.
- **Labels** = optional tags from the active taxonomy vocabulary, stored in the
  source in one of the placements below (open decision).
- **Brackets** = rendered, not authored (open decision): either Neovim extmark
  virtual text in the margin (visible while editing, never stored in the file),
  literal ASCII glyphs in the source (SIL-style), or render/export only.

## Interactions (all keyboard, all undoable)

| Action | Flow |
| :--- | :--- |
| `:SSGroup` / keymap, visual selection N>1 | opens the **group dialog** (float): the selected lines listed in order, each with a per-line prominence control; **Enter** applies with defaults (equal prominence); a key **graduates** to the label dialog |
| `:SSGroup` / keymap, cursor line | **j** grows the group with the following line, **k** with the previous, live in the buffer; **Enter** applies, **Esc** cancels |
| Label dialog | the relationship picker (pairs + singles from the active vocabulary); reachable from the group dialog, or standalone — standalone invocation on ungrouped lines groups them first |
| Pair order | a swap action (Biblearc's double-arrow): exchanges the two members' roles (e.g. Negative-Positive ↔ Positive-Negative) |
| `:SSUngroup` | drops one nesting level for the selection (inverse of group) |

## Prominence & labels

- A pair label (e.g. `HEAD-Restatement`, `Action-Manner`) names **two roles**;
  picking it sets the head member's prominence and the support member's, per the
  taxonomy `attach` rule. Single labels use the same rule for the whole group.
- Unlabeled groups carry no tag; the structure (indent) is the only truth.
- Taxonomy stays the single source of truth for tags, categories, attach rules.

## What changes from the current tree

- `ss/group.lua`: rewritten around the group dialog + j/k flow + live indent.
- Source representation: possibly literal bracket glyphs (open decision) — the
  parser must strip/ignore them if so.
- New commands/keymaps for the label dialog and order swap; existing
  `:SSGroup`/`:SSUngroup` keep their names.
- Preview/export layers unchanged: they read structure, not glyphs.

## Open decisions (asked separately; recorded here once answered)

1. ~~Bracket visibility~~ → approved: literal glyphs in the file (decision 1).
2. ~~Label placement~~ → approved: inline prefixes on member lines (decision 2).
3. ~~Branch strategy~~ → approved: straight on master (decision 3).

## Formal grammar: Horizontal Tree (architect-reviewed 2026-12-25)

The left margin of a file is a branch diagram: a standard vertical tree
rotated so branch columns run horizontally across lines. A line splits into
**Margin** (columns 0..text-start: spaces, box-drawing chars, `[TAG]` labels)
and **Proposition Text**.

1. **Vertical linkage column V**: every group's connectors sit in one column V.
2. **Lead-in glyph at V-1**: `─` (trunk) marks the HEAD/nucleus of a
   subordination; a space at V-1 with a connector at V marks a BRANCH (support).
3. **Connectors at V**: junctions `┬ ┴  ` on trunk lines show where branches
   depart (`┬` = branches below, `┴` = above); corners `┌ └` terminal branch
   points; tees `├` intermediate (n-ary); continuators `│` pass-through.
4. **Coordinate group**: no line has a trunk lead-in → all members equal
   prominence (case A: `┌─` / `└─` both at V).
5. **Depth/nesting**: a nested group's V sits one column right of its parent's;
   the aligned-right rule then pushes text further right per level.
6. **Labels**: `[TAG]` square-bracket tokens inside the margin; trunk line
   carries `─[TAG]…`, branch line `└─[TAG]─`. Any `[...]` inside the margin is
   a label; text outside the margin is proposition text even with brackets.
7. **Aligned right**: all members of a group start text at the same column;
   margin stays compact (minimal filler) so wrapping can't explode.

Resolutions of the architect's three open questions:
1. Middle-head n-ary group: middle line carries a `┤` junction (branches both
   above and below); corners/tees otherwise unchanged.
2. Coordinate-group label: sits on the first member line's margin (no wrapper
   line; labels stay inline on member lines per the locked decision).
3. Label padding: siblings extend their horizontal `─` fill to Col_text (block
   integrity); no extra margin columns beyond the aligned-right rule.

**Superseded**: space-indent nesting (the pre-redesign parser rule). Under the
Horizontal Tree grammar, leading spaces are alignment filler, not structure;
space-indent-only files parse as flat roots until their margin is built by the
grouping commands. Old fixtures regenerate via the commands.

## Implementation chunks (master)

1. **Parser**: strip margin-glyph runs; level proxy = run width / 3; spec. — done (a69c304)
2. **Glyph writer**: grouping ops maintain the margin glyph column (write/repair on group/ungroup, on save, and via :SSRefresh). — done (bd4044c); :SSRefresh repair done (b36c67e)
3. **Group dialog**: float, per-line prominence, Enter/Esc/graduate keys. — done (960636c)
4. **j/k single-line flow**; **label dialog** (pairs, order swap). — flow done (bbf0766); label dialog = :SSPickRelation; order swap done (:SSSwapHead, b36c67e)
5. **Prominence ↔ attach rule** wiring; ungroup; specs. — ungroup + modes done; attach-rule wiring pending
6. **Docs & fixes**: README/doc/AGENTS/PLANS conformed to the philosophy (this pass); `:SSGroup` marks-based selection fix (29c65c0)
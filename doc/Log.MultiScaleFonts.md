---
id:            LEXTER-DRAFT-multi-scale-fonts
title:         "Fonts at Several Scales in One Chain: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "A chain of fonts whose fonts of smaller cells are enlarged to the first's: Terminus 32 with Unifont at twice its size (2026-12-01)"
relates-to:
  - LEXTER-0016
  - LEXTER-0017
  - LEXTER-0030
decisions:
  - LEXTER-DRAFT-multi-scale-fonts-D1
  - LEXTER-DRAFT-multi-scale-fonts-D2
  - LEXTER-DRAFT-multi-scale-fonts-D3
  - LEXTER-DRAFT-multi-scale-fonts-D4
---

# Fonts at Several Scales in One Chain: Development Log

This document records a step taken at the steward's direction, before the
Later Formats' tiles ([LEXTER-0017](Plan.CellModelRevision.md)): a chain of
fonts may hold fonts of smaller cells than its first, enlarged to it, so that
a sharp font drawn for high-resolution displays, such as Terminus at 16 by 32
pixels, takes the characters it lacks from Unifont drawn at twice its size,
rather than doing without them.

**Date:** 2026-12-01

## Problem

The atlas packs a chain of fonts, the first font's glyph for each codepoint
it covers and the next font's for the rest, and both renderers draw from it
(LEXTER-D89, LEXTER-D117, LEXTER-D189). Every font of the chain had to have
the same cell (`src/atlas.lisp:%check-cell-sizes@b77c396`). Fonts drawn at
16 by 32 pixels cover few characters: Terminus at that size holds 1,356
glyphs, Latin, Greek, Cyrillic, box drawing, and blocks, and no CJK, while
Unifont, which covers 57,086, is drawn at 8 by 16. A chain of the two could
not be packed, so a terminal in the larger font drew the "no glyph" glyph
(LEXTER-D122) for every character Terminus lacks.

## Design Decisions

The steward settled each of these before the step was built.

### LEXTER-DRAFT-multi-scale-fonts-D1 — A font whose cell an integer enlarges to the chain's is enlarged by it

**Status:** Proposed

**Context:** A font's glyphs fill its own cell; the chain's cell is its first
font's. Unifont's cell of 8 by 16, doubled on both axes, is Terminus's of 16
by 32. Enlarging a bitmap by a fraction, or by different factors across and
down, distorts it.

**Decision:** At the steward's direction, the scale is inferred from the
cells: a font whose cell, enlarged by one integer on both axes, is the first
font's joins the chain at that scale, and any other cell is refused, as a
mismatched cell was. Its glyphs are enlarged when the atlas is planned, each
pixel repeated, before they are fitted to the width policy (LEXTER-D117) and
packed, so that every glyph of the atlas fills the chain's cell and nothing
after the packing changes: neither renderer, nor the records, nor the
generated glyphs, which are drawn at the chain's cell (LEXTER-D89). A wide
glyph is enlarged to two of the chain's cells, as a font's own wide glyphs
are packed (LEXTER-D126). The same rule fits tile sets to cells, by
integer scaling and slicing, in the tiles' step to come.

**Alternatives:**
- A scale given for each font of the chain. Not chosen by the steward: the
  cells already say it, and a scale they do not say would be refused.
- Glyphs enlarged when drawn, at their own size in the atlas. Not chosen:
  each glyph would need a scale that both renderers read, a bit that the
  glyph words do not spare (LEXTER-D115).

### LEXTER-DRAFT-multi-scale-fonts-D2 — Enlarged glyphs are not moved to the first font's baseline

**Status:** Proposed

**Context:** Terminus at 16 by 32 has its baseline 26 pixels below the
cell's top; Unifont's, 14 of 16, is 28 when doubled. Moving enlarged glyphs
up would align the text of the two fonts, and break the characters that fill
the cell, box drawing, blocks, and Braille, whose strokes must meet the
cell's edges.

**Decision:** At the steward's direction, enlarged glyphs sit in the cell as
they are drawn, as a fallback of the same cell does: no glyph is moved. The
difference of two pixels between the two fonts' baselines is recorded as
observed.

**Alternatives:**
- Text moved to the first font's baseline, the characters that fill the
  cell left in place. Not chosen by the steward.
- An offset given for each font. Not chosen by the steward.

### LEXTER-DRAFT-multi-scale-fonts-D3 — An atlas too large for the GPU is an error, and packing only what is used comes later

**Status:** Proposed

**Context:** Unifont at twice its size takes about 107,000 atlas columns of
16 by 32 pixels, its 49,804 wide glyphs two each: a texture of about 55 MB.
The steward's GPU takes textures of 16,384 pixels a side and more; a GPU that
stops at 4,096, as small boards' do, cannot hold it in one texture.

**Decision:** At the steward's direction, building an atlas the GPU cannot
hold signals an error that names the texture's size and the GPU's limit, as
`upload-atlas` already does for any atlas. Packing only the blocks a session
uses, or an atlas in pages, is left for later.

**Alternatives:**
- A fallback font limited to ranges of codepoints, so that a small GPU could
  take Unifont without its CJK. Not chosen for this step by the steward.

### LEXTER-DRAFT-multi-scale-fonts-D4 — The fixtures are replayed in a chain of two scales, and the font demo shows it

**Status:** Proposed

**Context:** The fixtures are replayed in two configurations, Terminus 18
and Unifont, and drawn by both renderers (LEXTER-D112); the font demo shows
each font of a list (LEXTER-D192).

**Decision:** At the steward's direction, a Log of its own records the step;
the fixtures are replayed in a third configuration, Terminus 32 with Unifont
at twice its size, on both renderers; and the font demo shows that chain as a
row of its own, beside the fonts it was made from.

**Alternatives:**
- A Plan first. Not chosen by the steward: the questions it would hold were
  settled before the step began.

## Implementation

- **`src/atlas.lisp`:** `src/atlas.lisp:%chain-scales@07a28e0`, in place of
  `%check-cell-sizes`, giving the chain's cell and each font's scale, and
  refusing a cell no integer enlarges to it;
  `src/atlas.lisp:%scale-pixels@07a28e0`, which repeats each pixel;
  `src/atlas.lisp:%font-glyph@07a28e0`, which enlarges a glyph by its font's
  scale; and `src/atlas.lisp:%plan-atlas@07a28e0` and
  `src/atlas.lisp:%fit-glyph@07a28e0`, which take each font with its scale
  (LEXTER-DRAFT-multi-scale-fonts-D1).
- **`src/demo.lisp`:** `src/demo.lisp:get-demo-fonts@07a28e0`, whose entry
  may name a chain by a list of paths, with the chain Terminus 32 and Unifont
  among its fonts; `src/demo.lisp:run-font-demo@07a28e0`, which loads a
  chain's fonts; and `src/demo.lisp:make-font-list@07a28e0`, which packs a
  chain into one atlas (LEXTER-DRAFT-multi-scale-fonts-D4).
- **`tools/check-fixtures.lisp`:** an entry of
  `tools/check-fixtures.lisp:*fonts*@07a28e0` may be a list of paths, a chain,
  loaded by `tools/check-fixtures.lisp:chain-fonts@07a28e0` and named by
  `tools/check-fixtures.lisp:chain-name@07a28e0`; and the configuration of
  Terminus 32 with Unifont, its checksums (LEXTER-DRAFT-multi-scale-fonts-D4).

### Tests

Two tests, with no GL, and one restated:

- **`tests/test-atlas.lisp`:**
  `tests/test-atlas.lisp:a-font-of-smaller-cells-is-enlarged-to-the-chain-s@07a28e0`,
  a font of half the chain's cell enlarged two times, each pixel repeated, its
  narrow glyph filling one cell and its wide glyph two, and the first font's
  glyph kept for a codepoint both cover. The test that a chain of mixed cells
  is refused, `tests/test-atlas.lisp:pack-atlas-rejects-mixed-cell-sizes@07a28e0`,
  now states the rule: a cell of another width, a cell enlarged by different
  factors across and down, and a cell larger than the first font's are
  refused.
- **`tests/test-font-demo.lisp`:**
  `tests/test-font-demo.lisp:a-chain-of-fonts-is-one-row-of-the-font-list@07a28e0`,
  a chain of fonts as one row of the font list, packed into one atlas of the
  first font's cells.

### Faults injected

- No enlargement, every font drawn at its own size: the test of the
  enlarged font fails.
- Different factors across and down allowed: the test of mixed cells fails.

## Measurements

Table: The atlas of each chain, packed with 1,024 columns.

| Chain | Cell | Atlas positions | Texture | Packing |
|---|---|---|---|---|
| Unifont | 8 by 16 | 58,317 | 8,192 by 1,696 pixels, 13.9 MB | 0.03 s |
| Terminus 32, Unifont at 2x | 16 by 32 | 58,325 | 16,384 by 3,392 pixels, 55.6 MB | 0.86 s |

Unifont's own glyphs are packed as they were loaded, with no copy; at twice
its size every glyph is copied, enlarged. In the fixtures' configuration,
256 columns, the chain's texture is 4,096 by 13,536 pixels, within the pinned
llvmpipe's limit.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1347
  checks: 1341 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture in all
  three configurations, on the GPU and the CPU renderer, on the NVIDIA driver
  and the pinned llvmpipe. In the chain, the packing gives the CPU renderer
  the ink the GPU's texture holds at all of its 55,443,456 pixels. The
  fixtures that write only characters Terminus holds at both sizes, `colors`,
  `palette`, `alt`, `many`, `underline`, and `reverse-blank`, keep the cell
  checksums they have in Terminus 18, since the two sizes hold those glyphs at
  the same atlas positions; their pixels differ.
- **What the chain draws.** Text written through the API in the chain, and
  the fixture `cjk`, were drawn by the CPU renderer and read back: Terminus's
  Latin, box drawing, and shading at 16 by 32; Unifont's CJK and symbols at
  twice their size, a CJK character two cells wide inside lines of Terminus's
  box drawing that meet; and the "no glyph" glyph for a character neither
  font holds.
- **The demo.** `run-font-demo` ran in a window on the NVIDIA driver, its
  eleven fonts loaded, the chain among them.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

## Files

Table: Files changed by this step.

| File | Action | Description |
|---|---|---|
| `src/atlas.lisp` | Modified | Fonts of smaller cells enlarged to the chain's |
| `src/demo.lisp` | Modified | The font demo's chain |
| `tools/check-fixtures.lisp` | Modified | Chains in the configurations; Terminus 32 with Unifont |
| `tests/test-atlas.lisp` | Modified | The test of an enlarged font; the rule of mixed cells |
| `tests/test-font-demo.lisp` | Modified | A chain in the font list |

## Outstanding Work

- **Small GPUs:** packing only the blocks a session uses, or an atlas in
  pages, so that a chain of Unifont at twice its size fits a GPU whose
  textures stop at 4,096 pixels (LEXTER-DRAFT-multi-scale-fonts-D3).
- **The baselines,** two pixels apart in Terminus 32 and Unifont at twice its
  size, should they show in mixed text (LEXTER-DRAFT-multi-scale-fonts-D2).
- **Bold companions** (LEXTER-D116), when they are built, in a chain of
  several scales: Terminus 32 has its bold, `ter-u32b`.

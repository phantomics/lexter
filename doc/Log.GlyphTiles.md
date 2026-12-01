---
id:            LEXTER-DRAFT-glyph-tiles
title:         "Tiles Drawn as One-Bit Glyphs: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Tile sets of up to four colors packed into the text atlas as one-bit glyphs, written by put-tile, and Kenney's 1-Bit Pack drawn in a demo (2026-12-01)"
relates-to:
  - LEXTER-0016
  - LEXTER-0017
  - LEXTER-DRAFT-multi-scale-fonts
decisions:
  - LEXTER-DRAFT-glyph-tiles-D1
  - LEXTER-DRAFT-glyph-tiles-D2
  - LEXTER-DRAFT-glyph-tiles-D3
  - LEXTER-DRAFT-glyph-tiles-D4
  - LEXTER-DRAFT-glyph-tiles-D5
  - LEXTER-DRAFT-glyph-tiles-D6
  - LEXTER-DRAFT-glyph-tiles-D7
  - LEXTER-DRAFT-glyph-tiles-D8
---

# Tiles Drawn as One-Bit Glyphs: Development Log

This document records a step taken at the steward's direction, before the
tile format of LEXTER-D91 ([LEXTER-0016](Arch.CellModel.md)): tiles drawn
with what the plain and inline-color formats already have. A tile set's
tiles, of up to four colors, are packed into the text atlas as one-bit
glyphs, a layer for each color, so that a game, a board, or a map can be
drawn now, and format 4's sixteen-color tiles, with their texture and color
cycling, follow as the next step of the Later Formats
([LEXTER-0017](Plan.CellModelRevision.md)).

**Date:** 2026-12-01

## Problem

The Later Formats' tiles wait on the tile format, its texture, and both
renderers' reading of it, and those waited on LEXTER-O45, LEXTER-O50, and
LEXTER-O51, which the steward has now resolved. Much of what a program wants
from tiles needs less: Kenney's 1-Bit Pack, for one, draws every tile in one
color over a ground. The atlas already holds one-bit glyphs, the plain format
already stacks up to six of them in a cell, each in a slot of its own
(LEXTER-D84, LEXTER-D85), and the atlas can enlarge a bitmap by an integer to
the chain's cell (LEXTER-DRAFT-multi-scale-fonts-D1). What was missing was a
way to bring a tile set into the atlas, beside the fonts and beyond the reach
of any host, a call to write a tile, and a cursor that does not rearrange a
tile's colors.

## Design Decisions

The steward settled every decision below but LEXTER-DRAFT-glyph-tiles-D4
before the step was built. That decision's call was among the steward's items
for the step, and its shape is the assistant's, as are the details noted under
LEXTER-DRAFT-glyph-tiles-D2 and LEXTER-DRAFT-glyph-tiles-D5.

### LEXTER-DRAFT-glyph-tiles-D1 — Tile sets are packed with the fonts, their glyphs after the fonts' and named beyond Unicode

**Status:** Proposed

**Context:** An atlas is packed once, from its font chain, and uploaded. Its
glyphs are named in one table, codepoints and, beyond Unicode, the generated
glyphs from 0x110000 (LEXTER-D89). A tile's glyph must be reachable by the
API and never by a host.

**Decision:** At the steward's direction, a terminal, compositor, or atlas
is given its tile sets as it is given its font chain, and they are packed
when the atlas is: their glyphs follow every font's, in a run of positions
of their own, and are named from 0x200000 upward, beyond Unicode and the
generated glyphs' names, which no decoder produces and no font maps. A tile
set added while running needs the atlas rebuilt. The fonts' glyphs keep the
positions they have in an atlas without tiles, so every fixture's cells and
pixels are unchanged.

**Alternatives:**
- Tile sets appended to a live atlas, its texture grown and uploaded again.
  Not chosen by the steward for this step.

### LEXTER-DRAFT-glyph-tiles-D2 — A tile set takes the smallest whole scale that fits, or one given, and is sliced into cells

**Status:** Proposed

**Context:** LEXTER-O51 is resolved: a tile set is fitted by enlarging its
tiles by an integer and slicing them into cells, and refused otherwise.
Kenney's tiles are 16 by 16: two cells of Unifont's 8 by 16, or, doubled,
two of Terminus 32's 16 by 32.

**Decision:** At the steward's direction, a tile set given no scale takes
the smallest integer by which its tile becomes a whole number of cells
across and down, and a scale given is used when it makes whole cells; a tile
is then sliced into those cells, each a narrow glyph. The assistant bounded
the search at a scale of 8, `+max-tile-scale+`: a whole scale always exists,
but one such as 45, which tiles of 16 by 16 would need in Terminus 18's cells
of 10 by 18, makes a tile 72 cells wide, and is refused instead. A tile set
that no scale fits is refused when the atlas is packed.

**Alternatives:**
- The scale always given by the caller. Not chosen by the steward.

### LEXTER-DRAFT-glyph-tiles-D3 — Each color of a tile is a layer in the slot of its value

**Status:** Proposed

**Context:** A cell's swatch has four slots, and each layer is drawn in one
of them over the background slot (LEXTER-D84, LEXTER-D86). A tile of four
colors is values 0–3 for each pixel.

**Decision:** At the steward's direction, a tile's pixel of value 0 is the
cell's background, and each of its values 1–3 that has ink in a cell is a
one-bit glyph there, drawn as a layer in the ink slot of that value. The
colors are disjoint, so the layers never cover one another, and need no
masks. A cell takes only the layers of the colors with ink in it, so a tile
of one color is one glyph word, and a tile of three colors fits the
inline-color format's three, so that a tile may be drawn in colors given
inline.

**Alternatives:**
- Two bitplanes and a mask: two glyphs for each tile, drawn as plane 0 in
  slot 1, plane 1 in slot 2, and plane 1 cut by plane 0 in slot 3. Not chosen
  by the steward: it takes four glyph words for every tile, too many for the
  inline-color format, to save the atlas a third of a tile's glyphs.

### LEXTER-DRAFT-glyph-tiles-D4 — `put-tile` writes a tile's cells, and may draw a character over it

**Status:** Proposed

**Context:** The API writes cells by character, by atlas position, or as
layers given one by one (LEXTER-D124). A tile takes several cells, each of
several layers.

**Decision:** `put-tile` writes a tile of a tile set with its top-left cell
at a column and row, each of its cells as far as the target reaches, in a
swatch or in colors given inline, and returns the cells it takes across and
down. Given a character, it draws it over the tile in the tile's top-left
cell, narrow, as that cell's last layer, in an ink slot of its own, by
default slot 3, as a piece's letter or a hero's @ over the ground. A tile set
that the target's atlas was not packed with is an error.

### LEXTER-DRAFT-glyph-tiles-D5 — Each tile has a stand-in character, by default a space, that its cells hold as text

**Status:** Proposed

**Context:** A surface keeps the text of each cell beside its record, for
copying and reading back (LEXTER-D124); a tile has no character of its own.

**Decision:** At the steward's direction, a tile set gives each tile a
stand-in, a character such as # for a wall, and a tile it names none for
stands in as a space, so that a map copied as text stays clean. The
assistant has every cell of a tile hold the stand-in, so that copied text
keeps the columns the map takes; a character drawn over a tile is its
top-left cell's text instead.

**Alternatives:**
- U+FFFC, the object replacement character, for a tile with no stand-in. Not
  chosen by the steward.
- A stand-in required for every tile. Not chosen by the steward.

### LEXTER-DRAFT-glyph-tiles-D6 — The block cursor over any tile's cell is the outlined block

**Status:** Proposed

**Context:** LEXTER-O45 is resolved: the cursor over a tile cell is the
outlined block, so that no tile's colors are rearranged. One-bit tiles are
cells of the plain and inline-color formats, which the block cursor would
otherwise invert.

**Decision:** At the steward's direction, the rule covers every tile cell:
a cell any of whose layers is a tile glyph, which a range test of its
position against the atlas's run of tile glyphs finds, is a tile's cell, and
the block cursor over it is the outlined block, in the color of its topmost
layer. A tile's cell with no ink in it, and every other cell, take the block
cursor as before.

**Alternatives:**
- Only format 4's cells, one-bit tiles inverted as text is. Not chosen by
  the steward.

### LEXTER-DRAFT-glyph-tiles-D7 — Sheets are read from PNG by an optional system, and the demo draws Kenney's 1-Bit Pack

**Status:** Proposed

**Context:** Tile sets come as sheets: images of tiles in a grid. The core
system reads no images. Ultima 6's tiles cannot be shipped; Kenney's 1-Bit
Pack is CC0, its tiles 16 by 16, with sample maps in Tiled's format.

**Decision:** At the steward's direction, the system `lexter/tile-sheets`
reads PNG sheets with pngload, which only it depends on. A tile's pixel is 0
where the sheet is transparent, or of its key color, by default its first
pixel's when it has no alpha, and its other colors, at most three, take the
values 1–3, darkest first, and are kept as the tile's colors. The demo draws
the pack's map `sample_fantasy` from its sheet `tileset_legacy.png`, each id
that the map flips made a tile of its own, since glyphs have no flips; the
pack is kept outside the repository, beside the fonts.

**Alternatives:**
- Netpbm, as `lexter/pbm` reads fonts, the sheets converted beforehand. Not
  chosen by the steward.

### LEXTER-DRAFT-glyph-tiles-D8 — The error for palette slots that run out comes with format 4

**Status:** Proposed

**Context:** LEXTER-O50 is resolved: a request for a palette slot when none
is free fails with an error. Today a terminal opened when every slot is
taken draws in slot 0 (`src/swatches.lisp:allocate-palette-slot@b77c396`).

**Decision:** At the steward's direction, the allocator changes with format
4, whose tile sets ask for palettes of their own, and terminals with it. One-
bit tiles draw in their target's palette and ask for no slot.

**Alternatives:**
- The error now, for every request. Not chosen by the steward: nothing in
  this step requests a slot.

## Implementation

- **`src/atlas.lisp`:** the tile set, `src/atlas.lisp:tile-set@ee4c72e`,
  `src/atlas.lisp:make-tile-set@ee4c72e`, `src/atlas.lisp:tile-set-count@ee4c72e`,
  `src/atlas.lisp:tile-stand-in@ee4c72e`, and `src/atlas.lisp:tile-colors@ee4c72e`;
  `src/atlas.lisp:tile-set-fit@ee4c72e`, its scale and cells, bounded by
  `src/atlas.lisp:+max-tile-scale+@ee4c72e` (LEXTER-DRAFT-glyph-tiles-D2);
  `src/atlas.lisp:%tile-slice@ee4c72e` and `src/atlas.lisp:%plan-tiles@ee4c72e`, the glyph of each
  color of each cell, and `src/atlas.lisp:tile-layout@ee4c72e`, their positions in an
  atlas (LEXTER-DRAFT-glyph-tiles-D3); `src/atlas.lisp:pack-atlas@ee4c72e`,
  `src/atlas.lisp:build-atlas@ee4c72e`, and `src/atlas.lisp:atlas-columns-for@ee4c72e`, which take
  tile sets, and the atlas's `tile-layouts`, `tile-start`, and `tile-end`, in
  `src/atlas.lisp:atlas@ee4c72e`, named from `src/atlas.lisp:+tile-name-base+@ee4c72e`, with
  `src/atlas.lisp:atlas-tile-layout@ee4c72e` and `src/atlas.lisp:atlas-tile-glyph-p@ee4c72e`
  (LEXTER-DRAFT-glyph-tiles-D1).
- **`src/surface.lisp`:** `src/surface.lisp:put-tile@ee4c72e`
  (LEXTER-DRAFT-glyph-tiles-D4, LEXTER-DRAFT-glyph-tiles-D5).
- **`src/overlays.lisp`:** `src/overlays.lisp:tile-cell-p@ee4c72e`, and
  `src/overlays.lisp:add-cursor@ee4c72e`, which draws the outlined block over
  a tile's cell (LEXTER-DRAFT-glyph-tiles-D6).
- **`src/panes/compositor.lisp`, `src/unix-term.lisp`:** a compositor's
  `tile-sets`, in `src/panes/compositor.lisp:compositor@ee4c72e`, given to
  `src/panes/compositor.lisp:make-paned-compositor@ee4c72e`,
  `src/unix-term.lisp:make-terminal@ee4c72e`, and
  `src/unix-term.lisp:run-terminal@ee4c72e`, and packed with the fonts by
  `src/panes/compositor.lisp:compositor-initialize-windowless@ee4c72e` and the
  compositor's `gui-initialize` (LEXTER-DRAFT-glyph-tiles-D1). The docstrings
  of `make-terminal` and `run-terminal` now state the rule of
  LEXTER-DRAFT-multi-scale-fonts-D1, where they said that every font must
  have the same cell.
- **`src/tile-sheets.lisp`, `lexter.asd`:** the system `lexter/tile-sheets`:
  `src/tile-sheets.lisp:sheet-tiles@ee4c72e`,
  `src/tile-sheets.lisp:read-tile-sheet@ee4c72e`, and
  `src/tile-sheets.lisp:load-tile-sheet@ee4c72e`;
  `src/tile-sheets.lisp:transform-tile@ee4c72e`, Tiled's flips;
  `src/tile-sheets.lisp:read-tile-map@ee4c72e` and
  `src/tile-sheets.lisp:map-tile-set@ee4c72e`, a Tiled map and the tile set of
  the ids it uses; and the demo, `src/tile-sheets.lisp:draw-tile-demo@ee4c72e`
  and `src/tile-sheets.lisp:run-tile-demo@ee4c72e`
  (LEXTER-DRAFT-glyph-tiles-D7).
- **`tools/check-tiles.lisp`:** `tools/check-tiles.lisp:scene@ee4c72e`, the
  demo's scene, with a block cursor over a tile and one over text, drawn by
  `tools/check-tiles.lisp:check@ee4c72e` on the GPU and by the CPU renderer in
  each chain of `tools/check-tiles.lisp:*chains*@ee4c72e`, Unifont and Terminus
  32 with Unifont, the two images compared.

### Tests

`tests/test-tiles.lisp`, a suite of its own, `tiles`, with no GL, its tile
set three tiles of 4 by 3 pixels, enlarged two times to two cells in the
test font's cells of 4 by 6, made by
`tests/test-tiles.lisp:make-test-tile-set@ee4c72e` and packed by
`tests/test-tiles.lisp:with-clean-tiles@ee4c72e`:

- **Fitting:** the smallest scale that makes whole cells, and a scale given,
  `tests/test-tiles.lisp:a-tile-set-takes-the-smallest-scale-that-makes-whole-cells@ee4c72e`;
  refusals of a scale that leaves a fraction of a cell, of a set no scale up
  to 8 fits, and of the atlas packed with it,
  `tests/test-tiles.lisp:a-tile-set-that-no-whole-scale-fits-is-refused@ee4c72e`; tiles of the wrong
  size or of a value beyond 3, `tests/test-tiles.lisp:a-tile-set-rejects-tiles-it-cannot-hold@ee4c72e`;
  stand-ins by sequence and by alist,
  `tests/test-tiles.lisp:a-tile-s-stand-in-is-given-by-a-sequence-or-an-alist@ee4c72e`.
- **Packing:** the tile glyphs after the fonts', in a run named from
  0x200000, the fonts' positions unchanged,
  `tests/test-tiles.lisp:tile-glyphs-follow-the-fonts-glyphs-named-beyond-unicode@ee4c72e`; each
  color's glyph of a cell, the enlarged pixels of its value, and no glyph
  where a color has no ink,
  `tests/test-tiles.lisp:each-color-of-a-tile-cell-is-a-glyph-of-its-enlarged-pixels@ee4c72e`.
- **Writing:** the layers of a tile in the slots of their values,
  `tests/test-tiles.lisp:a-tile-is-written-as-a-layer-for-each-color-in-its-slot@ee4c72e`; a tile
  drawn by the CPU renderer, each pixel in the slot of its value,
  `tests/test-tiles.lisp:a-tile-is-drawn-in-the-slots-of-its-values@ee4c72e`; stand-ins as text,
  `tests/test-tiles.lisp:a-tile-s-cells-hold-its-stand-in-as-text@ee4c72e`; a character over a tile,
  `tests/test-tiles.lisp:a-character-over-a-tile-is-its-top-left-cell-s-last-layer@ee4c72e`; a tile in
  inline colors, and a character over a tile of three colors refused there,
  `tests/test-tiles.lisp:a-tile-in-inline-colors-holds-three-glyph-words@ee4c72e`; a tile clipped at
  the grid's edge, `tests/test-tiles.lisp:a-tile-is-written-only-as-far-as-the-grid-reaches@ee4c72e`;
  a tile set the atlas was not packed with refused,
  `tests/test-tiles.lisp:a-tile-set-not-packed-in-the-atlas-cannot-be-written@ee4c72e`.
- **The cursor:** a tile's cells found by their glyphs, and the outlined
  block over one, in its topmost layer's slot, where text takes the
  exchanged copy, `tests/test-tiles.lisp:the-block-cursor-over-a-tile-is-the-outlined-block@ee4c72e`.
- **Sheets:** colors as values, darkest first, spacing passed over and the
  key color the first pixel's, `tests/test-tiles.lisp:a-sheet-s-colors-become-values-darkest-first@ee4c72e`;
  transparency by alpha, and a tile of four colors refused,
  `tests/test-tiles.lisp:a-transparent-pixel-of-a-sheet-is-value-0@ee4c72e`; a map's flipped ids made
  tiles of their own, `tests/test-tiles.lisp:a-map-s-flipped-ids-become-tiles-of-their-own@ee4c72e`.

### Faults injected

Each was caught by the tests named:

- Tiles not enlarged: the enlarged-pixels test and the rendering test.
- Every layer in slot 1: the layers test, the rendering test, and the
  cursor test.
- The cursor rule removed: the cursor test.
- No stand-in written: the stand-in test and the character test.
- The search for a scale begun at 2: the fitting test.
- The run's first position, or its last, recorded wrongly: the packing test.
- A sheet's colors lightest first: both sheet tests. Its key color ignored:
  the first sheet test. Its alpha ignored: the transparency test.
- Tiled's diagonal flip ignored: the map test.

## Measurements

Table: Kenney's monochrome sheet, 1,078 tiles of 16 by 16, packed with
Unifont into an atlas of 1,024 columns.

| Measure | Value |
|---|---|
| Sheet read | 0.08 s |
| Tile glyphs | 2,142: two cells for each tile, less 14 cells without ink |
| Atlas rows | 106 without tiles, 108 with them |
| Packing | 0.04 s without tiles, 0.06 s with them |

The demo's map uses 70 distinct tiles, its flipped ids among them, in 278
glyphs.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1428
  checks: 1422 pass and 6 fail, the reproduction tests of LEXTER-O25,
  LEXTER-O31, and LEXTER-O34, as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture in its
  three configurations, on the GPU and the CPU renderer, on the NVIDIA
  driver and the pinned llvmpipe: an atlas without tile sets is packed as
  before.
- **The tile scene on both renderers.** `tools/check-tiles.lisp` draws the
  demo's scene equal on the GPU and the CPU renderer, on both drivers, with
  the same checksums: in Unifont, 768 by 416 pixels, `#xD3EDD481CDE995BB`; in
  Terminus 32 with Unifont, 1,536 by 832, `#x64179377F255BB5B`.
- **What the demo draws.** The scene drawn by the CPU renderer and read
  back matches the pack's own preview of the map, its flipped river banks
  among it; the @ is drawn over its tile; the cursor over a tile is the
  outlined block in the tile's color, and over text the inverted block.
- **The demo.** `run-tile-demo` ran in a window on the NVIDIA driver in
  Unifont, 768 by 416 pixels, and in Terminus 32 with Unifont, 1,536 by 832.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

## Files

Table: Files changed by this step.

| File | Action | Description |
|---|---|---|
| `src/atlas.lisp` | Modified | Tile sets, their fitting, slicing, and packing |
| `src/surface.lisp` | Modified | `put-tile` |
| `src/overlays.lisp` | Modified | The outlined block over a tile's cell |
| `src/packages.lisp` | Modified | The exports of the above |
| `src/panes/compositor.lisp` | Modified | A compositor's tile sets |
| `src/unix-term.lisp` | Modified | A terminal's tile sets; docstrings of the font chain |
| `src/tile-sheets.lisp` | Created | PNG sheets, Tiled maps, and the tile demo |
| `lexter.asd` | Modified | The system `lexter/tile-sheets`; the suite's file and dependency |
| `tools/check-tiles.lisp` | Created | The tile scene on both renderers |
| `tests/test-tiles.lisp` | Created | The suite `tiles` |
| `tests/helpers.lisp` | Modified | The suite `tiles` among the fast suites |

## Outstanding Work

- **Format 4:** sixteen-color tiles with their texture, flips, offsets, and
  color cycling (LEXTER-D91, LEXTER-D95), and with them the error for palette
  slots that run out (LEXTER-DRAFT-glyph-tiles-D8).
- **Tile sets while running,** should a program need to load one after its
  atlas is built (LEXTER-DRAFT-glyph-tiles-D1).
- **The bound on a scale,** 8, for the steward's review
  (LEXTER-DRAFT-glyph-tiles-D2).

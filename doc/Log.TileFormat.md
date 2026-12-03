---
id:            LEXTER-DRAFT-tile-format
title:         "The Tile Format: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Format 4 built: tiles of sixteen colors in a texture of their own, tile palettes, color cycling on two clocks, tile fonts, and a demo of the steward's arcade fonts and bubbler (2026-12-02)"
relates-to:
  - LEXTER-0016
  - LEXTER-0017
  - LEXTER-DRAFT-glyph-tiles
decisions:
  - LEXTER-DRAFT-tile-format-D1
  - LEXTER-DRAFT-tile-format-D2
  - LEXTER-DRAFT-tile-format-D3
  - LEXTER-DRAFT-tile-format-D4
  - LEXTER-DRAFT-tile-format-D5
  - LEXTER-DRAFT-tile-format-D6
  - LEXTER-DRAFT-tile-format-D7
  - LEXTER-DRAFT-tile-format-D8
  - LEXTER-DRAFT-tile-format-D9
---

# The Tile Format: Development Log

This document records the Later Formats' tiles
([LEXTER-0017](Plan.CellModelRevision.md)), built at the steward's
direction: format 4 of the cell model ([LEXTER-0016](Arch.CellModel.md)), as
LEXTER-D91 and LEXTER-D95 specify it, a bottom and a top tile of sixteen
colors in a texture of their own, read through swatches A–D, with up to
three glyph layers over them and colors that cycle on two clocks. It follows
the one-bit tiles drawn as glyphs
([LEXTER-DRAFT-glyph-tiles](Log.GlyphTiles.md)), whose tile sets it extends.

**Date:** 2026-12-02

## Problem

The record of a tile cell, its order of drawing, and its color cycles were
specified (LEXTER-D91, LEXTER-D95), and the questions they waited on
resolved: the cursor over a tile cell (LEXTER-O45), palette slots that run
out (LEXTER-O50), and the fitting of tile sets (LEXTER-O51). Nothing drew
them: the format had no manifest, both renderers drew a record of format 4
in its background slot, no texture held tiles, nothing gave a tile set's
colors a palette or a cell its swatches, and nothing stepped the cycle
clocks.

## Design Decisions

The steward settled these before and during the step, and answered the
questions they raised; where the assistant chose a detail, the decision says
so. The steward also gave the step its material: three arcade fonts and a
bubbler, as sheets of values from the steward's own functions in April, and
the BlockGradient blocks.

### LEXTER-DRAFT-tile-format-D1 — Tile sets of the tile format are packed with the fonts into a tile texture of their own

**Status:** Proposed

**Context:** LEXTER-D91 keeps tiles in an `R8UI` texture apart from the
font's atlas, addressed by fourteen bits, tile 0 no tile. Tile sets of glyphs
are packed when the atlas is (LEXTER-DRAFT-glyph-tiles-D1).

**Decision:** At the steward's direction, a set of the tile format is given
to the atlas as a set of glyphs is, and packed when the atlas is: fitted and
sliced into the atlas's cells by the rule of LEXTER-O51, each slice keeping
its values 0–15 as one tile of the tile texture, from tile 1. The assistant
made the two one type, `tile-set`, told apart by its `:kind`, `:glyphs` or
`:tiles`, as the assistant proposed, and had slices of equal values share
one tile. The texture is laid out in rows of as many cells as fit 1,024
texels; an atlas without such sets has none, and its glyphs keep their
positions either way.

**Alternatives:**
- Tile sets loaded while running. Not chosen by the steward, as for tile
  sets of glyphs.
- Two types of tile set. Not chosen: their fitting, slicing, stand-ins, and
  layouts are the same.

### LEXTER-DRAFT-tile-format-D2 — A set's values are given, its colors lie from its offset, and a cell's swatches are composed from its tiles

**Status:** Proposed

**Context:** The steward chose, for sheets drawn in colors, that each tile's
colors are its own and that two tiles in a cell divide A–D between them,
and that a set's colors may be replaced in a call, for palette variants. The
steward's sheets come as values already assigned, the ramp first.

**Decision:** At the steward's direction, a set of the tile format is made
from values, as `matrix-tiles` slices them from a sheet's matrix, and gives
the colors of the color positions its values reach from the set's offset; a
tile may have colors of its own. A cell's sixteen colors are composed from its
two tiles: each swatch that a tile's values reach, at the offset it is drawn
at and less the top tile's transparent value, takes that tile's colors, the
top tile's where both reach one, so that a letter in A–B over the bubbler in
C–D needs no colors given. A call may give sixteen colors in their place. The
cell's cycle fields are likewise its tiles' sets': A–B's from the set that
supplied A–B, C–D's from the set that supplied C–D, unless the call gives
them.

**Alternatives:**
- Colors assigned by the loader from a sheet's colors, per tile in pairs.
  Not needed: the steward's sheets are values, and the PNG loader's
  assignment stays for sheets without one.

### LEXTER-DRAFT-tile-format-D3 — The sets a cell stacks share a tile palette, the default palette's sixteen colors first

**Status:** Proposed

**Context:** A cell has one palette slot, which its glyph layers and its
tiles both read (LEXTER-D87). A set wanting a palette is allocated a slot
(LEXTER-D92), and LEXTER-O50 is resolved: a request when none is free fails.

**Decision:** At the steward's direction, a tile palette holds the default
palette's sixteen colors in entries 0–15, so that glyphs over tiles draw in
the colors text does, and then each color of the sets bound to it, at most
240. The sets whose tiles share cells are bound to one tile palette, in a
slot the caller allocates; a compositor allocates one for its sets when its
atlas is assembled, and draws it with the panes' palettes. Swatches of a
tile palette are interned in the swatch table it is given, each set of
sixteen colors once.

### LEXTER-DRAFT-tile-format-D4 — `put-tiles` writes a tile cell, and `put-tile-string` writes text in a tile font

**Status:** Proposed

**Context:** The steward asked that the API write strings in a tile font, by
its stand-ins, the sheet's characters.

**Decision:** At the steward's direction, `put-tile-string` writes each
character as the tile whose stand-in it is, as the top tile, over a pattern
beneath, whose cells it takes by their place in the grid so that the pattern
runs unbroken under the text; a character the font lacks is drawn from the
grid's own font. Its shape, and `put-tiles`'s, are the assistant's:
`put-tiles` takes a bottom and a top tile, each with its flips, offset,
transparency field, and one of its cells to write alone; glyph words over
them, or a function giving each cell's; a character; and colors, cycles, and
the bit that draws the top tile above the glyphs. A tile of several cells is
written in each, mirrored in order when flipped. Each cell holds the top
tile's stand-in, or the bottom tile's, as its text
(LEXTER-DRAFT-glyph-tiles-D5), and the outlined block is the cursor over it
(LEXTER-O45).

### LEXTER-DRAFT-tile-format-D5 — A font's shadow is drawn as glyph layers where the swatches have no room

**Status:** Proposed

**Context:** A cell's sixteen positions are shared by its two tiles: the
Donpachi letters' eight greens and the bubbler's eight colors fill them.

**Decision:** At the steward's direction, a font's shadow that the swatches
cannot hold is drawn from a tile set of glyphs numbered as the font's tiles
are, its glyphs layers in the glyph swatch: Donpachi's and Saboten Bomber's.
R-Type Leo's shadow fits its swatches, at value 5, and stays there.

### LEXTER-DRAFT-tile-format-D6 — The steward's sheets are read as sections of a sheet file, their values the indices less 1, the ramp first

**Status:** Proposed

**Context:** The steward's file `tileIndices.txt` holds each sheet's indices,
as a Lisp array or as APL prints a matrix, and its palette, as a list of
colors. The fonts' indices begin with the ramp, then the background, then the
shadow; the bubbler's run 2–9.

**Decision:** At the steward's direction, `read-sheet-file` reads the
sections by their headers, a trailing " font" dropped from a name so that a
font's indices and palette are one sheet. The fonts' values are their
indices less 1, their backgrounds the transparent value: 8 for Donpachi,
4 for R-Type Leo, and 0 for Saboten Bomber, whose ramp keeps values 1–13 so
that its background can be 0. The bubbler's values are its indices less 2,
index 2 its first color, drawn at offset 2. The file is kept beside the
sheets, in `../tilesets/`, outside the repository.

### LEXTER-DRAFT-tile-format-D7 — The demo cycles three arcade fonts over the bubbler, and a check draws it on both renderers

**Status:** Proposed

**Context:** The steward chose color cycling for the showcase, in arcade
fonts with gradients, the stone blocks being unsuited to it, and the
BlockGradient blocks for palettes and keys.

**Decision:** At the steward's direction, `run-tile-font-demo` draws the
Donpachi font's eight greens cycling as A–B's one group of eight over the
bubbler cycling as C–D's on the second clock; R-Type Leo's four greens,
recolored by the steward's palette, enlarged to 16 by 16, cycling as A–B's
first four; Saboten Bomber's thirteen shades in the steward's loop of sixteen
colors, enlarged, cycling all sixteen over a still pattern of glyph layers,
the top tile drawn above them; text of the grid's own font, its letters
windows onto the bubbler; a row of BlockGradient keys in three palettes, a
cursor among them and one pressed; and, as the assistant added, a row of
every cycle code. `tools/check-tiles.lisp` draws the scene at five steps of
the clocks on the GPU and with the CPU renderer. dawn_of_the_gods waits for
its author and license.

### LEXTER-DRAFT-tile-format-D8 — The cycle clocks are a compositor setting, and step frames only while a cell cycles

**Status:** Proposed

**Context:** The steward chose clocks set for each compositor, at 8 and 4
steps a second, drawing a frame at each step while a cycling cell is on
screen.

**Decision:** At the steward's direction, the setting `cycle-rates` gives
the two clocks' steps a second, 8 and 4 by default; the compositor runs them
from its ticks and gives their steps to both renderers. Whether the composed
grid holds a cell that cycles is found after each flush, by a pass over its
records for a tile record whose cycle fields or grouping bit are set
(`records-cycle-p`); only then does a step call for a frame, and the
compositor's wait end at the next step. The demo, which has no compositor,
steps its clocks from the time, at 12 and 6.

### LEXTER-DRAFT-tile-format-D9 — A request for a palette slot when none is free signals an error, terminals included

**Status:** Proposed

**Context:** A terminal opened when every slot was taken drew in slot 0
(LEXTER-DRAFT-glyph-tiles-D8 deferred LEXTER-O50's error to this step).

**Decision:** At the steward's direction, `allocate-palette-slot` signals
`palette-slots-exhausted` when every slot is taken, for terminals and tile
palettes alike; no owner is given a slot in use or slot 0.

## Implementation

Code references are given without revisions until the code is committed,
when they are pinned to the commit that holds it.

- **`src/manifests.lisp`:** the manifests `tile-field` and `tile-record`, and
  `write-tile-record`, `patch-tile-record`, `read-tile-record`, and
  `read-tile-record*`; `glyph-format-p` and `format-glyph-words` take the
  tile format, of three glyph words, and the accessors of glyph words read
  it; `record-invariant-violations` checks it, with `:tile-flips` for tile 0
  flipped; and `records-cycle-p` (LEXTER-DRAFT-tile-format-D8).
- **`src/atlas.lisp`:** `tile-set`'s kind, palette, offset, transparency,
  cycles, and tile palette, and `make-tile-set`'s; `matrix-tiles`
  (LEXTER-DRAFT-tile-format-D2); `%plan-texture-tiles`, the atlas's `tiles`,
  `atlas-tile-pixels`, `atlas-tile-texture-cols`, and `%tile-texture-data`
  and `%upload-tile-texture`, which `upload-atlas` calls
  (LEXTER-DRAFT-tile-format-D1).
- **`src/tiles.lisp`:** tile palettes, `make-tile-palette`,
  `tile-palette-index`, `tile-palette-swatches`, and `bind-tile-sets`
  (LEXTER-DRAFT-tile-format-D3); `%compose-colors` and `%write-tile-cell`
  (LEXTER-DRAFT-tile-format-D2); and `put-tiles`, `put-tile-string`, and
  `tile-font-tile` (LEXTER-DRAFT-tile-format-D4, LEXTER-DRAFT-tile-format-D5).
- **`src/cpu-renderer.lisp`:** `%decode-tiles`, `cycle-position`,
  `tile-value`, and `pixel-color`, which draws a tile cell's pixel in the
  order of LEXTER-D91; colors 4–19 of a decoded cell, its sixteen positions;
  and the clocks given to `render-grid` and `render-entries`.
- **`src/shaders.lisp`, `src/renderer.lisp`:** the fragment shader's
  `tile_value`, `cycle_position`, and the tile cell's pixel, the tile texture
  on unit 3, `u_tile_cols`, and `u_clocks`, which `render-frame` takes.
- **`src/overlays.lisp`:** `tile-cell-p` finds a record of the tile format
  with a tile (LEXTER-O45).
- **`src/swatches.lisp`:** `palette-slots-exhausted`, signalled by
  `allocate-palette-slot` (LEXTER-DRAFT-tile-format-D9).
- **`src/panes/compositor.lisp`, `src/panes/profile.lisp`:** the setting
  `cycle-rates`; `update-compositor-cycles`, `%seconds-to-cycle-step`, and the
  compositor's `cycle-steps` and `cycling`, given to the renderers and the
  wait (LEXTER-DRAFT-tile-format-D8); and its `tile-palette`, bound in
  `%compositor-assemble` and drawn with the panes' palettes
  (LEXTER-DRAFT-tile-format-D3).
- **`src/tile-sheets.lisp`:** `read-sheet-file` (LEXTER-DRAFT-tile-format-D6),
  `png-matrix`, and the demo, `tile-font-demo-sets`, `draw-tile-font-demo`, and
  `run-tile-font-demo` (LEXTER-DRAFT-tile-format-D7).
- **`tools/check-tiles.lisp`:** `check-tile-format`.
- **`src/test-rig.lisp`:** the record drawing check's cell of a format not
  drawn is of the void, format 1, now that format 4 is drawn.

### Tests

`tests/test-tile-format.lisp`, a suite of its own, `tile-format`, with no GL,
its sets in the test font's cells of 4 by 6:

- **The record:** its fields where LEXTER-D91 puts them, byte by byte; tile 0
  flipped, and a reserved bit, breaking its invariants; and records that
  cycle, by each cycle field and the grouping bit, and not by the slots.
- **Tile sets:** a sheet's matrix sliced and mapped; values to 15, and a
  palette from its offset; tiles of the texture from 1, shared by equal
  slices, a tile of two cells in two.
- **Tile palettes:** the default colors first, each color once, and more
  than 240 refused; swatches interned once.
- **Writing:** a cell's tiles, offsets, transparency, palette slot, and
  composed swatches, the top set's where both reach one; a tile of two cells,
  mirrored when flipped, and one cell written alone; a character over tiles;
  sets of two palettes, an unbound set, and four glyph words refused.
- **Drawing:** the top tile's transparent value showing the bottom tile;
  glyphs over tiles, and the top tile above them; flips; and a cell's colors
  cycled at the clocks' steps.
- **Cycles:** every case of LEXTER-D95's table in `cycle-position`.
- **The cursor:** the outlined block over a tile cell.
- **Tile fonts:** a string over a pattern beneath, by place, with a character
  the font lacks; a shadow as glyph layers.
- **Sheet files:** sections by their headers, of each form.
- **The compositor:** its tile palette in a slot of its own, and a full
  allocator refused; its clocks calling for frames only while cells cycle.

Restated, as format 4 is now drawn: the CPU renderer's test of a format not
drawn, and the manifests' test of `:format`, now name the void;
`tests/test-swatches.lisp`'s test of a full allocator now expects the error.

### Faults injected

Each was caught by the tests named, or by `tools/check-tiles.lisp`:

- A cycle of eight not moving: the cycling test. The reverse sixteen-color
  cycle run forward: the cycles test.
- No transparency: the transparency test and the glyphs test. The top tile
  never above the glyphs: the glyphs test. No flip across: the flip test. The
  offset ignored: the transparency test.
- Colors composed bottom over top: the swatches test. Slices not shared: the
  texture test. Tile cells not found by their format: the cursor test.
- Cycle bits misread, from bit 3 or from bit 0: the test of records that
  cycle. Every tick a frame: the compositor's clocks test.
- The pattern beneath not taken by place: the tile font test. A tile's cells
  not mirrored: the two-cell test. The tile palette without the default
  colors: the palette test and the drawing tests.
- In the shader alone, the reverse cycle run forward, and grouping ignored:
  `tools/check-tiles.lisp` finds the GPU's images differing from the CPU
  renderer's.

## Measurements

The demo's atlas, IGSVGA8 with the six sets, holds 863 tiles in its tile
texture, 128 to a row, 1,024 by 112 texels; when the sets are bound, its
tile palette holds 58 entries, the default sixteen among them, and the
keys' palettes add their colors as they are drawn.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1552
  checks: 1546 pass and 6 fail, the reproduction tests of LEXTER-O25,
  LEXTER-O31, and LEXTER-O34, as before.
- **Both renderers.** `tools/check-tiles.lisp` draws the demo's scene equal on
  the GPU and the CPU renderer at clocks 0 0, 1 0, 3 5, 13 7, and 100 29, on
  the NVIDIA driver and the pinned llvmpipe, with the same checksums, and its
  one-bit scenes as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture in its
  three configurations on both drivers.
- **What the demo draws.** The scene drawn by the CPU renderer and read back:
  each font's ramp moving through its letters from step to step and the
  bubbler on its own clock beneath them, Saboten Bomber's loop over its
  pattern, the bubbler through the grid font's letters, the keys in three
  palettes, the pressed key sunken, and the cursor over the selected key
  outlined.
- **The demo.** `run-tile-font-demo` ran in a window on the NVIDIA driver,
  1,280 by 480 pixels at scale 2.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

## Files

Table: Files changed by this step.

| File | Action | Description |
|---|---|---|
| `src/manifests.lisp` | Modified | The tile record and its checks |
| `src/atlas.lisp` | Modified | Tile sets of the tile format and the tile texture |
| `src/tiles.lisp` | Created | Tile palettes, `put-tiles`, and `put-tile-string` |
| `src/cpu-renderer.lisp` | Modified | Tile cells and their cycles |
| `src/shaders.lisp` | Modified | Tile cells and their cycles |
| `src/renderer.lisp` | Modified | The tile texture and the clocks |
| `src/overlays.lisp` | Modified | The cursor over a tile cell |
| `src/swatches.lisp` | Modified | The error when palette slots run out |
| `src/packages.lisp` | Modified | The exports of the above |
| `src/panes/compositor.lisp` | Modified | The clocks and the tile palette |
| `src/panes/profile.lisp`, `src/panes/packages.lisp` | Modified | The setting `cycle-rates` |
| `src/tile-sheets.lisp` | Modified | Sheet files, PNG matrices, and the demo |
| `src/test-rig.lisp` | Modified | A format not drawn is the void |
| `lexter.asd` | Modified | `src/tiles.lisp`; the suite's file |
| `tools/check-tiles.lisp` | Modified | The tile format's scene on both renderers |
| `tests/test-tile-format.lisp` | Created | The suite `tile-format` |
| `tests/helpers.lisp` | Modified | The suite among the fast suites |
| `tests/test-cpu-renderer.lisp`, `tests/test-manifests.lisp`, `tests/test-swatches.lisp` | Modified | Restated as above |

## Outstanding Work

- **dawn_of_the_gods,** a scene of tiles of up to ten colors, once its author
  and license are known.
- **Masks that cut tiles** (LEXTER-O55), a step of its own.
- **Partial redraw** of the rows a clock changes, with the clock masks of
  LEXTER-D113, when Phase 6 is taken up; until then a step redraws the grid.
- **A host protocol** by which a program run in a terminal writes tiles; for
  now tiles are written through the API.
- **Code references** to the code this step adds, pinned to the commit that
  holds it.

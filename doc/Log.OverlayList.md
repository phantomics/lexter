---
id:            LEXTER-DRAFT-overlay-list-log
title:         "The Overlay List (Phase 4): Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Phase 4, step 1: the overlay instance and the list (2026-11-21); step 2: the overlay pass (2026-11-21)"
relates-to:
  - LEXTER-0027
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-DRAFT-dense-cell-model
decisions:
  - LEXTER-DRAFT-overlay-list-log-D1
  - LEXTER-DRAFT-overlay-list-log-D2
  - LEXTER-DRAFT-overlay-list-log-D3
  - LEXTER-DRAFT-overlay-list-log-D4
---

# The Overlay List (Phase 4): Development Log

This document chronicles Phase 4 of the cell-model revision
([LEXTER-0017](Plan.CellModelRevision.md)), the overlay list, as its plan
([LEXTER-0027](Plan.OverlayList.md)) lays it out: cursors, highlights, and
whatever else moves or lasts a moment, drawn from a list of overlay
instances over the composed grid rather than written into it (LEXTER-D105,
LEXTER-D93). The phase is built in eight steps, and this document gains a
dated update as each lands:

1. **The overlay instance and the list,** with the cursors' instances made
   without GL.
2. **The overlay pass,** checked against the reference on both drivers.
3. **Cursors as overlays,** with DECSCUSR, DECSET 12, and the hollow block,
   and the interim cursor removed.
4. **Temporary blinking.**
5. **Damage.**
6. **Highlights.**
7. **The fixtures.**
8. **This Log** completed.

This first part records step 1.

## Problem

The overlay pass, the cursors, the highlights, and the damage planner all
need an overlay instance to make, hold, and read. LEXTER-D93 defines it as 48
bytes, a record followed by a position and flags, and LEXTER-D130 places its
manifest in Phase 4, the next of Lexter's binary formats to be declared.
Nothing held instances, and nothing made the block cursor's copy, which the
interim cursor of Phase 3 made in the grid itself by exchanging the cell's
slots there (LEXTER-D101).

## Design Decisions

The decisions are the architecture's and the plan's: LEXTER-D93, LEXTER-D105,
LEXTER-D130, and LEXTER-D146. The steward settled two more before this step
was built.

### LEXTER-DRAFT-overlay-list-log-D1 — The compositor builds one overlay list at each frame

**Status:** Proposed

**Context:** LEXTER-O84 asks who holds the overlay list and in what order it
is drawn. Cursors and highlights belong to panes, and change as their
screens do; chrome may add its own.

**Decision:** The compositor builds one list at each frame from the
instances each pane reports after its flush: the panes in workspace order,
then chrome, with the focused pane's cursor last, so that it is drawn over
any neighbour. This step builds the list and the functions that make
instances; the panes report theirs from step 3.

**Alternatives:**
- Each pane keeps a list of its own, updated as its cursor or highlight
  changes, and the compositor joins them in the same order. Not chosen: each
  pane would have to keep its list in step with its screen, where instances
  made afresh at each frame never go stale, and are few and cheap to make.

### LEXTER-DRAFT-overlay-list-log-D2 — The list holds 48-byte instances, as LEXTER-D93 lays them out

**Status:** Proposed

**Context:** LEXTER-D93 makes an instance a record, then its placement, 48
bytes. Lexter's record helpers, the cursor's exchange, the checksum's
normaliser, and the shader's reference among them, address a record by an
array and an index, at 32 bytes a record.

**Decision:** An overlay array holds 48-byte instances, uploaded as one
buffer. The placement, words 8–11, is a manifest of its own, read and
written at the instance's offset; the record is copied in and out whole,
and code that takes a record array and an index reads an instance's record
through a copy of it.

**Alternatives:**
- A record array beside an array of 16-byte placements, uploaded as two
  buffers. Not chosen: every record helper would serve unchanged, but the
  instance would not be the 48-byte structure the architecture declares.

Choices made while building:

- **The placement's manifest.** `overlay-placement` declares x and y as
  signed 16-bit fields, the flags as a masque of the unit, an enumeration of
  `:cells` and `:pixels`, and draws-background, with the thirty reserved
  bits as constant digits, and words 10 and 11 as constant zero words, so
  that a full read checks them.
- **A new package,** `lexter/overlays`, in `src/overlays.lisp`, beside the
  surfaces, holds the list and the functions that make instances. It needs
  no GL.
- **The list** is an overlay array and a count. Adding an instance grows the
  array by doubling when it is full, and zeroes the new instance, so that a
  list cleared for a new frame keeps nothing of the last.
- **The block cursor's copy** exchanges the background slot with the topmost
  layer's ink slot of a copy of the cell, past any mask, as the interim
  cursor did in the grid; a cell with no layers takes slot 1 as its
  background if its own was 0, and slot 0 otherwise, which the interim
  cursor did not do (LEXTER-D93). A record of a format other than plain
  counts as having no layers.
- **The cells a cursor covers** are both halves of a double-width character,
  whichever half the cursor is on, and otherwise its cell alone. A character
  on a double-size line, which LEXTER-D93 covers with four instances, waits
  for DEC double-size lines, which no writer sets yet (LEXTER-D114).
- **Glyph cursors** are plain cells of one layer, the cursor glyph, in a
  swatch and ink slot the caller gives, drawing no background, in the
  palette slot of the cell beneath unless another is given. Which swatch the
  cursors take is LEXTER-O86, settled with step 3. `cursor-glyph` gives the
  atlas positions of the four cursor glyphs, 1–4 (LEXTER-D89).

## Implementation

- **`src/manifests.lisp`:**
  - `+overlay-bytes+`, the enumeration `overlay-unit`, and the manifest
    `src/manifests.lisp:overlay-placement@aab0e8a`;
  - overlay arrays: `make-overlay-array`, `overlay-array-count`, the macros
    `write-overlay-placement` and `read-overlay-placement`,
    `copy-record-to-overlay`, and `src/manifests.lisp:overlay-record@aab0e8a`,
    which copies an instance's record out;
  - `src/manifests.lisp:overlay-invariant-violations@aab0e8a`, the
    invariants of the record and of the placement.
- **`src/overlays.lisp`**, new:
  - the list: `make-overlay-list`, `clear-overlay-list`, and
    `src/overlays.lisp:add-record-overlay@aab0e8a`, which places a record in
    cells or pixels, with or without its background;
  - the cursors: `cursor-cells`,
    `src/overlays.lisp:exchange-for-cursor@aab0e8a`,
    `src/overlays.lisp:add-block-cursor@aab0e8a`, `cursor-glyph`, and
    `src/overlays.lisp:add-glyph-cursor@aab0e8a`.
- **`src/packages.lisp`** defines `lexter/overlays` and exports the overlay
  arrays from `lexter/manifests`; **`lexter.asd`** loads the new file after
  the surfaces.

### Tests

A new suite, `overlays`, in `tests/test-overlays.lisp`, has 8 tests, with a
fixture, `tests/helpers.lisp:with-clean-overlays@aab0e8a`, that binds a fresh
atlas, grid, and list:

- the architecture's worked record of a block cursor over the underlined g,
  byte for byte, which Phase 3's step 1 left for Phase 4;
- a block cursor over an empty cell, in either background;
- a block cursor that keeps a red underline's colour and the cell's blink;
- a cursor on either half of a double-width character, as two instances;
- an underline cursor, its glyph and palette slot, drawing no background;
- a signed position in pixels, and one beyond 16 bits refused;
- the list growing, keeping its order, and cleared to zeros;
- the invariants an instance breaks, of its record and its placement.

A cursor made to cover one cell only fails the test of double-width
characters, and an empty cell's rule made to give slot 1 always fails the
test of empty cells, so neither is vacuous.

## Verification

- **The suite.** `(asdf:test-system :lexter)` runs 698 checks: 690 pass and
  8 fail. The failures are those of the terminal-fixes plan's LEXTER-D72,
  LEXTER-D73, and LEXTER-D74, as before. The `overlays` suite passes, 34
  checks.
- **The fixtures.** Nothing is drawn differently yet.
  `tools/check-fixtures.lisp` matches every cell checksum, pixel checksum,
  and GPU store under Xvfb on the pinned llvmpipe and on the NVIDIA driver,
  and every cell checksum with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

## Files

Table: Files changed by step 1.

| File | Action | Description |
|---|---|---|
| `src/overlays.lisp` | **New** | The overlay list, and the cursors' instances |
| `tests/test-overlays.lisp` | **New** | The `overlays` suite |
| `src/manifests.lisp` | Modified | The overlay placement's manifest, and overlay arrays |
| `src/packages.lisp` | Modified | The `lexter/overlays` package; the overlay arrays' exports |
| `lexter.asd` | Modified | The new source and test files |
| `tests/helpers.lisp` | Modified | The `overlays` suite and the `with-clean-overlays` fixture |

## Outstanding Work

- **The overlay pass.** Done in step 2 (the update below).
- **The panes' instances** and the compositor's list at each frame, with
  the cursors of step 3 (LEXTER-DRAFT-overlay-list-log-D1).
- **A hollow block over a double-width character** is two outlined cells,
  each with its own box, rather than one box over both. The steward does
  not count it a problem for now; the options are examined at the end of
  step 2 (2026-11-21).
- **Double-size lines'** four cursor instances, with DEC double-size lines.
- **Code references.** Done: the references above are pinned to `aab0e8a`,
  the commit that holds this step.

## Update 2026-11-21 — Step 2: the overlay pass

Step 2 draws the overlay list over the composed grid, in a second instanced
call of the grid's own program:
- **The placement.** Each instance is a record and its placement, read as
  three `uvec4` attributes. The vertex shader places it in cells, or in the
  font's pixels scaled as cells are (LEXTER-D146).
- **The fragment shader** is the grid's procedure of Drawing a Pixel. A
  pixel that no layer covers is discarded when the instance draws no
  background, so the grid shows through (LEXTER-D93).
- **Uploads.** The list is uploaded whole at every frame.
- **Checked.** The test rig's reference composes the list over the grid in
  list order, and agrees with the GPU at every pixel, on the NVIDIA driver
  and on llvmpipe (LEXTER-D130).

Nothing yet gives the renderer a list, so the screen draws as before; the
panes' cursors come in step 3.

### Problem

Step 1 made instances that nothing drew. The grid's program placed each
instance by its instance number and drew every pixel of a cell, so it could
neither place an instance anywhere nor leave a pixel to what lies beneath.

### Design Decisions

The decisions are the architecture's and the plan's: LEXTER-D93,
LEXTER-D105, LEXTER-D110, LEXTER-D130, and LEXTER-D146. The steward settled
LEXTER-O85, in two parts, before this step was built.

### LEXTER-DRAFT-overlay-list-log-D3 — The grid and the overlay list share one program

**Status:** Proposed

**Context:** LEXTER-O85 asks whether the grid and the overlay list share one
shader program. The overlay pass decodes records with the grid's procedure
of Drawing a Pixel (LEXTER-D93); it differs in where an instance is placed,
and in that it may leave uncovered pixels to what lies beneath.

**Decision:** One vertex shader and one fragment shader draw both. A uniform
says which draw it is: for the grid, a cell's place follows from its
instance number and every cell draws its background; for the overlay list,
the place and the flags come from a third `uvec4` attribute, the
instance's words 8–11.

**Alternatives:**
- Two programs, the grid's vertex shader kept as it is and the overlay
  pass given its own, both linking one fragment source built from a shared
  string. Not chosen: two programs to link and two sets of uniforms to keep
  in step, where one program puts both draws through the code the test
  rig's check covers.

### LEXTER-DRAFT-overlay-list-log-D4 — The overlay list is uploaded whole at every frame

**Status:** Proposed

**Context:** The compositor builds the overlay list afresh at each frame
(LEXTER-DRAFT-overlay-list-log-D1). A cursor is one or two instances of 48
bytes.

**Decision:** The renderer uploads the list's instances whole at every
frame that has any, in one buffer call. It is to be revisited if
highlights over long runs make it costly.

**Alternatives:**
- Upload only when the list changes, keeping a copy of what was uploaded.
  Not chosen: a comparison and a copy to save a buffer call of a few hundred
  bytes, and a copy that could go stale.

Choices made while building:

- **The placement in the shader.** x and y are sign-extended from the low
  and high halves of word 8. In cells, the instance's top left is its
  position times the cell's size on screen; in pixels, its position times
  the pixel scale, the cell's size on screen over its size in the atlas.
- **Covered.** The fragment shader notes whether the topmost covering
  layer's ink slot was taken; a record of another format covers nothing. In
  the grid every cell draws its background, so nothing in it is discarded.
- **No blending.** A pixel of an instance is written or discarded, never
  mixed, as the grid's are (LEXTER-D110).
- **The grid's uniform is set at every draw,** so that the grid is never
  drawn with the overlay flag left set.
- **The reference's second value.** `reference-pixel-slot` also says
  whether a layer covers the pixel, which the check needs to leave an
  uncovered pixel of an instance without background to what lies beneath.

### The pass, checked

`check-record-drawing` now draws an overlay list over its grid of records,
and its reference composes the list over the grid, instance by instance in
list order. The list holds:
- block cursors: the worked record over the underlined g, the two halves of
  the wide glyph, and a blinking cell, so that both blink phases differ;
- glyph cursors, drawing no background: the hollow block in palette slot 1,
  the underline over text, and the bar over an empty cell;
- an instance placed in the font's pixels with its background, across four
  cells, and one without, partly past the grid's left edge;
- a block, then an underline cursor over it, so that the order shows;
- an instance past the right and bottom edges.

Every pixel agrees at pixel scale 1, 12,288 pixels, and at scale 2, 49,152,
in both blink phases, on the NVIDIA driver and on llvmpipe. A reference
made to draw every instance's background, and a shader made never to
discard, are each caught at the cell where the underline cursor lies over
the block, so the comparison is not vacuous.

### Wide cursors, examined

The steward asked for the options for cursors over double-width characters
to be examined at the end of this step. An image of the cursors drawn by the
pass, at pixel scale 3 in Unifont, shows:
- **the block** over 一 as one block of two cells, as LEXTER-D93 intends;
- **the underline** as one line across both halves;
- **the hollow block** as two boxes side by side, which over 一 reads as 田;
- **the bar,** which is drawn in each cell a character covers, would stand
  in the middle of a wide character as well as at its left.

The options are set out for the steward in this update's Outstanding Work.

### Implementation

- **`src/shaders.lisp`:** `+cell-vert+` reads the placement at location 3
  and the uniform `u_overlay`; `+cell-frag+` discards an uncovered pixel of
  an instance that draws no background.
- **`src/renderer.lisp`:** a second vertex array of 48-byte instances,
  `%make-overlay-vao`; `render-frame` takes `:overlays` and draws them
  after the grid through `%draw-overlays`, which uploads the list whole.
- **`src/test-rig.lisp`:** `reference-pixel-slot` returns whether a layer
  covers the pixel; `%record-drawing-overlays` makes the list; and
  `check-record-drawing` composes it over the grid.

### Tests

The pass needs GL, so it is checked in the test rig rather than the suite,
as the grid's shader is (LEXTER-D130). The suite is unchanged.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 698 checks: 690 pass and
  the same 8 fail.
- **The pass,** checked as above on both drivers and at both scales.
- **The fixtures.** The grid's pixels are unchanged by the shared program:
  `tools/check-fixtures.lisp` matches every checksum and GPU store on the
  pinned llvmpipe and on the NVIDIA driver, and every cell checksum with no
  display.
- **The demo and the live terminal** run without error.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 2.

| File | Action | Description |
|---|---|---|
| `src/shaders.lisp` | Modified | The overlay's placement, and the discard of uncovered pixels |
| `src/renderer.lisp` | Modified | The overlay vertex array and the second draw |
| `src/test-rig.lisp` | Modified | The reference's covered pixels, and the overlays in the check |

### Outstanding Work

- **The panes' cursors** in the compositor's list, step 3.
- **Wide cursors,** with step 3. The options were to leave the hollow block
  as two boxes; to add a wide outlined block; and to draw the bar in the
  left half of a wide character only. The steward chose the last two
  (2026-11-21):
  - **A wide outlined block,** a generated glyph of two atlas columns,
    whose halves name its first and second columns as a font's wide glyph
    does (LEXTER-D126). LEXTER-D89 gives no generated positions for it, so
    it amends LEXTER-D89; positions 7, which is reserved, and 8, line style
    0 with no flags, which is never used, are proposed.
  - **The bar in the left half only,** at the character's leading edge, a
    rule of the cursor's code alone.
- **Code references.** The update's references name files and functions
  without a revision; they are pinned once it is committed.

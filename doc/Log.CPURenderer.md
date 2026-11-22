---
id:            LEXTER-DRAFT-cpu-renderer-log
title:         "The CPU Renderer (Phase 5): Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Phase 5, step 1: glyph pixels without GL (2026-11-21); step 2: one grid into an image (2026-11-21)"
relates-to:
  - LEXTER-0030
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0028
  - LEXTER-0029
decisions:
  - LEXTER-DRAFT-cpu-renderer-log-D1
  - LEXTER-DRAFT-cpu-renderer-log-D2
---

# The CPU Renderer (Phase 5): Development Log

This document chronicles Phase 5 of the cell-model revision
([LEXTER-0017](Plan.CellModelRevision.md)), the renderer on the CPU, as its
plan ([LEXTER-0030](Plan.CPURenderer.md)) lays it out: grids of records and
their overlay lists drawn into one image with no GL, exactly as the GPU
draws them (LEXTER-D111), every fixture checked against both renderers
(LEXTER-D112), and the font selector's path shown in a demo. The phase is
built in eight steps, and this document gains a dated update as each lands:

1. **Glyph pixels without GL.**
2. **One grid into an image.**
3. **Entries and images.**
4. **The rig,** the GPU checked against the CPU renderer.
5. **The fixtures,** drawn by both renderers.
6. **Speed.**
7. **The multi-font demo.**
8. **This Log** completed.

This first part records step 1.

## Problem

The CPU renderer draws each cell from the pixels of the glyphs its record
names, by atlas position (LEXTER-D189). The GPU reads them from the atlas's
texture, which only `upload-atlas` and `build-atlas` make, and which the
test rig's reference read by building the texture's image
(`src/test-rig.lisp:check-record-drawing@1937b57`). Nothing gave a glyph's
pixels by position without the texture, and nothing showed that such pixels
would be the ones the GPU samples.

## Design Decisions

The decisions are the plan's: LEXTER-D189 and LEXTER-D196. The steward
settled one more before this step was built.

### LEXTER-DRAFT-cpu-renderer-log-D1 — Glyph pixels are read from the packing, by position

**Status:** Proposed

**Context:** The GPU samples the atlas's texture, an image blitted from the
packing's pixel arrays, one for each atlas position
(`src/atlas.lisp:%atlas-texture-data@1937b57`). The CPU renderer could read
the same image, or the arrays it is made from. The image is about 14 MB for
Unifont, built for every atlas, and the font selector packs an atlas for
each font it shows (LEXTER-D189).

**Decision:** The CPU renderer reads a glyph's pixels from the packing by
atlas position, once per cell, and builds no image. A test compares, at
every pixel of every cell of the texture, the ink the GPU samples with the
ink read from the packing, so that the two are shown to agree rather than
assumed to.

**Alternatives:**
- Build the texture's image for every atlas and read it as the shader does.
  Not chosen: the source would be the GPU's by construction, at the cost of
  the image's memory and time for every atlas.

Choices made while building:

- **Where it lives.** `glyph-pixels` and `glyph-ink` are the atlas's
  functions, in `src/atlas.lisp`, beside the blit that makes the texture
  from the same arrays. The renderer of step 2 uses them.
- **What `glyph-pixels` gives.** The glyph's array, its stride, and the
  column at which the cell begins: a narrow glyph is its own array, one cell
  wide; a wide glyph is kept at its first position, two cells wide, and the
  position after it, which the right half of a double-width character names
  (LEXTER-D126), reads the same array from one cell along, as the texture
  holds it. A position with no glyph gives none.
- **Ink.** `glyph-ink` gives 1 for a value above 127, as the shader takes a
  value above one half, and 0 for a pixel beyond a short array, as the
  texture's blit leaves it.
- **The check** is `check-glyph-pixels`, in the test rig, as it reads the
  texture's image, an internal of the atlas. The suite runs it on the
  in-memory font, and the fixtures' tool on both of the fixtures' fonts, in
  any setting, before it checks their checksums.

## Implementation

- **`src/atlas.lisp`:** `src/atlas.lisp:glyph-pixels@eece202` and
  `src/atlas.lisp:glyph-ink@eece202`.
- **`src/test-rig.lisp`:** `src/test-rig.lisp:check-glyph-pixels@eece202`.
- **`tools/check-fixtures.lisp`:** each font's glyph pixels checked first.
- **`src/packages.lisp`:** the atlas's new exports.

### Tests

New in `atlas`, 3 tests:
- the packing giving the texture's ink at every pixel of every cell, in
  atlases of 16, 3, and 2 columns;
- the right half of a wide glyph read one cell along from its first
  position;
- a position with no glyph having no ink.

A `glyph-pixels` made to find no right half fails the first two, so they are
not vacuous.

## Verification

- **The suite.** `(asdf:test-system :lexter)` runs 262 tests and 810 checks:
  802 pass and 8 fail. The failures are the reproduction tests of the
  terminal-fixes plan's LEXTER-D72, LEXTER-D73, and LEXTER-D74, as before.
- **The fixtures' fonts.** The packing gives the texture's ink at all
  184,320 pixels of Terminus's atlas and all 13,860,864 of Unifont's, the
  latter in about a second with the font's loading.
- **The fixtures.** Nothing is drawn differently: `tools/check-fixtures.lisp`
  matches everything on the pinned llvmpipe and on the NVIDIA driver, and
  every cell checksum with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

## Files

Table: Files changed by step 1.

| File | Action | Description |
|---|---|---|
| `src/atlas.lisp` | Modified | Glyph pixels by atlas position, without GL |
| `src/test-rig.lisp` | Modified | The check of the packing against the texture |
| `tools/check-fixtures.lisp` | Modified | The fixtures' fonts' glyph pixels checked |
| `src/packages.lisp` | Modified | The atlas's new exports |
| `tests/test-atlas.lisp` | Modified | Glyph pixels without GL |

## Outstanding Work

- **The renderer** that draws from these pixels. Done in step 2 (the update
  below).
- **Code references.** Done: the references above are pinned to `eece202`,
  the commit that holds this step.

## Update 2026-11-21 — Step 2: one grid into an image

Step 2 builds the renderer. `render-grid` draws a grid of records, and its
overlay list over it, into an image laid out as the GPU's capture is, with
no GL. It decodes each cell's record once, unchecked, through the manifests.
Then each pixel follows the procedure of Drawing a Pixel, taking colours
from the swatch store and a palette store's bytes. The images it draws of
the test rig's grid of records and overlays equal the GPU's byte for byte.

### Problem

The test rig's reference followed Drawing a Pixel for one pixel at a time,
reading every field through its checked manifests at every pixel, and
composed the overlay list over the grid inside the check of the shader
(`src/test-rig.lisp:check-record-drawing@eece202`). It drew no image of its
own, and took palettes as an alist rather than as a palette store
(LEXTER-D195).

### Design Decisions

The decisions are the plan's: LEXTER-D191, LEXTER-D193, LEXTER-D194,
LEXTER-D195, and LEXTER-D196, with LEXTER-D130. The steward settled one more
before this step was built.

### LEXTER-DRAFT-cpu-renderer-log-D2 — Records are decoded by unchecked reads through the manifests

**Status:** Proposed

**Context:** The record's accessors read checked
(`src/manifests.lisp:record-glyph@eece202`), and LEXTER-D130 asks the paths
that draw to read unchecked; no path in Lisp drew from records, so Phase 3
left unchecked reads outstanding. The shader decodes the record's words by
hand, written from its tables and checked against the manifests.

**Decision:** Unchecked forms of the record's readers,
`read-plain-record*`, `read-record-common*`, and `read-glyph-word*`, are
added to the manifests, and the renderer decodes each cell through them,
once a cell, into a structure reused from cell to cell. The manifests stay
the only readers of the record's fields, and Phase 3's outstanding unchecked
reads are done.

**Alternatives:**
- Read the record's words and pick its fields with shifts and masks, as the
  shader does. Not chosen: a third copy of the record's layout, beside the
  manifests and the GLSL.

Choices made while building:

- **A package of its own,** `lexter/cpu-renderer`, in `src/cpu-renderer.lisp`,
  loaded after the swatches and before the GPU's renderer, and needing no
  GL.
- **The image** is `make-image`'s (H W 3) array of bytes, black when made
  (LEXTER-D193, LEXTER-D194).
- **The palette store** is `make-palette-store`'s bytes, slot 0 the default
  palette as on the GPU, with `set-palette-store-slot` to fill a slot
  (LEXTER-D195).
- **The decoded cell** holds the cell's flags and slots, its swatch's four
  palette indices, and for each glyph word in use whether it is a mask, its
  selector, its ink slot or operation and reach, and its glyph's pixels,
  stride, and offset from `glyph-pixels`. Decoding conses nothing for a
  record.
- **`pixel-slot`** is the reference's procedure on the decoded cell:
  coverage, each mask's operation and reach, the selectors, blink, the line
  size and magnified half, and the topmost covered layer's ink slot or the
  background slot, with whether a layer covers the pixel.
- **A pixel is worked out once** for each atlas pixel of a cell, and written
  to the square of image pixels its scale gives, clipped to the image.
- **`render-grid`** takes the grid, its atlas, the swatch store, and the
  palette store, with an overlay list, an origin, a scale, the blink phase,
  and spans of rows. Drawn by spans, the overlays are clipped to the rows of
  the spans. Step 3 builds the list of entries on it.

### Compared with the GPU

The test rig's grid of records and its overlay list, the ones the shader's
check draws, were drawn by the GPU and by `render-grid`, in both blink
phases and at pixel scales 1 and 2. The two images agreed at every byte, on
the NVIDIA driver and on llvmpipe, the first time they were compared. Step 4
makes this comparison the rig's check.

### Implementation

- **`src/manifests.lisp`:** `read-plain-record*`, `read-record-common*`, and
  `read-glyph-word*`.
- **`src/cpu-renderer.lisp`**, new: `make-image`, `make-palette-store`,
  `set-palette-store-slot`, the decoded `cell` and `decode-cell`,
  `pixel-slot`, `%draw-cell`, and `render-grid`.
- **`src/packages.lisp`** and **`lexter.asd`:** the new package and file.

### Tests

A new suite, `cpu-renderer`, in `tests/test-cpu-renderer.lisp`, has 12
tests, with a fixture, `with-clean-cpu-render`, that binds an atlas, a grid,
a swatch store with a swatch of four distinct colours, and a palette store:
- a record of zeros in the default background, and black beyond the grid;
- a glyph in its ink slot over its background slot;
- each mask operation, and a selector of 1;
- a mask reaching two layers and one reaching one;
- a blinking cell's topmost layer hidden in the off phase;
- a line size magnifying the glyphs, in both halves;
- a cell's palette slot, and slot 0 beyond the store;
- a format not drawn, in its background slot;
- a wide glyph's two halves;
- an origin and a scale, clipped to the image;
- overlays: a block cursor's copy, and a glyph cursor without background;
- spans of rows redrawing those rows alone, the rest of the image kept.

A renderer made to ignore the blink phase fails the test of blinking, and
one made to draw every overlay's background fails the test of overlays, so
they are not vacuous.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 274 tests and 897 checks:
  889 pass and the same 8 fail.
- **The comparison with the GPU,** as above, on both drivers, at both
  scales, in both phases.
- **The fixtures.** Nothing is drawn differently: `tools/check-fixtures.lisp`
  matches everything on the pinned llvmpipe and on the NVIDIA driver, and
  every cell checksum and glyph pixel with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 2.

| File | Action | Description |
|---|---|---|
| `src/cpu-renderer.lisp` | **New** | The renderer on the CPU |
| `tests/test-cpu-renderer.lisp` | **New** | The `cpu-renderer` suite |
| `src/manifests.lisp` | Modified | Unchecked readers for the paths that draw |
| `src/packages.lisp` | Modified | The `lexter/cpu-renderer` package; the readers' exports |
| `lexter.asd` | Modified | The new source and test files |
| `tests/helpers.lisp` | Modified | The `cpu-renderer` suite |

### Outstanding Work

- **Entries and images,** step 3.
- **The rig's check** made the comparison with the GPU, step 4.
- **Code references.** The update's references name files and functions
  without a revision; they are pinned once it is committed.

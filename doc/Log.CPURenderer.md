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
  session:     "Phase 5, step 1: glyph pixels without GL (2026-11-21); step 2: one grid into an image (2026-11-21); step 3: entries and images (2026-11-21); step 4: the rig (2026-11-21)"
relates-to:
  - LEXTER-0030
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0028
  - LEXTER-0029
decisions:
  - LEXTER-DRAFT-cpu-renderer-log-D1
  - LEXTER-DRAFT-cpu-renderer-log-D2
  - LEXTER-DRAFT-cpu-renderer-log-D3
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
  `src/manifests.lisp:read-glyph-word*@ef11133`.
- **`src/cpu-renderer.lisp`**, new: `make-image`,
  `src/cpu-renderer.lisp:make-palette-store@ef11133`,
  `set-palette-store-slot`, the decoded `cell` and
  `src/cpu-renderer.lisp:decode-cell@ef11133`,
  `src/cpu-renderer.lisp:pixel-slot@ef11133`, `%draw-cell`, and
  `src/cpu-renderer.lisp:render-grid@ef11133`.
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

- **Entries and images.** Done in step 3 (the update below).
- **The rig's check** made the comparison with the GPU. Done in step 4 (the
  update below).
- **Code references.** Done: the update's references are pinned to
  `ef11133`, the commit that holds it.

## Update 2026-11-21 — Step 3: entries and images

Step 3 builds the list of entries on `render-grid`, and a compositor's frame
drawn with no GL.
- **Entries.** `render-entries` draws a list of entries into one image, each
  with its own grid, overlays, atlas, origin, scale, and spans
  (LEXTER-D190).
- **A compositor's frame.** `compositor-render-cpu` composes a compositor's
  workspace and draws it, as `compositor-capture` does on the GPU, with a
  palette store built from its panes, afresh by default, or kept from frame
  to frame when the caller asks.

Drawn by both renderers, every fixture, in both fonts, gives the same image,
and the CPU renderer's checksums are the literals authored on llvmpipe.

### Problem

`render-grid` drew one grid at an origin and scale into an image it was
given. Nothing drew several grids, each with its own atlas, as the font
selector will, and nothing drew a compositor's composed frame on the CPU,
which the fixtures need, without a palette store, which only the GPU held.

### Design Decisions

The decisions are the plan's: LEXTER-D190, LEXTER-D193, LEXTER-D194, and
LEXTER-D195. The steward settled one more before this step was built.

### LEXTER-DRAFT-cpu-renderer-log-D3 — A compositor's palette store is built afresh, or kept when the caller asks

**Status:** Proposed

**Context:** The CPU renderer takes a palette store's bytes (LEXTER-D195).
The plan's Tensions and Risks assumed the compositor would keep such bytes
as it uploads palettes to the GPU. The palettes themselves already live in
Lisp: slot 0 is the default palette, and each pane reports its palette and
the slot it draws in, as `compositor-palettes` gives them for the cell
checksum.

**Decision:** `compositor-palette-store` gives a palette store's bytes: slot
0 the default palette, and each pane's palette in its slot, in a store as
large as the compositor's allocator hands out. A flag decides how:
- **By default** the store is built afresh from `compositor-palettes` for
  each frame drawn on the CPU, as the tests draw them, so nothing is kept.
- **With the flag,** `:cache-palettes` to `compositor-render-cpu`, the
  compositor keeps one store, and copies a pane's palette into it only when
  its slot holds another owner's palette or an older generation. The rule is
  the one that decides the GPU's uploads, now one function,
  `record-palette-slot`, which both use. A caller drawing many frames, as
  the font selector will, then builds nothing and makes no garbage when
  nothing changes.

A caller of `render-entries` passes a palette store of its own, which it
keeps as long as it likes. The plan assumed a copy kept beside the GPU's,
written at its uploads; the kept store is instead brought up to date when a
frame is drawn, by the panes' generations.

**Alternatives:**
- A store built afresh for every frame, always, as the first version of this
  step built it. Not chosen: a selector redrawing as it scrolls would build
  about 128 KB of store, and its garbage, for every frame.
- A copy kept as palettes are uploaded to the GPU, as the plan assumed. Not
  chosen: the copy would be written in the GPU's path, which a compositor
  without a window never runs.

Choices made while building:

- **An entry** is a structure made by `make-entry`, from a grid and its
  atlas, with the overlays, origin, scale, and spans as keywords; its spans
  may be set again between frames.
- **The image's size.** `render-entries` draws into the image it is given,
  or into a fresh black one of a width and height, by default just large
  enough for every entry.
- **The kept store's records** are two vectors in the compositor, each
  slot's owner and generation as last copied, made with the store, and made
  again if the allocator's slot count changes.
- **The compositor's frame** is one entry: the display grid and its overlay
  list, the compositor's atlas, at its pixel scale, in an image of the
  window's size. It composes first, with the cursor at rest, as capture
  does, and draws in the blink's on phase unless told otherwise.
- **A terminal's frame.** `terminal-render-cpu` draws a standalone
  terminal's, with or without a window.

### Compared with the GPU

Each of the nine fixtures, in Terminus and in Unifont, was replayed in a
hidden window, captured by the GPU, and drawn by `terminal-render-cpu`. All
eighteen pairs of images were equal, on the NVIDIA driver and on llvmpipe,
and the CPU renderer's checksums equal the literals in
`tools/check-fixtures.lisp`, which were authored on llvmpipe, so they carry
over as LEXTER-D112 expects. Step 5 makes this the fixtures' check.

### Implementation

- **`src/cpu-renderer.lisp`:** `entry`, `make-entry`, `entry-right`,
  `entry-bottom`, and `src/cpu-renderer.lisp:render-entries@11babdc`.
- **`src/panes/compositor.lisp`:**
  `src/panes/compositor.lisp:compositor-palette-store@11babdc`, built
  afresh or kept, the kept store and its records, and
  `src/panes/compositor.lisp:compositor-render-cpu@11babdc`.
- **`src/swatches.lisp`:** `src/swatches.lisp:record-palette-slot@11babdc`,
  the rule by which a palette is copied into a slot, and
  **`src/renderer.lisp`:** `upload-palette` made to use it.
- **`src/unix-term.lisp`:** `src/unix-term.lisp:terminal-render-cpu@11babdc`.
- **`src/packages.lisp`**, **`src/panes/packages.lisp`**, and
  **`src/packages-unix-term.lisp`:** the new exports.

### Tests

New in `cpu-renderer`, 7 tests:
- entries drawn in list order, the later over the earlier;
- two entries of different cell sizes, each with its own atlas, origin, and
  scale, in an image just large enough for them;
- an entry's spans redrawing its rows alone;
- a terminal without a window drawn on the CPU, its text in a colour the
  host changed by OSC 4, and its cursor over it;
- a compositor's palette store holding its panes' palettes;
- the store built afresh by default;
- a kept store, drawing the same frame, copying an unchanged palette no
  more, and copying one the host changed by OSC 4.

Entries drawn in reverse order fail the first; a palette store left without
the panes' palettes fails the tests of a terminal's frame and of the store;
and a rule that always copies, or never does, fails the test of the kept
store, so they are not vacuous.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 281 tests and 927 checks:
  919 pass and the same 8 fail.
- **The fixtures, by both renderers,** as above, on both drivers.
- **The fixtures' tool.** Nothing is drawn differently:
  `tools/check-fixtures.lisp` matches everything on the pinned llvmpipe and
  on the NVIDIA driver, the GPU's palette store, now uploaded through
  `record-palette-slot`, among its checks, and every cell checksum and glyph
  pixel with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 3.

| File | Action | Description |
|---|---|---|
| `src/cpu-renderer.lisp` | Modified | Entries, and drawing a list of them |
| `src/panes/compositor.lisp` | Modified | The palette store built afresh or kept, and a frame drawn on the CPU |
| `src/swatches.lisp` | Modified | The rule by which a palette is copied into a slot |
| `src/renderer.lisp` | Modified | The GPU's uploads decided by that rule |
| `src/unix-term.lisp` | Modified | A terminal's frame drawn on the CPU |
| `src/packages.lisp` | Modified | The entries' exports |
| `src/panes/packages.lisp` | Modified | The compositor's new exports |
| `src/packages-unix-term.lisp` | Modified | The terminal's new export |
| `tests/test-cpu-renderer.lisp` | Modified | Entries, and a compositor's frame |

### Outstanding Work

- **The rig,** step 4, and **the fixtures' tool,** step 5, drawing with both
  renderers. The rig: done in step 4 (the update below).
- **Code references.** Done: the update's references are pinned to
  `11babdc`, the commit that holds it.

## Update 2026-11-21 — Step 4: the rig

Step 4 makes the CPU renderer the test rig's check of the GPU.
`check-record-drawing` draws its grid of records and overlays on the GPU
and with the CPU renderer, in both blink phases, and requires the two images
to be equal. The slow reference it compared against until now,
`reference-pixel-slot`, is removed, so that Lexter has one Lisp
implementation of Drawing a Pixel (LEXTER-D191).

### Problem

Since Phase 3 the rig checked the shader against `reference-pixel-slot`,
which read every field of a record through its checked manifests at every
pixel, and composed the overlay list over the grid within the check
(`src/test-rig.lisp:check-record-drawing@11babdc`). From step 2 the CPU
renderer follows the same procedure, so the reference had become a second
Lisp implementation of it.

### Design Decisions

The decision is the plan's: LEXTER-D191. The plan settles this step, and
the steward settled nothing more before it was built.

Choices made while building:

- **The comparison** is of whole images: the GPU's capture and
  `render-grid`'s image of the same grid, atlas, swatch store, overlays,
  scale, and blink phase, with the custom palette in slot 1 of both the
  GPU's store and the CPU renderer's.
- **A difference** is reported at its first pixel: its column and row, the
  cell it lies in, the blink phase, and the colour each renderer draws.
- **What remains of the reference** is the grid of records and the overlay
  list it drew, which the check keeps; the section of the rig is renamed
  for what it now compares.
- **A structural test** holds that the reference is gone and the renderer's
  procedure is the one.

### Implementation

- **`src/test-rig.lisp`:** `check-record-drawing` compares the two images,
  through `%first-difference`; `reference-pixel-slot` and its export are
  removed.
- **`tests/test-structure.lisp`:** one Lisp implementation of Drawing a
  Pixel.

### Tests

New in `structure`, 1 test: the reference gone, and the CPU renderer's
`pixel-slot` its procedure. A CPU renderer made to ignore the blink phase
fails the rig's check at the blinking cell, in the off phase, with its
pixel, cell, and colours named.

### Verification

- **The rig.** `check-record-drawing` finds the images equal at all 12,288
  pixels at pixel scale 1 and 49,152 at scale 2, in both blink phases, on
  the NVIDIA driver and on llvmpipe.
- **The suite.** `(asdf:test-system :lexter)` runs 282 tests and 929 checks:
  921 pass and the same 8 fail.
- **The fixtures' tool.** `tools/check-fixtures.lisp` matches everything on
  the pinned llvmpipe and on the NVIDIA driver, and every cell checksum and
  glyph pixel with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 4.

| File | Action | Description |
|---|---|---|
| `src/test-rig.lisp` | Modified | The GPU checked against the CPU renderer; the reference removed |
| `tests/test-structure.lisp` | Modified | One Lisp implementation of Drawing a Pixel |

### Outstanding Work

- **The fixtures** drawn by both renderers, step 5.
- **Code references.** The update's references name files and functions
  without a revision; they are pinned once it is committed.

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
  session:     "Phase 5, step 1: glyph pixels without GL (2026-11-21); step 2: one grid into an image (2026-11-21); step 3: entries and images (2026-11-21); step 4: the rig (2026-11-21); step 5: the fixtures (2026-11-21); step 6: speed (2026-11-23)"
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
  - LEXTER-DRAFT-cpu-renderer-log-D4
  - LEXTER-DRAFT-cpu-renderer-log-D5
  - LEXTER-DRAFT-cpu-renderer-log-D6
  - LEXTER-DRAFT-cpu-renderer-log-D7
  - LEXTER-DRAFT-cpu-renderer-log-D8
  - LEXTER-DRAFT-cpu-renderer-log-D9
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
  renderers. Done in steps 4 and 5 (the updates below).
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

- **`src/test-rig.lisp`:** `src/test-rig.lisp:check-record-drawing@2d3b7fe`
  compares the two images, through
  `src/test-rig.lisp:%first-difference@2d3b7fe`; `reference-pixel-slot`
  and its export are removed.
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

- **The fixtures** drawn by both renderers. Done in step 5 (the update
  below).
- **Code references.** Done: the update's references are pinned to
  `2d3b7fe`, the commit that holds it.

## Update 2026-11-21 — Step 5: the fixtures

Step 5 checks every fixture's pixels against the CPU renderer, in every
setting, and against both renderers where there is a display (LEXTER-D112).
- **With no display,** the fixtures' tool replays each fixture in a
  terminal with no window, and checks its cell checksum and now the CPU
  renderer's pixel checksum, so a machine with no GPU checks pixels.
- **With a display,** it replays each again in a hidden window, draws it on
  the GPU and with the CPU renderer, and requires the two images to be equal
  and to match the literal.
- **When they do not,** the images and the first cell in which they differ
  go to a function (LEXTER-D197). The tool provides one, which writes them
  as PNG files.

Every literal authored on llvmpipe is reproduced by the CPU renderer, so
none is re-authored.

### Problem

The tool checked pixel checksums only where there was a display, on the GPU
alone, and reported a mismatch as two checksums. LEXTER-D112 has every
fixture drawn by both renderers, and the images compared, with the first
cell in which they differ reported; LEXTER-D197 hands a disagreement to a
function.

### Design Decisions

The decisions are the plan's: LEXTER-D112 and LEXTER-D197. The steward
settled three more before this step was built.

### LEXTER-DRAFT-cpu-renderer-log-D4 — The disagreement function is bound to a variable, or chosen by a flag

**Status:** Proposed

**Context:** The tool is run as a script, `sbcl --load
tools/check-fixtures.lisp`, and LEXTER-D197 lets its caller give a function
that receives a disagreement.

**Decision:** The function is the one bound to
`cl-user::*fixture-disagreement-function*` before the tool is loaded, or
the provided writer when the tool is run with `--write-pngs DIR`; the flag
wins. Without either, the tool reports the difference in its error alone.

**Alternatives:**
- The variable only, the writer named by a value such as `:png`. Not
  chosen: the common case would need a form evaluated before loading.
- A flag only. Not chosen: a function of the caller's own would mean
  editing the tool.

### LEXTER-DRAFT-cpu-renderer-log-D5 — The provided writer uses zpng

**Status:** Proposed

**Context:** The provided function writes images as PNG files. Lexter
depends on no image library; `zpng`, `opticl`, and `pngload` are all in the
local Quicklisp.

**Decision:** The writer uses `zpng`, a small pure-Lisp PNG writer, which
the tool loads only when it writes a PNG, never Lexter.

**Alternatives:**
- `opticl`, which reads and writes many formats. Not chosen: far larger
  than writing RGB images needs.

### LEXTER-DRAFT-cpu-renderer-log-D6 — A missed literal hands over the images there are

**Status:** Proposed

**Context:** LEXTER-D197 speaks of renderers that disagree. When they agree
with each other but not with a literal, or there is no display and the CPU
renderer misses its literal, there is no second image to compare.

**Decision:** The tool calls the same function with the images it has, the
other as NIL, and no cell, so that the image can be saved and looked at,
and then signals its error. The provided writer writes whichever images it
is given.

**Alternatives:**
- Call the function only when two renderers disagree. Not chosen: a missed
  literal is the case in which an image is most wanted.

Choices made while building:

- **The order of the checks.** The pass with no window, which checks the
  cell checksums and the CPU renderer's pixels, runs first in every setting;
  a fault of the CPU renderer is found there, before any window opens, with
  its image alone. The windowed pass then finds a disagreement of the GPU,
  with both images.
- **The windowed pass** draws each fixture on the GPU, takes its cell
  checksum, then draws it with the CPU renderer from the same composed
  state, and compares the images whole, with the rig's `first-difference`,
  now exported; the cell is the difference's pixel over the cell's size at
  the configuration's scale.
- **A disagreement's label** names the font and the fixture, as
  `terminus-18n-colours`, and the writer's files are that label with
  `-gpu.png` or `-cpu.png`.
- **The tool's package** uses `lexter/unix-term` as well as `lexter/test`,
  for `terminal-render-cpu`.

### Faults injected

- **A CPU renderer that draws no glyphs** fails the first fixture in the
  pass with no window, in either setting. With `--write-pngs`, the CPU
  renderer's image is written, and the tool says it has no second image to
  compare. A function bound to the variable is given the label, no GPU
  image, the CPU renderer's image, and no cell.
- **A GPU capture with one pixel changed,** at column 25 and row 20, passes
  the pass with no window and fails the windowed pass. Both images are
  written as valid RGB PNG files of 400 by 144 pixels. The tool names cell
  2,1, the cell of that pixel in Terminus's cells of 10 by 18, and that the
  driver is not the pinned one.

### Implementation

- **`tools/check-fixtures.lisp`:**
  `tools/check-fixtures.lisp:check-cells@ced3b60` checks the CPU renderer's
  pixel checksums; `tools/check-fixtures.lisp:check-pixels@ced3b60` draws with
  both renderers and compares them;
  `tools/check-fixtures.lisp:disagree@ced3b60`, `disagreement-function`,
  `tools/check-fixtures.lisp:png-writer@ced3b60`, and
  `tools/check-fixtures.lisp:write-png@ced3b60`; the header describes the
  checks and the option.
- **`src/test-rig.lisp`:** `src/test-rig.lisp:first-difference@ced3b60`
  exported.

### Tests

The suite is unchanged; the tool is checked by the faults above. In every
setting it replays the nine fixtures in two fonts and two orders, 36
replays, each checked by its cell checksum and the CPU renderer's pixel
checksum; with a display it replays the 36 again, each drawn by both
renderers.

### Verification

- **The fixtures.** `tools/check-fixtures.lisp` matches every checksum, on
  both renderers, and the GPU's stores, under Xvfb on the pinned llvmpipe
  and on the NVIDIA driver; with no display, every cell checksum and every
  pixel checksum drawn by the CPU renderer.
- **The suite.** `(asdf:test-system :lexter)` runs 282 tests and 929 checks:
  921 pass and the same 8 fail.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 5.

| File | Action | Description |
|---|---|---|
| `tools/check-fixtures.lisp` | Modified | Every fixture drawn by both renderers; disagreements handed to a function |
| `src/test-rig.lisp` | Modified | `first-difference` exported |

### Outstanding Work

- **Speed.** Done in step 6 (the update below).
- **Code references.** Done: the update's references are pinned to
  `ced3b60`, the commit that holds it.

## Update 2026-11-23 — Step 6: speed

Step 6 measures the CPU renderer and takes it through one pass of
reasonable care (LEXTER-D196). The drawing of a grid is about three times
as fast, and the images are unchanged: equal to the GPU's in the rig on
both drivers, and to every fixture's literal. Drawing allocates nothing for
each cell, pixel, or overlay instance, and a compositor's frame may now be
drawn into an image the caller keeps, so that frame after frame allocates
nothing. A tool prints the measurements, and a test holds the allocation.

### Problem

As step 2 wrote it, the renderer called `pixel-slot` once for each pixel of
the font, and `glyph-ink` within it once for each layer, as full calls, on
arithmetic SBCL could not prove to stay within fixnums. Drawing took 54 to
84 nanoseconds a font pixel
(`src/cpu-renderer.lisp:%draw-cell@ced3b60`). `render-grid` already
allocated nothing a frame, but a compositor's frame allocated its image
every time, up to 26 MB for a grid of 200 by 60 at scale 2
(`src/panes/compositor.lisp:compositor-render-cpu@ced3b60`). LEXTER-D196
has the renderer written with typed arrays, records decoded once a cell,
and inner loops that do not allocate, and its time measured and recorded.

### Design Decisions

The decision is the plan's: LEXTER-D196. The steward settled three more
before this step was built.

### LEXTER-DRAFT-cpu-renderer-log-D7 — One pass of reasonable care, with no target

**Status:** Proposed

**Context:** LEXTER-D196 asks for reasonable care and sets no number;
`render-grid` already allocated nothing, at about 55 nanoseconds a font
pixel.

**Decision:** One pass: declarations of speed in the drawing functions;
`pixel-slot` and `glyph-ink` inlined into `%draw-cell`; the work of a cell
done once a cell rather than once a pixel; a cell with no layers filled as
one rectangle. It is measured before and after, and stops there, with no
target; the images must stay the same.

**Alternatives:**
- Measure and record only. Not chosen: the per-pixel calls were cheap to
  remove.
- A target, such as 80 by 24 at scale 1 in under 5 ms. Not chosen: it
  would set the work by a number no use of the renderer yet asks for.

### LEXTER-DRAFT-cpu-renderer-log-D8 — A compositor's frame may be drawn into a given image

**Status:** Proposed

**Context:** `compositor-render-cpu` and `terminal-render-cpu` made a fresh
image for every frame, 1 to 26 MB, which a caller drawing frame after
frame, as the font selector will, allocates again each time.

**Decision:** Both take `:image`, an image of the window's size, and draw
the frame into it; without it, they make a fresh image as before. An image
of another size is refused with an error.

**Alternatives:**
- Leave them as they are, and have such callers use `render-entries`. Not
  chosen: the compositor's frame is the one callers want, and building its
  entry is the compositor's business.

### LEXTER-DRAFT-cpu-renderer-log-D9 — The measurements are a tool's, and the allocation a test's

**Status:** Proposed

**Context:** Times depend on the machine and are no test's business, but
the plan has the numbers recorded, and "inner loops that do not allocate"
is a property a test can hold.

**Decision:** `tools/bench-cpu-renderer.lisp` prints the time and
allocation a frame for the plan's grids, at both scales, in the fixtures'
two fonts, and the numbers below are its. A test in `cpu-renderer` holds
that drawing allocates no more for a large grid with many overlay
instances than for one cell under one: a comparison of allocations, not a
timing.

**Alternatives:**
- The tool only, with no test. Not chosen: an allocation that crept into
  the loop would go unseen until someone measured.
- The numbers in this Log alone, the script kept out of the repository.
  Not chosen: they could not be taken again on another machine, or after a
  change.

Choices made while building:

- **Declarations.** `(optimize speed)` is declared in `pixel-slot`,
  `%draw-cell`, and their helpers alone, with SBCL's compiler notes muffled
  there; safety stays at its default, so the arrays' bounds are still
  checked. They are the first such declarations in the code base.
- **Inlining.** `pixel-slot` and `glyph-ink` are declared inline, and stay
  exported functions, as the tests call them. A fault injected into either
  by redefining it at run time no longer reaches `%draw-cell`; one must be
  compiled into the renderer.
- **Types.** `glyph-ink`'s arguments, and the cell's strides, offsets,
  count, and coverage, are given their narrow ranges, and the image's width
  24 bits, so that the index arithmetic of each pixel stays in fixnums;
  this took a quarter off the time the inlining left.
- **Once a cell.** `%draw-cell` finds the image's rows and columns in which
  the cell lies, within the clip and the image, once; finds the slot only
  for the font pixels whose squares lie there; and takes the colours of the
  swatch's four slots from the palette store once, into the cell's
  structure, which the renderer reuses from cell to cell.
- **A cell with no layers** is filled as one rectangle of its background,
  or skipped when it draws no background, as an overlay instance may.
- **The overlays' placements** are read as values rather than as a
  property list, and the record each instance is copied into is made once
  a call, not once a span.
- **A given image is not cleared.** It must be the window's size, and the
  grid draws every pixel of it, its background included. A clearing first
  written was removed, as nothing could observe it.
- **Where the pass stopped.** After it, the profile puts nearly all the time
  in `%draw-cell`'s own code, with generic arithmetic left only in the
  decoding of each cell.

### Measurements

`tools/bench-cpu-renderer.lisp`, on an AMD Ryzen 9 3900X with SBCL 2.3.4,
before the pass (the same tool run at `ced3b60`) and after it: the least
time of three runs of 20 frames of `render-grid`, and that time over the
font's pixels drawn. A font pixel is the procedure's unit, whatever the
scale; at scale 2 each is four image pixels.

Table: Time a frame of `render-grid`, before and after the pass.

| Font | Grid | Scale | Before | After | Before, a font pixel | After, a font pixel |
|---|---|---|---|---|---|---|
| Terminus, 10 × 18 | 80 × 24 | 1 | 18.8 ms | 5.4 ms | 54.4 ns | 15.6 ns |
| Terminus, 10 × 18 | 80 × 24 | 2 | 26.4 ms | 9.4 ms | 76.4 ns | 27.2 ns |
| Terminus, 10 × 18 | 200 × 60 | 1 | 119.4 ms | 35.4 ms | 55.3 ns | 16.4 ns |
| Terminus, 10 × 18 | 200 × 60 | 2 | 172.6 ms | 65.6 ms | 79.9 ns | 30.4 ns |
| Unifont, 8 × 16 | 80 × 24 | 1 | 13.6 ms | 4.0 ms | 55.3 ns | 16.3 ns |
| Unifont, 8 × 16 | 80 × 24 | 2 | 19.2 ms | 6.8 ms | 78.1 ns | 27.7 ns |
| Unifont, 8 × 16 | 200 × 60 | 1 | 85.2 ms | 27.2 ms | 55.5 ns | 17.7 ns |
| Unifont, 8 × 16 | 200 × 60 | 2 | 129.6 ms | 46.0 ms | 84.4 ns | 29.9 ns |

- **The compositor's frame,** composing included, takes up to about 4 ms
  more than `render-grid`, before and after, within the clock's noise for
  the small grids.
- **Allocation.** `render-grid` allocated nothing measurable a frame before
  and after. Drawn into a given image, with its palette store kept, a
  compositor's frame allocates nothing measurable either. Drawn as by
  default, it allocates its image and palette store: 0.87 to 26 MB a frame,
  as before.
- **For the font selector,** a sample of 40 by 4 cells of Unifont, about
  20,000 font pixels, takes about a third of a millisecond.

### Faults injected

The test of allocation fails for each of these:
- **The placements read as a property list,** as before the pass: 3,033
  bytes a frame for the large scene, against 653 for the small.
- **A fresh cell structure for each cell:** 50,216 bytes a frame.

The test of a given image fails when `compositor-render-cpu` does not pass
the image on, and when it does not check the image's size.

### Implementation

- **`src/cpu-renderer.lisp`:** `pixel-slot` inline, with narrowed types;
  `%cell-colours`, the swatch's colours once a cell; `%draw-cell` drawing
  only the cell's pixels in view, through an inlined `fill-rect`, and a
  cell with no layers as one rectangle; `render-grid` reading placements as
  values; the cell's `colours` slot.
- **`src/atlas.lisp`:** `glyph-ink` inline, its arguments 16 bits.
- **`src/panes/compositor.lisp`:** `compositor-render-cpu` takes `:image`.
- **`src/unix-term.lisp`:** `terminal-render-cpu` takes `:image`.
- **`tools/bench-cpu-renderer.lisp`:** the measurements.

### Tests

New in `cpu-renderer`, 2 tests:
- a terminal's frame drawn into an image it is given, the frame a fresh
  image has, and an image of another size refused;
- drawing allocating nothing for each cell, pixel, or overlay instance.

### Verification

- **The rig.** `check-record-drawing` finds the images equal at all 12,288
  pixels at pixel scale 1 and 49,152 at scale 2, in both blink phases, on
  the NVIDIA driver and on llvmpipe.
- **The fixtures.** `tools/check-fixtures.lisp` matches every checksum, on
  both renderers, and the GPU's stores, under Xvfb on the pinned llvmpipe
  and on the NVIDIA driver; with no display, every cell checksum and every
  pixel checksum drawn by the CPU renderer.
- **The suite.** `(asdf:test-system :lexter)` runs 284 tests and 933 checks:
  925 pass and the same 8 fail.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 6.

| File | Action | Description |
|---|---|---|
| `src/cpu-renderer.lisp` | Modified | The per-pixel path inlined and typed; the work of a cell done once |
| `src/atlas.lisp` | Modified | `glyph-ink` inline, its arguments typed |
| `src/panes/compositor.lisp` | Modified | `compositor-render-cpu` takes `:image` |
| `src/unix-term.lisp` | Modified | `terminal-render-cpu` takes `:image` |
| `tests/test-cpu-renderer.lisp` | Modified | A given image; allocation |
| `tools/bench-cpu-renderer.lisp` | Added | Time and allocation a frame |

### Outstanding Work

- **The multi-font demo,** step 7.
- **Speed enough to stand in for the GPU,** LEXTER-O91, left for later by
  LEXTER-D196, likely through generated kernels.
- **Code references.** The update's references name files and functions
  without a revision; they are pinned once it is committed.

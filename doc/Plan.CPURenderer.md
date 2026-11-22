---
id:            LEXTER-DRAFT-cpu-renderer
title:         "The CPU Renderer (Phase 5): Development Plan"
genre:         Plan
scope:         project
project:       Lexter
language:      en
status:        Accepted
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-21
provenance:
  assistant:   opencode
  session:     "Phase 5 plan: the CPU renderer, and the font selector's path (2026-11-21)"
relates-to:
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0027
  - LEXTER-0028
  - LEXTER-DRAFT-dense-cell-model
  - LEXTER-0010
decisions:
  - LEXTER-DRAFT-cpu-renderer-D1
  - LEXTER-DRAFT-cpu-renderer-D2
  - LEXTER-DRAFT-cpu-renderer-D3
  - LEXTER-DRAFT-cpu-renderer-D4
  - LEXTER-DRAFT-cpu-renderer-D5
  - LEXTER-DRAFT-cpu-renderer-D6
  - LEXTER-DRAFT-cpu-renderer-D7
  - LEXTER-DRAFT-cpu-renderer-D8
  - LEXTER-DRAFT-cpu-renderer-D9
open-questions:
  - LEXTER-DRAFT-cpu-renderer-O1
  - LEXTER-DRAFT-cpu-renderer-O2
cites:
  - title:    "Session transcript ses_2263-Lexter9"
    locator:  "session-ses_2263-Lexter9.md, lines 1325-1437 (a font selector rendered on the CPU, bypassing the atlas and shaders)"
    external: true
  - title:    "foot.ini(5)"
    locator:  "codeberg.org/dnkl/foot, doc/foot.ini.5.scd: the workers option, threads that render the visible rows"
    external: true
  - title:    "WezTerm front_end"
    locator:  "wezterm.org/config/lua/config/front_end.html: the Software front end, CPU-based rasterization"
    external: true
---

# The CPU Renderer (Phase 5): Development Plan

This document plans Phase 5 of the cell-model revision
([LEXTER-0017](Plan.CellModelRevision.md)): the renderer on the CPU of
LEXTER-D111, which draws grids of records and their overlay lists as the GPU
draws them, and the comparison of the two renderers on every fixture of
LEXTER-D112. It assumes the record of the cell-model architecture
([LEXTER-0016](Arch.CellModel.md)) as Phase 3 built it
([LEXTER-DRAFT-dense-cell-model](Log.DenseCellModel.md)), and the overlay
list of Phase 4 ([LEXTER-0028](Log.OverlayList.md)). It is shaped so that
the font selector, which shows many fonts at once, each at its own cell size,
in a window of its own, can be built on it without changing it.

## Problem

Drawing has one implementation, on the GPU, and it needs a GL context:

- **Pixels need a display.** A fixture's pixel checksum is taken in the test
  rig's hidden window, so a machine with no display checks only the cell
  checksums (LEXTER-D108). Pixels on any machine wait for a renderer that
  needs no GL (LEXTER-D112).
- **The shader has one counterpart, and it is slow.** The test rig's
  `reference-pixel-slot` follows Drawing a Pixel in Lisp, reading every
  field through its manifests at every pixel
  (`src/test-rig.lisp:reference-pixel-slot@1937b57`). It checks the shader
  pixel by pixel on a grid of 16 by 3 cells, and was written as the seed of
  this renderer, but draws no image of its own.
- **One atlas, one cell size.** The main renderer draws one grid in one
  atlas at one pixel scale. The font selector an earlier session proposed
  shows many fonts side by side, each at its own cell size, which the main
  renderer cannot draw (*Session transcript ses_2263-Lexter9*).

## Goals

- Draw, with no GL, a list of entries into one RGB image: each a grid of
  records with its overlay list, its own atlas, its origin, and its own
  pixel scale.
- For a grid and its overlays, draw exactly the GPU's pixels.
- Check every fixture's pixel checksum against the CPU renderer on any
  machine, and against both renderers where there is a GPU (LEXTER-D112),
  without re-authoring the checksums.
- Keep one Lisp implementation of Drawing a Pixel, against which the rig
  checks the shader.
- Show, in a demo, the font selector's path: several fonts in one image,
  presented in a window.

## Settled Decisions

The decisions this phase builds are the cell-model plan's: LEXTER-D111 and
LEXTER-D112, with LEXTER-D82, LEXTER-D93, LEXTER-D109, LEXTER-D110, and
LEXTER-D130. The steward settled the records below on 2026-11-21, while this
plan was drawn up; an assistant cannot set them Accepted, so they are
Proposed until the plan is reviewed.

### LEXTER-DRAFT-cpu-renderer-D1 — Every entry's glyphs come from a packed atlas

**Status:** Accepted

**Context:** LEXTER-D111 lets an entry's glyphs come from the pixels an
atlas's packing keeps, or from a font's own bitmaps, so that each entry may
have its own font and cell size. Records name atlas positions, as the API
writes them, and the generated glyphs, the cursors, the underline, and the
"no glyph" glyph, lie at positions every atlas reserves (LEXTER-D89).
Packing needs no GL, and is quick: 0.03 seconds for Unifont's 58,317
glyphs, against 0.6 seconds to load the font.

**Decision:** Every entry names an atlas, packed with no GL. The font
selector packs an atlas for each font it shows. A font's own bitmaps are not
a glyph source of their own; this departs from LEXTER-D111.

**Alternatives:**
- Atlases, and a font's bitmaps read by the font's glyph indices, as
  LEXTER-D111 allows. Not chosen: records drawn from bitmaps would name the
  font's indices, and the generated glyphs and the widths' fitting
  (LEXTER-D117) would need a mapping of their own, to save a packing that
  costs little.

### LEXTER-DRAFT-cpu-renderer-D2 — An entry has its own origin and pixel scale, and may draw some rows only

**Status:** Accepted

**Context:** The main renderer draws one grid at one pixel scale. The font
selector shows fonts of many cell sizes, small ones best enlarged, beside
labels in the main font; partial redraw (Phase 6) and a selector that
scrolls redraw only what changed.

**Decision:** An entry is a grid, its overlay list, its atlas, an origin in
the image's pixels, an integer pixel scale, and, when given, the spans of
rows to draw, in the form `plan-record-uploads` and `plan-overlay-damage`
give them; without spans the entry is drawn whole. The GPU's frame is the
case of one entry, at the origin, in the window's scale.

**Alternatives:**
- One pixel scale for the whole image, as the main window has. Not chosen:
  a small font could not be enlarged beside a large one.
- Whole entries only, partial drawing waiting for Phase 6. Not chosen: the
  spans cost little now, and the selector can use them before Phase 6.

### LEXTER-DRAFT-cpu-renderer-D3 — The test rig's reference becomes the renderer

**Status:** Accepted

**Context:** `reference-pixel-slot` follows Drawing a Pixel for the rig's
check of the shader (LEXTER-D130). A renderer that draws exactly the GPU's
pixels follows the same procedure.

**Decision:** The reference's procedure moves into the CPU renderer, made
fast enough by decoding each record once for its cell, and reading records
unchecked, as LEXTER-D130 allows the paths that draw. The rig checks the
GPU's frame against the CPU renderer's image, so that Lexter has one
implementation of Drawing a Pixel in Lisp.

**Alternatives:**
- Keep the slow reference beside the renderer, as a third implementation,
  and check all three. Not chosen: two Lisp implementations of one
  procedure to keep in step, where the GPU already checks the CPU.

### LEXTER-DRAFT-cpu-renderer-D4 — A demo shows several fonts in one window, through a presenter of its own

**Status:** Accepted

**Context:** LEXTER-D111 names the font selector the CPU renderer's first
use outside the tests: a popup window with its own pipeline, showing many
fonts as many small grids, designed in a survey of its own. The steward
asked that this plan make the selector straightforward to build.

**Decision:** A demo loads several fonts, packs an atlas for each, writes a
sample grid for each through the API, with a label in the main font, draws
them as entries of one image, and shows the image in a window. The demo's
presenter uploads the image as a texture and draws it as one quad, and
lives in the demo. It opens its window through GLFW, as Lexter's windows
are opened, unless that proves hard, so that no window code is duplicated.
The selector itself waits for its survey.

**Alternatives:**
- The image alone, checked by tests and a saved picture. Not chosen: how
  an image reaches a window would stay unshown.
- Nothing beyond the entries. Not chosen: the selector's path would be
  argued, not shown.

### LEXTER-DRAFT-cpu-renderer-D5 — The image is laid out as the GPU's capture is

**Status:** Accepted

**Context:** The test rig's capture is an (H W 3) array of bytes, row 0 at
the top of the image (`src/renderer.lisp:capture-pixels@1937b57`), and the
fixtures' pixel checksum is FNV-1a over it.

**Decision:** The CPU renderer draws into an (H W 3) array of bytes, red,
green, and blue, row 0 at the top, so that the same checksum, and the same
comparison, serve both renderers.

**Alternatives:**
- RGBA, ready to upload as a texture. Not chosen: the comparison with the
  GPU and the fixtures' checksums take the capture's layout, and a presenter
  can upload RGB.

### LEXTER-DRAFT-cpu-renderer-D6 — Pixels that no entry covers are black

**Status:** Accepted

**Context:** The GPU clears its frame to black before it draws
(`src/renderer.lisp:render-frame@1937b57`).

**Decision:** The CPU renderer fills a fresh image with black, so that a
pixel no entry covers is black, as the GPU's is. An image drawn before keeps
its pixels outside what the call draws.

**Alternatives:**
- A colour the caller gives. Not chosen for now: nothing asks for one, and
  black matches the GPU.

### LEXTER-DRAFT-cpu-renderer-D7 — Palettes are given as a palette store's bytes

**Status:** Accepted

**Context:** The GPU reads palettes from a palette store, 256 RGBA texels a
slot, a slot beyond the store drawing in slot 0 (LEXTER-D92, LEXTER-D109).
The cell checksum takes palettes as an alist of slots and palettes.

**Decision:** The CPU renderer takes a palette store as bytes, laid out as
the GPU's: slot *s*'s 256 entries from texel *s* × 256, four bytes each,
with the number of slots it holds. Swatches are read from the swatch store,
which already lives in Lisp.

**Alternatives:**
- An alist of slots and palettes, as the cell checksum takes. Not chosen:
  the renderers would read palettes from differently shaped inputs.

### LEXTER-DRAFT-cpu-renderer-D8 — The renderer is made fast enough for its uses, and no faster yet

**Status:** Accepted

**Context:** The CPU renderer's uses are the tests and the font selector.
Standing in for the GPU in a live window would ask far more of it.

**Decision:** The renderer is written with typed arrays, records decoded
once a cell, and inner loops that do not allocate, and its time is
measured and recorded. Making it fast enough to stand in for the GPU is not
a goal of this phase; generating assembly kernels would serve that best,
and is left for later.

**Alternatives:**
- Optimise it to stand in for the GPU now. Not chosen: the steward does not
  count it a priority.

### LEXTER-DRAFT-cpu-renderer-D9 — The fixtures' tool hands a disagreement to a function

**Status:** Accepted

**Context:** LEXTER-D112 has the test compare the images of renderers that
disagree and report the first cell in which they differ.

**Decision:** The fixtures' tool takes an option, a function given both
images and the column and row of the first cell in which they differ, which
it calls when the renderers disagree. One such function, which writes the
two images to PNG files and prints the cell, comes with the tool.

**Alternatives:**
- Print the cell alone. Not chosen: the images are what show the
  difference.

## The Entries

An entry is a grid of records and what it is drawn with:

Table: The fields of an entry.

| Field | What it holds |
|---|---|
| Grid | A grid of records: a display grid or a surface (LEXTER-D107) |
| Overlays | An overlay list drawn over the grid, or none (LEXTER-D93) |
| Atlas | The atlas whose positions the grid's records name, packed with no GL (LEXTER-DRAFT-cpu-renderer-D1) |
| Origin | The image pixel at which the grid's first cell is drawn |
| Scale | An integer pixel scale |
| Rows | Spans of rows to draw, or all of them (LEXTER-DRAFT-cpu-renderer-D2) |

- **Order.** Entries are drawn in list order, a later entry over an earlier
  one, as the overlay list is drawn.
- **Clipping.** An entry may lie partly or wholly outside the image; what
  lies outside is not drawn.
- **Overlays and spans.** When an entry is drawn by spans of rows, its
  overlay instances are drawn over the rows of the spans, clipped to them.
- **Shared stores.** Every entry of one call reads the same swatch store
  and palette store (LEXTER-DRAFT-cpu-renderer-D7), as every pane of the
  composed grid does.

## Drawing a Cell

- **Glyph pixels without GL.** An atlas's packing keeps each glyph's pixels
  by position; a wide glyph's are kept at its first position, two cells
  wide, so the right half of a wide glyph, which names the position after
  it (LEXTER-D126), is read from the first at an offset of a cell.
- **Decoded once a cell.** A cell's record is read once, unchecked, into
  its glyph count, type bits, glyph words, flags, and slots, and the pixels
  of the glyphs it names are found once; each pixel then follows the
  procedure of Drawing a Pixel (LEXTER-0016) on integers, as the shader
  does: the layers' coverage, each mask's operation and reach, the
  selectors, the blink phase, the line size and its magnified half, and the
  topmost covered layer's ink slot or the background slot (LEXTER-D110).
- **Colours.** The slot is looked up in the cell's swatch, from the swatch
  store, and the entry is taken from the palette store at the cell's
  palette slot, slot 0 when the slot lies beyond the store.
- **Formats not drawn,** every format but the plain one, are drawn in their
  background slot (LEXTER-D82).
- **Overlays.** Each instance is drawn as a cell at its place, in cells or
  in the font's pixels times the scale (LEXTER-D146); a pixel no layer
  covers is left as it is when the instance draws no background.
- **The blink phase** is the caller's, as it is the GPU's; the tests fix it.

## The Font Selector's Path

The font selector is designed in a survey of its own (LEXTER-D111). This
phase leaves it these parts:

- **An atlas for each font,** packed with no GL, in a few milliseconds for
  most fonts.
- **A grid for each sample,** written through the API, which looks
  characters up in the grid's own atlas, and labels in the main font in a
  grid of their own.
- **Entries** placing each at its origin and scale in one image, and spans
  for redrawing what scrolls.
- **A presenter,** in the demo, that shows the image in a window
  (LEXTER-DRAFT-cpu-renderer-D4).

## Checks

- **The suite,** headless, draws grids of records written by the API and
  the manifests with the in-memory font, and compares pixels with the
  colours the procedure gives; entries, origins, scales, spans, clipping,
  overlays, and blink each have tests.
- **The rig** draws its grid of records and overlays on the GPU and on the
  CPU, in both blink phases and at two scales, on the NVIDIA driver and on
  llvmpipe, and requires the images to be equal
  (LEXTER-DRAFT-cpu-renderer-D3).
- **The fixtures' tool** draws every fixture with the CPU renderer in every
  setting, the checksums required to equal the literals authored on
  llvmpipe, which carry over (LEXTER-D112); where there is a display it
  draws them on the GPU as well, and a disagreement goes to the function of
  LEXTER-DRAFT-cpu-renderer-D9.

## Scope and Non-Goals

- **Surfaces and effects** are not drawn, as LEXTER-D111 leaves them.
- **The font selector** itself, beyond the demo.
- **Standing in for the GPU** in a live window
  (LEXTER-DRAFT-cpu-renderer-D8, LEXTER-DRAFT-cpu-renderer-O1).
- **Threads,** which stay LEXTER-O67: the renderer runs on one thread.
- **Partial redraw,** which will use the spans, in Phase 6.

## Tensions and Risks

- **Exactness.** The renderers must agree pixel for pixel; a case the
  shader handles otherwise, such as a line size or a palette slot beyond
  the store, shows as a checksum that differs. That is what LEXTER-D112 is
  for, but it may mean amending the shader rather than the renderer.
- **Speed.** A loop over pixels in Lisp needs typed arrays and decoding
  once a cell to serve even the selector; how far beyond that it goes is
  LEXTER-DRAFT-cpu-renderer-D8.
- **A second path to the screen.** The demo's presenter draws a texture; it
  is kept small, so that it does not become a second renderer.
- **The palette store's copy.** The GPU's palette store lives on the GPU;
  the CPU renderer needs its bytes, which the compositor keeps as it
  uploads palettes, so the two copies must be kept from drifting, as the
  check of LEXTER-D106 compares the GPU's stores with their sources.

## Open Questions

### LEXTER-DRAFT-cpu-renderer-O1 — Could the CPU renderer stand in for the GPU?

A machine without OpenGL 3.3, or a remote session, could draw Lexter's
window with the CPU renderer, presented as the demo presents its image. It
would need the renderer far faster than this phase makes it
(LEXTER-DRAFT-cpu-renderer-D8), likely through generated kernels or
threads (LEXTER-O67), and drawing by damage (Phase 6). WezTerm offers such
a software front end (*WezTerm front_end*); foot draws on the CPU alone,
with worker threads over its visible rows (*foot.ini(5)*). It is left until
the steward makes it a goal.

### LEXTER-DRAFT-cpu-renderer-O2 — Should an entry clip to a rectangle of its own?

An entry is clipped to the image. A selector that scrolls a list of samples
beneath fixed labels might want each sample clipped to the list's area
rather than the image's, so that a sample scrolled under the labels is not
drawn there. Origins and spans may be enough; a clipping rectangle for each
entry is the alternative, and is cheap to add when the selector's survey
shows it is needed.

## Prior Art

Table: Prior systems and what this plan draws from each.

| System | What to draw from |
|---|---|
| The GPU renderer of Phases 3 and 4 | The procedure of Drawing a Pixel, the overlay pass, and the capture's layout, which the CPU renderer reproduces exactly |
| The test rig's reference | The procedure in Lisp, read through the manifests, which becomes the renderer (LEXTER-DRAFT-cpu-renderer-D3) |
| foot | Rendering on the CPU, with damage, and worker threads that draw the visible rows, each row independent (*foot.ini(5)*); for LEXTER-O67 |
| WezTerm | A software front end beside its GPU ones (*WezTerm front_end*); for LEXTER-DRAFT-cpu-renderer-O1 |
| The earlier font-selector session | Samples drawn on the CPU and shown as one texture on a quad (*Session transcript ses_2263-Lexter9*) |

## Roadmap

The phase is built in eight steps, each recorded in a dated update of a Log
of its own, in the manner of Phases 3 and 4. Each step's open questions are
put to the steward before it is built.

1. **Glyph pixels without GL.** Glyphs found by atlas position from the
   packing, the right halves of wide glyphs, and the generated glyphs.
2. **One grid into an image.** Each record decoded once a cell, the
   procedure of Drawing a Pixel, colours from the swatch store and a palette
   store's bytes, and the grid's overlay list over it.
3. **Entries and images.** The entry, drawing a list of entries into a
   fresh or a given image, origins, scales, spans, and clipping; and a
   compositor's frame drawn without GL.
4. **The rig.** The GPU's frame checked against the CPU renderer's image on
   both drivers and at two scales, the reference folded into the renderer.
5. **The fixtures.** Every fixture drawn by the CPU renderer in every
   setting and by both renderers where there is a display, and the function
   that receives a disagreement.
6. **Speed.** The renderer measured on grids of 80 by 24 and 200 by 60 at
   two scales, its inner loops kept from allocating, and the numbers
   recorded.
7. **The multi-font demo.** Several fonts at their own cell sizes and
   scales, with labels, in one image shown by the demo's presenter
   (LEXTER-DRAFT-cpu-renderer-O2 examined with it).
8. **The Log completed,** with the phase summed up for review.

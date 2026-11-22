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
  session:     "Phase 5, step 1: glyph pixels without GL (2026-11-21)"
relates-to:
  - LEXTER-0030
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0028
  - LEXTER-0029
decisions:
  - LEXTER-DRAFT-cpu-renderer-log-D1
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

- **`src/atlas.lisp`:** `glyph-pixels` and `glyph-ink`.
- **`src/test-rig.lisp`:** `check-glyph-pixels`.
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

- **The renderer** that draws from these pixels, step 2.
- **Code references.** The references above name files and functions
  without a revision; they are pinned once this step is committed.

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
  session:     "Phase 4, step 1: the overlay instance and the list (2026-11-21)"
relates-to:
  - LEXTER-0027
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-DRAFT-dense-cell-model
decisions:
  - LEXTER-DRAFT-overlay-list-log-D1
  - LEXTER-DRAFT-overlay-list-log-D2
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
    `overlay-placement`;
  - overlay arrays: `make-overlay-array`, `overlay-array-count`, the macros
    `write-overlay-placement` and `read-overlay-placement`,
    `copy-record-to-overlay`, and `overlay-record`, which copies an
    instance's record out;
  - `overlay-invariant-violations`, the invariants of the record and of
    the placement.
- **`src/overlays.lisp`**, new:
  - the list: `make-overlay-list`, `clear-overlay-list`, and
    `add-record-overlay`, which places a record in cells or pixels, with
    or without its background;
  - the cursors: `cursor-cells`, `exchange-for-cursor`, `add-block-cursor`,
    `cursor-glyph`, and `add-glyph-cursor`.
- **`src/packages.lisp`** defines `lexter/overlays` and exports the overlay
  arrays from `lexter/manifests`; **`lexter.asd`** loads the new file after
  the surfaces.

### Tests

A new suite, `overlays`, in `tests/test-overlays.lisp`, has 8 tests, with a
fixture, `with-clean-overlays`, that binds a fresh atlas, grid, and list:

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

- **The overlay pass,** step 2: nothing draws the list yet.
- **The panes' instances** and the compositor's list at each frame, with
  the cursors of step 3 (LEXTER-DRAFT-overlay-list-log-D1).
- **A hollow block over a double-width character** is two outlined cells,
  each with its own box, rather than one box over both. A wide outline, or
  masks that open the inner edges, may follow with step 3.
- **Double-size lines'** four cursor instances, with DEC double-size lines.
- **Code references.** The update's references name files and functions
  without a revision; they are pinned once it is committed.

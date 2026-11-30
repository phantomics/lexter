---
id:            LEXTER-DRAFT-inline-colours
title:         "Inline Colours: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Later Formats: inline colours, 24-bit colour drawn as the host sends it (2026-11-28); inline colours in the API, and a colour demo (2026-11-30)"
relates-to:
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0029
  - LEXTER-0035
decisions:
  - LEXTER-DRAFT-inline-colours-D1
  - LEXTER-DRAFT-inline-colours-D2
  - LEXTER-DRAFT-inline-colours-D3
  - LEXTER-DRAFT-inline-colours-D4
  - LEXTER-DRAFT-inline-colours-D5
  - LEXTER-DRAFT-inline-colours-D6
  - LEXTER-DRAFT-inline-colours-D7
  - LEXTER-DRAFT-inline-colours-D8
  - LEXTER-DRAFT-inline-colours-D9
---

# Inline Colours: Development Log

This document records the first step of the Later Formats of the cell-model
revision ([LEXTER-0017](Plan.CellModelRevision.md), Later Formats): the
inline-colour format of the cell-model architecture
([LEXTER-0016](Arch.CellModel.md), LEXTER-D82), in which a cell holds the
colours of its four slots itself, so that text in 24-bit colour, as SGR
38;2 and 48;2 select it, is drawn in the colour the host sent. Freeing the
styles no cell uses, which 24-bit colour fills a terminal's table with
(LEXTER-DRAFT-inline-colours-D3), has a plan of its own
([LEXTER-DRAFT-style-freeing](Plan.StyleFreeing.md)).

**Date:** 2026-11-28

## Problem

Many programs write 24-bit colour for single cells: editors' themes, prompts
with gradients, and pictures drawn in characters. Lexter kept such a colour in
the text's style, as the host sent it (LEXTER-D118, LEXTER-D125), but drew it
in the nearest entry of the 256-colour palette, since only the plain format,
whose colours are palette entries named through a swatch, was built
([LEXTER-0029](Log.DenseCellModel.md)). A colour of 10, 200, 30 was drawn as
0, 175, 0. The architecture had reserved format 2 for colours held in the
record, bytes 20 to 31, the slots' colours three bytes each, and its
procedure of Drawing a Pixel already read them (LEXTER-0016, Drawing a
Pixel); nothing wrote, drew, or checked a record of it.

## Design Decisions

The steward settled LEXTER-DRAFT-inline-colours-D1,
LEXTER-DRAFT-inline-colours-D2, and LEXTER-DRAFT-inline-colours-D3 before the
step was built; the rest were made while building it.

### LEXTER-DRAFT-inline-colours-D1 — A cell whose style holds a 24-bit colour is of the inline-colour format

**Status:** Proposed

**Context:** A record of the inline-colour format holds all four of its
slots' colours, so that a colour in it from the palette is fixed when the
record is built, where a plain record reads its palette on the GPU at every
frame. A style may hold a 24-bit foreground beside a palette background, or
the reverse.

**Decision:** At the steward's direction: a cell is built in the
inline-colour format when its style's foreground or background is a 24-bit
colour, and in the plain format otherwise. In an inline-colour cell, a
colour that is not 24-bit, a palette entry or the default, is read from the
terminal's palette when the row is built, under the presentation rules, as
the swatch of a plain cell chooses its entry (LEXTER-D125).

**Alternatives:**
- Every cell of the inline-colour format. Not chosen by the steward: every
  change of the palette would rebuild every row, and the split between the
  formats that LEXTER-D82 makes would be lost.

### LEXTER-DRAFT-inline-colours-D2 — A change of the palette rebuilds the rows

**Status:** Proposed

**Context:** An inline-colour cell holds the colour its palette entry had
when its row was built (LEXTER-DRAFT-inline-colours-D1); the host may change
the palette afterwards, by OSC 4 and OSC 104.

**Decision:** At the steward's direction: a change of a screen's palette,
by `set-palette-entry` or `reset-palette`, forgets the colours built for its
terminal's styles and marks the screen's rows dirty, so that the next frame
builds them again in the new colours. The palette's generation still
carries the change to the GPU for plain cells.

**Alternatives:**
- Inline-colour cells keeping the colours they were built in until their
  rows are written again. Not chosen by the steward: the screen would show
  two palettes at once.

### LEXTER-DRAFT-inline-colours-D3 — A full style table frees the styles no cell uses, in a step of its own

**Status:** Proposed

**Context:** A terminal holds at most 65,536 styles and never frees one;
once its table is full, text in a new style takes style 0, the default
(LEXTER-D169). Each pair of a 24-bit foreground and background is a style of
its own: a picture drawn in characters at 240 by 75 cells may use 18,000.
While 24-bit colour was drawn in the palette, a full table cost an
approximation that was there already; drawn as the host sends it, the loss
shows.

**Decision:** At the steward's direction: when the table is full, the
styles that the screens and their history still use are kept, and the rest
are freed for new styles; built as a step of its own, after this one, as
planned in [LEXTER-DRAFT-style-freeing](Plan.StyleFreeing.md), which also
deals with the ids held outside the cells.

**Alternatives:**
- Leaving it to the packing of history, where LEXTER-D118 places the freeing
  of styles. Not chosen by the steward.
- Freeing styles within this step. Not chosen: the step would grow by a
  second concern, with tests of its own.

### LEXTER-DRAFT-inline-colours-D4 — The payload's slots are those of a style's swatch, each colour red, green, blue

**Status:** Proposed

**Context:** LEXTER-D82 gives the payload as the colours of slots 0 to 3,
three bytes each, in bytes 20 to 31, without the order of a colour's bytes.
A plain cell's swatch holds its background in slot 0, its foreground in
slots 1 and 2, and palette entry 0 in slot 3 (`style-swatch`); reverse video
exchanges slots 0 and 1 by the background and ink slots (LEXTER-D86).

**Decision:** An inline-colour cell's slots hold what a plain cell's swatch
names: the background, the foreground twice, and palette entry 0, so that
reverse video, the underline in the text's colour (LEXTER-D88), and every
overlay choose slots alike in both formats. Each colour is three bytes in
the order red, green, blue, as a palette texel holds them. Bold-as-bright
brightens a palette foreground 0 to 7 beside a 24-bit background, and never
a 24-bit foreground, as in xterm. The colour of lines, SGR 58, stays unused,
as in the plain format, until coloured underlines are built.

**Alternatives:**
- Slot 3 left black. Not chosen: it would draw a different colour from a
  plain cell's slot 3 where palette entry 0 is not black.

### LEXTER-DRAFT-inline-colours-D5 — A style's slot colours are kept in its table beside its swatch, and an inline-colour style interns no swatch

**Status:** Proposed

**Context:** Rows are built often, and a plain cell's swatch is found once
for each style and kept (`style-swatch`); the swatch store is shared by the
compositor's terminals, and a full table falls back to a nearest swatch
(LEXTER-D123).

**Decision:** The style table keeps, for each style, its slots' colours,
built when the style is first drawn, or a mark that it holds no 24-bit
colour; they are forgotten with the swatches when bold-as-bright changes,
and alone when the palette changes. A cell of an inline-colour style writes
swatch 0 in its header word and interns no swatch, so that 24-bit colour
spends none of the swatch store: the fixture of 24-bit colour uses two
swatches, those of its plain cells.

**Alternatives:**
- The colours found anew for every cell. Not chosen: two palette reads for
  every cell of every row built, where a style's colours change only with
  the palette and the settings.

### LEXTER-DRAFT-inline-colours-D6 — The glyph words are read alike in both glyph formats, and every overlay copies a cell's payload

**Status:** Proposed

**Context:** The inline-colour format holds three glyph words, words 2 to 4,
in the same layout as the plain format's first three, with the glyph count
and type bits in the same byte (LEXTER-D83, LEXTER-D84). The accessors of
glyph words, the block cursor's exchange of slots (LEXTER-D93), a glyph
cursor's colour (LEXTER-O86), and a highlight's copy of the text
(LEXTER-D142, LEXTER-O88) knew only the plain format, and took any other
record for one without glyphs.

**Decision:** A manifest of the inline-colour record declares it, with
accessors of its own; the accessors of glyph words, `record-glyph`,
`record-ink-slot`, `record-selector`, `record-mask`, and
`record-topmost-layer`, serve both glyph formats by the record's format
byte, and read the glyph count and type bits from byte 1, which every glyph
format holds alike. The invariants of a record are checked for both
formats, against each one's glyph words. The block cursor and a highlight
copy an inline-colour cell with its payload; a glyph cursor over one is an
inline-colour record of its glyph, with the colours of the cell beneath.

**Alternatives:**
- A glyph cursor in the nearest swatch of the colour beneath. Not chosen:
  the cursor would differ from the text it marks.

### LEXTER-DRAFT-inline-colours-D7 — The cell checksum counts an inline-colour record's colours, and the fixtures gain one of 24-bit colour

**Status:** Proposed

**Context:** The cell checksum counts the fields each format defines
(LEXTER-D108); every fixture is drawn by both renderers and checked against
literals authored on the pinned driver (LEXTER-D112). The fixture `colours`
writes text in a 24-bit colour, which a later erase of its row clears,
keeping each cell's colours.

**Decision:** The cell checksum counts an inline-colour record's glyph
words in use, with their type bits, and its four colours. A new fixture,
`truecolour`, writes a row of 40 backgrounds in steps of 24-bit colour; 24-bit
text on a palette background and palette text on a 24-bit background;
reverse video, the underline, and invisible text in 24-bit colour; a
double-width character between narrow ones; a palette colour on a 24-bit
background whose palette entry the host then changes, by OSC 4; and the
cursor left on an inline-colour cell. The fixture `colours` is re-authored:
the erased cells of its 24-bit text are now of the inline-colour format, and
change its cell checksum; their pixels, background alone, do not change.

**Alternatives:**
- A fixture of 24-bit colour alone, without palette colours beside it. Not
  chosen: the mixed cells and the palette's change are where the format's
  cells and the palette meet.

## Implementation

### The record, `src/manifests.lisp`

`+inline-glyph-words+`, the manifests `src/manifests.lisp:inline-colour@4f498b1`
and `src/manifests.lisp:inline-record@4f498b1`, and its accessors
`write-inline-record`, `patch-inline-record`, `read-inline-record`, and
`read-inline-record*`; `src/manifests.lisp:inline-colours-of@4f498b1`,
`src/manifests.lisp:glyph-format-p@4f498b1`, and
`src/manifests.lisp:format-glyph-words@4f498b1`; the accessors of glyph words for
both glyph formats, by `src/manifests.lisp:%by-glyph-format@4f498b1`,
`src/manifests.lisp:read-glyph-word*@4f498b1` with its format, and
`src/manifests.lisp:%type-bits@4f498b1` from byte 1; and
`src/manifests.lisp:record-invariant-violations@4f498b1` and
`src/manifests.lisp:half-pair-violations@4f498b1` for both formats
(LEXTER-DRAFT-inline-colours-D6).

### Styles and rows, `src/styles.lisp` and `src/model.lisp`

The style table's `colours`, in `src/styles.lisp:style-table@4f498b1`;
`src/styles.lisp:style-inline-colours@4f498b1`,
`src/styles.lisp:%foreground-index@4f498b1`, which `style-swatch` shares, and
`src/styles.lisp:forget-style-colours@4f498b1` (LEXTER-DRAFT-inline-colours-D4,
LEXTER-DRAFT-inline-colours-D5). The model's
`src/model.lisp:%build-row@4f498b1` writes an inline-colour cell for a style
with a 24-bit colour, and `src/model.lisp:%palette-changed@4f498b1`, called by
`set-palette-entry` and `reset-palette`, forgets the styles' colours and
marks the rows dirty (LEXTER-DRAFT-inline-colours-D1,
LEXTER-DRAFT-inline-colours-D2).

### The grid, `src/grid.lisp`

`src/grid.lisp:write-text-record@4f498b1` takes `:colours`, and writes the cell
in the inline-colour format when it is given;
`src/grid.lisp:cell-glyph@4f498b1` reads either glyph format.

### The renderers, `src/shaders.lisp` and `src/cpu-renderer.lisp`

The fragment shader, `src/shaders.lisp:+cell-frag+@4f498b1`, draws the glyphs of
both glyph formats, its glyph count clamped to the format's glyph words, and
takes an inline-colour record's colour from bytes 20 to 31 by `record_byte`,
reading neither store. The CPU renderer's
`src/cpu-renderer.lisp:decode-cell@4f498b1` reads either glyph format and fills
an inline-colour cell's colours from its payload, which
`src/cpu-renderer.lisp:%cell-colours@4f498b1` then leaves as they are.

### Overlays, `src/overlays.lisp`

`src/overlays.lisp:exchange-for-cursor@4f498b1`,
`src/overlays.lisp:cursor-colour@4f498b1`, which gives an inline-colour cell's
colours as a fourth value, `src/overlays.lisp:add-glyph-cursor@4f498b1` with
`:colours`, `src/overlays.lisp:add-cursor@4f498b1`, and
`src/overlays.lisp:add-highlight@4f498b1` serve both glyph formats.

### The test rig, `src/test-rig.lisp`, and the fixtures

`src/test-rig.lisp:%record-fields@4f498b1` counts an inline-colour record's
glyphs and colours (LEXTER-DRAFT-inline-colours-D7).
`src/test-rig.lisp:%record-drawing-grid@4f498b1` and
`src/test-rig.lisp:%record-drawing-overlays@4f498b1` add inline-colour records to
the check of both renderers against records the manifests wrote
(LEXTER-D130): text underlined; reversed and blinking; three glyph words, a
layer, a mask, and a layer; none, in slot 3; a double-width glyph's halves;
and, over them, a block cursor, the hollow block's halves, an underline
cursor, and a highlight. `tests/fixtures/truecolour.ptyb` is new, and
`tools/check-fixtures.lisp:*fonts*@4f498b1` holds its checksums and the
re-authored ones of `colours`.

### Tests

Fifteen new tests and two changed, which add 57 checks to the suite, with no
GL:

- **`tests/test-manifests.lisp`:** an inline-colour record's colours from
  byte 20; its three glyph words, and the invariants they keep; the accessors
  of glyph words on it.
- **`tests/test-model.lisp`:** a style without 24-bit colour plain; a
  palette colour beside a 24-bit one read from the palette, and reverse
  video; bold-as-bright beside 24-bit colour, and never on it; a palette
  change rebuilding inline-colour cells; the underline, invisible text, and
  a double-width character's halves; and history keeping 24-bit colour. The
  test that 24-bit colour is drawn in the nearest palette entry becomes the
  test that it is drawn in its own colour.
- **`tests/test-handler.lisp`:** LEXTER-O21's light grey is drawn in that
  grey.
- **`tests/test-overlays.lisp`:** the block cursor, a glyph cursor, and a
  highlight over inline-colour cells.
- **`tests/test-cpu-renderer.lisp`:** an inline-colour cell drawn in its own
  colours, and its slots chosen as a plain cell's.
- **`tests/test-checksums.lisp`:** the cell checksum counting a payload's
  colours.

`tests/helpers.lisp` gains `grid-cell-format` and `grid-cell-inline-colours`.

### Faults injected

- No style drawn in the inline-colour format: the tests of the model and the
  handler fail.
- A palette change that rebuilds no rows: the test of the palette's change
  fails.
- The CPU renderer reading a swatch for every cell: its two tests fail.
- The block cursor's exchange for plain cells alone: its test, and the tests
  of the cursor over plain cells, fail.
- A glyph cursor without the colours beneath: its test fails.
- A payload read as zeros: the tests of the record, the model, the
  overlays, the renderer, and the checksum fail.
- Six glyph words in the inline-colour format: the tests of the record
  fail.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1242
  checks: 1236 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before.
- **The renderers on records.** The test rig's `check-record-drawing`, with
  the inline-colour records and overlays added, finds the GPU's image and
  the CPU renderer's equal, 12,288 pixels in each blink phase, on the NVIDIA
  driver and on the pinned llvmpipe.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture, the
  new one among them, on the GPU and the CPU renderer, on the pinned
  llvmpipe and on the NVIDIA driver. The fixture `truecolour`'s image, drawn
  by the CPU renderer, was read back: its row of backgrounds runs from 0,
  255, 128 to 234, 21, 128 in steps of 6, 6 per cell, as written, and its
  palette colour, changed by OSC 4, is drawn in the new entry, 0, 128, 128,
  on its 24-bit background, 80, 80, 80.

Table: The fixtures' checksums that this step changes or adds, in the configuration of `tools/check-fixtures.lisp`.

| Font | Fixture | Cell checksum | Pixel checksum |
|---|---|---|---|
| Terminus | `colours` | #xA1E195F145157711, was #xD5E8DD52AEA5BED3 | #xF6B81E21B5962094, unchanged |
| Terminus | `truecolour` | #x8D776BF46AB62C2E | #x15EADCAA3DA92B3E |
| Unifont | `colours` | #x1AE25EEFB5FE1BE9, was #xC593B64C01132BDB | #x1606A08F3D7D35BA, unchanged |
| Unifont | `truecolour` | #x3825A8A3ED025C48 | #x4B5EF16777BC8A2E |

- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

## Files

Table: Files added or changed by this step, in commit `4f498b1`.

| File | Action | Description |
|---|---|---|
| `src/manifests.lisp` | Modified | The inline-colour record; glyph words of both glyph formats; their invariants |
| `src/styles.lisp` | Modified | Each style's slot colours |
| `src/model.lisp` | Modified | Inline-colour cells built; a palette change rebuilds the rows |
| `src/grid.lisp` | Modified | `write-text-record` with colours |
| `src/shaders.lisp` | Modified | The payload's colours drawn |
| `src/cpu-renderer.lisp` | Modified | The payload's colours drawn |
| `src/overlays.lisp` | Modified | Cursors and highlights over inline-colour cells |
| `src/packages.lisp` | Modified | Exports |
| `src/test-rig.lisp` | Modified | The cell checksum; the records drawn by both renderers |
| `tools/check-fixtures.lisp` | Modified | The checksums of `colours` and `truecolour` |
| `tests/fixtures/truecolour.ptyb` | **New** | The fixture of 24-bit colour |
| `tests/helpers.lisp` | Modified | Helpers for a cell's format and colours |
| `tests/test-manifests.lisp`, `tests/test-model.lisp`, `tests/test-handler.lisp`, `tests/test-overlays.lisp`, `tests/test-cpu-renderer.lisp`, `tests/test-checksums.lisp` | Modified | The tests above |

## Outstanding Work

- **Freeing styles** when a terminal's table is full
  (LEXTER-DRAFT-inline-colours-D3), the next step, planned in
  [LEXTER-DRAFT-style-freeing](Plan.StyleFreeing.md).
- **Glyph words for lines:** none needed. An inline-colour cell holds three
  glyph words. Every combination of underline, strikethrough, and overline
  in the text's colour is one line glyph (LEXTER-D89), drawn as the cell's
  one last mask (LEXTER-D88), so text and its lines take two words, as text
  and its underline do now; a coloured underline, SGR 58, adds a layer
  beneath the text, the third. The Later Formats' step of lines generates
  the line glyphs beyond the underline alone.
- **The cost of building rows** in 24-bit colour, not measured: a
  benchmark workload of 24-bit colour, which `tools/bench-frames.lisp` has
  none of, would measure it.
- **Code references** to the code this step changes, pinned to the commit
  that holds it. Done: pinned to `4f498b1`.

## Update 2026-11-30 — Inline colours in the API, and a colour demo

This update records, at the steward's direction, the inline-colour format
reached through the API, by which chrome, function panes, and applications
write cells (LEXTER-D124), and a demo of 24-bit colour written through it.
Until now only a terminal's host could write the format, by SGR 38;2 and
48;2; the API's calls wrote the plain format alone.

### Design Decisions

The steward settled the route, the form of the colours, the demo's
animation, its scene, and its place before it was built
(LEXTER-DRAFT-inline-colours-D8, LEXTER-DRAFT-inline-colours-D9).

### LEXTER-DRAFT-inline-colours-D8 — The API's calls take four slot colours, as :colors

**Status:** Proposed

**Context:** The API's calls, `put-char`, `put-string`, `put-glyph`,
`put-cell`, and `fill-cells`, name a cell's colours by a swatch, four palette
entries, one for each slot (LEXTER-D124); the record of the inline-colour
format holds four colours, one for each slot, in their place
(LEXTER-D82). A cell's glyphs choose their slots, its text the ink slot and
its background the background slot, and a cell of several layers may use
more slots than two.

**Decision:** At the steward's direction: each call takes `:colors`, a
sequence of four colours `#xRRGGBB`, the colours of slots 0 to 3; given, the
cell is of the inline-colour format, its swatch unused, and its glyphs
choose their slots as in the plain format. The spelling is the steward's,
`colors`, beside the code's `colours` elsewhere. A call given other than four
colours, or more glyph words than the format's three, is refused before
anything is written. Emptying the other half of a double-width character
keeps its colours, as it keeps a plain cell's swatch (LEXTER-D126).

**Alternatives:**
- `:foreground` and `:background`. Not chosen by the steward: a cell of
  several layers in several ink slots could not be written, where four
  slots name every colour a cell draws, as a swatch does.

### LEXTER-DRAFT-inline-colours-D9 — A demo of its own draws 24-bit colour through the API, animated

**Status:** Proposed

**Context:** The demos drew palette colours only, through swatches. A demo
of 24-bit colour could be written through the API, or fed to a terminal as
SGR sequences, which would show the path from the host's bytes and the
freeing of styles.

**Decision:** At the steward's direction: through the API first, in a demo
of its own, `run-color-demo`, animated, a frame for each of the display's
refreshes. Its colours lie on a sinusoid through RGB space, red, green, and
blue each 127.5 + 127.5 sin(s + k 2pi/3), so that s once round walks once
round the colour wheel. Its scene, of 64 by 22 cells, has four parts: text
whose colour follows the wave along its row, on black; text on a background
that follows it, in the complementary colour; a plasma, a sum of four sines
in its position and time, of upper half blocks, each cell two pixels, its
foreground the upper and its background the lower; and one gradient twice,
in the nearest of the 256 palette colours through swatches and in 24-bit
colour, so that the palette's banding shows beside the format's
smoothness.

**Alternatives:**
- A terminal fed SGR sequences. Not chosen for now by the steward; it may
  follow, as a second form of the demo or a workload of the tool.
- Rows added to `run-demo`. Not chosen for now by the steward.

### Implementation

Code references are given without revisions until the code is committed,
when they are pinned to the commit that holds it.

- **`src/surface.lisp`:** `%write-blank`, which writes a cell without glyphs
  in either format; `%record-colors`; `%break-pair`, which keeps a half's
  colours; `%write-glyphs` with `:colors`, refusing a wrong number of
  colours and a fourth glyph word; `%set-type-bit`, which writes the type
  bits in byte 1, as every glyph format holds them, and `%set-mask`, for
  either format; and `put-char`, `put-string`, `put-glyph`, `put-cell`, and
  `fill-cells` with `:colors` (LEXTER-DRAFT-inline-colours-D8).
- **`src/demo.lisp`:** `*color-demo-size*`, `*color-demo-text*`,
  `wave-color`, `complement-color`, `%slots`, `%plasma`, `draw-color-demo`,
  which writes the scene at a given time, and `run-color-demo`
  (LEXTER-DRAFT-inline-colours-D9).
- **`src/packages.lisp`:** the exports, and the API's imports from the
  manifests.

### Tests

Seven tests, with no GL:

- **`tests/test-surfaces.lisp`:** a character written in colours holding
  them, with its glyph, ink slot, underline, and text; a string and a wide
  character in colours, the pair keeping its halves' invariants; a cell of
  three glyph words in colours, a fourth refused before anything is
  written, and a wrong number of colours refused; cells filled in colours;
  and a pair broken, keeping its colours.
- **`tests/test-font-demo.lisp`:** the wave's colours; and the demo's scene,
  in inline colours where it should be, and its comparison row in the
  palette.

### Faults injected

- The calls' colours ignored: five of the tests fail.
- A broken pair's colours lost: its test fails.
- The type bits written a bit too high: eight tests of the API and of the
  renderer fail.
- No limit of three glyph words: the test of the cell of several glyphs
  fails.

### Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1334
  checks: 1328 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before.
- **The renderers on records.** The test rig's `check-record-drawing`, which
  writes its records through the API, finds the GPU's image and the CPU
  renderer's equal, 12,288 pixels in each blink phase.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  GPU and the CPU renderer, on the NVIDIA driver and the pinned llvmpipe.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **The demo.** `run-color-demo` ran for four seconds in a window on the
  NVIDIA driver; a frame drawn by the CPU renderer at 1.5 seconds was read
  back, and showed each part of the scene, the palette's row banded and the
  24-bit row smooth.

### Files

Table: Files changed by this update.

| File | Action | Description |
|---|---|---|
| `src/surface.lisp` | Modified | The API's calls with `:colors` |
| `src/demo.lisp` | Modified | The colour demo |
| `src/packages.lisp` | Modified | Exports and imports |
| `tests/test-surfaces.lisp` | Modified | Five tests of the API in colours |
| `tests/test-font-demo.lisp` | Modified | Two tests of the colour demo |

### Outstanding Work

- **The demo through a terminal,** fed SGR 38;2 and 48;2, the second form of
  LEXTER-DRAFT-inline-colours-D9, should the steward want it.
- **Code references** to the code this update changes, pinned to the commit
  that holds it.

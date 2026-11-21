---
id:            LEXTER-DRAFT-overlay-list-log
title:         "The Overlay List (Phase 4): Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Implemented
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-21
provenance:
  assistant:   opencode
  session:     "Phase 4, step 1: the overlay instance and the list (2026-11-21); step 2: the overlay pass (2026-11-21); step 3: cursors as overlays (2026-11-21); step 4: temporary blinking (2026-11-21); step 5: damage (2026-11-21); step 6: highlights (2026-11-21); step 7: the fixtures (2026-11-21); step 8: the Log completed (2026-11-21)"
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
  - LEXTER-DRAFT-overlay-list-log-D5
  - LEXTER-DRAFT-overlay-list-log-D6
  - LEXTER-DRAFT-overlay-list-log-D7
  - LEXTER-DRAFT-overlay-list-log-D8
  - LEXTER-DRAFT-overlay-list-log-D9
  - LEXTER-DRAFT-overlay-list-log-D10
  - LEXTER-DRAFT-overlay-list-log-D11
  - LEXTER-DRAFT-overlay-list-log-D12
  - LEXTER-DRAFT-overlay-list-log-D13
  - LEXTER-DRAFT-overlay-list-log-D14
  - LEXTER-DRAFT-overlay-list-log-D15
  - LEXTER-DRAFT-overlay-list-log-D16
  - LEXTER-DRAFT-overlay-list-log-D17
  - LEXTER-DRAFT-overlay-list-log-D18
  - LEXTER-DRAFT-overlay-list-log-D19
---

# The Overlay List (Phase 4): Development Log

This document chronicles Phase 4 of the cell-model revision
([LEXTER-0017](Plan.CellModelRevision.md)), the overlay list, as its plan
([LEXTER-0027](Plan.OverlayList.md)) lays it out: cursors, highlights, and
whatever else moves or lasts a moment, drawn from a list of overlay
instances over the composed grid rather than written into it (LEXTER-D105,
LEXTER-D93). The phase was built in eight steps, each recorded as it
landed:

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

How to read it:
- The first part, from Problem to Outstanding Work, records step 1.
- Steps 2 to 7 each have a dated update of the same shape, with the
  steward's decisions as records and the code references pinned to the
  commit that holds the step.
- The last update, step 8, sums up the phase. It covers what the phase
  built against the plan, where it departs from the plan, and the open
  questions and findings it settles. It also gathers the decision records,
  the final verification, and all the work left.

The earlier updates are left as they were written, except that each
outstanding item later done is marked done.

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

**Status:** Implemented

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

**Status:** Implemented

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
- **The panes' instances** and the compositor's list at each frame. Done in
  step 3 (the updates below).
- **A hollow block over a double-width character** is two outlined cells,
  each with its own box, rather than one box over both. The steward does
  not count it a problem for now; the options are examined at the end of
  step 2 (2026-11-21). Done in step 3: the outlined block's halves draw one
  box (LEXTER-DRAFT-cell-model-D20).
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

**Status:** Implemented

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

**Status:** Implemented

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

- **`src/shaders.lisp`:** `src/shaders.lisp:+cell-vert+@607c948` reads the
  placement at location 3 and the uniform `u_overlay`;
  `src/shaders.lisp:+cell-frag+@607c948` discards an uncovered pixel of an
  instance that draws no background.
- **`src/renderer.lisp`:** a second vertex array of 48-byte instances,
  `src/renderer.lisp:%make-overlay-vao@607c948`; `render-frame` takes
  `:overlays` and draws them after the grid through
  `src/renderer.lisp:%draw-overlays@607c948`, which uploads the list whole.
- **`src/test-rig.lisp`:** `src/test-rig.lisp:reference-pixel-slot@607c948`
  returns whether a layer covers the pixel;
  `src/test-rig.lisp:%record-drawing-overlays@607c948` makes the list; and
  `src/test-rig.lisp:check-record-drawing@607c948` composes it over the grid.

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

- **The panes' cursors** in the compositor's list. Done in step 3 (the
  update below).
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

  Done in step 3 (the update below).
- **Code references.** Done: the update's references are pinned to
  `607c948`, the commit that holds it.

## Update 2026-11-21 — Step 3: cursors as overlays

Step 3 draws every cursor from the overlay list, and removes the interim
cursor of Phase 3 (LEXTER-D101):
- **One function for both terminals.** `add-screen-cursor` makes a screen's
  cursor instances, for the VT pane and the 3270 pane alike, through the new
  pane generic `pane-overlays`.
- **One list a frame.** The compositor builds one list at each frame, the
  focused pane's cursor last (LEXTER-DRAFT-overlay-list-log-D1), and draws a
  frame whenever the list changes.
- **Styles from the host.** The handler parses DECSCUSR and DECSET 12
  (LEXTER-D143). DECSCUSR 0 and RIS restore the cursor the profile
  configures.
- **Focus.** A pane without focus, and every pane of a window without focus,
  shows the hollow block (LEXTER-D144). Over a double-width character it is
  one box, drawn by two new generated glyphs (LEXTER-DRAFT-cell-model-D20).
- **Fixtures.** The cell checksum hashes the overlay list, and the fixtures'
  cell checksums are re-authored once. Every pixel checksum holds.

### Problem

After step 2 the pass could draw instances, but nothing made them: the flush
still drew the cursor by exchanging its cell's slots in the grid, and built
the cursor's row again at every frame to take it away. Only the block could
be drawn, a host could choose neither style nor blinking, and every pane's
cursor looked the same, focused or not.

### Design Decisions

The decisions are the architecture's and the plan's: LEXTER-D93,
LEXTER-D105, LEXTER-D143, and LEXTER-D144. Before this step was built, the
steward settled LEXTER-O86 and LEXTER-O87, two more questions, and the
choices for wide cursors left from step 2. The new generated glyphs amend
the architecture's LEXTER-D89, so they are recorded there, as
LEXTER-DRAFT-cell-model-D20: positions 7 and 8 hold the outlined block's
halves, and a line glyph is a position 8–63 whose flags are not 0.

### LEXTER-DRAFT-overlay-list-log-D5 — A glyph cursor takes the colour of the text beneath it

**Status:** Implemented

**Context:** LEXTER-O86 asks what colour the underline, bar, and hollow
cursors are without a cursor colour from OSC 12, which this phase does not
build (LEXTER-D143).

**Decision:** A glyph cursor is drawn in the cell's own swatch and its
topmost layer's ink slot, the colour of the text beneath it, or in slot 1,
the foreground, over a cell with no layer. Over reverse video it takes the
text's colour there.

**Alternatives:**
- The terminal's default foreground, from the default swatch of its table.
  Not chosen: one colour everywhere, but it can vanish against text or a
  background of that colour.

### LEXTER-DRAFT-overlay-list-log-D6 — DECSCUSR 0 restores the cursor the profile configures

**Status:** Implemented

**Context:** LEXTER-O87 asks what DECSCUSR 0 chooses. Programs such as vim
and fish send it on leaving, to give the cursor back.

**Decision:** The profile has two settings, `cursor-style` and
`cursor-blink`, by default a steady block, as the cursor was before. A
terminal starts with the cursor they give, and DECSCUSR 0 and RIS restore
it, as kitty, Alacritty, and WezTerm do.

**Alternatives:**
- xterm's reading, 0 as 1, the blinking block. Not chosen: a program that
  resets the cursor on leaving would undo the user's choice.

### LEXTER-DRAFT-overlay-list-log-D7 — A pane has the focus only while its window does

**Status:** Implemented

**Context:** LEXTER-D144 draws the hollow block in a pane without focus. A
standalone terminal has one pane, always its workspace's focused pane, so
its cursor would never show that the window has lost the keyboard.

**Decision:** A pane has the focus when it is its workspace's focused pane
and its window has the keyboard, as GLFW's focus callback reports. When the
window loses the focus, every pane's cursor is the hollow block, as
Alacritty's `unfocused_hollow` draws it. A window is taken to have the focus
until it reports otherwise, as a hidden window never does.

**Alternatives:**
- The workspace's focused pane alone. Not chosen: the cursor would show
  where typing goes even while it goes to another application.

### LEXTER-DRAFT-overlay-list-log-D8 — The cell checksum hashes the overlay list from step 3

**Status:** Implemented

**Context:** The plan hashes the overlay list in the cell checksum in step 7
(LEXTER-D108). Removing the interim cursor from the grid in this step
changes every fixture's cell checksum, and hashing the list in step 7 would
change them again.

**Decision:** The overlay part of the cell checksum moves to this step, so
that the fixtures' cell checksums are re-authored once, when the cursor
leaves the grid for the list. Step 7 keeps any new fixtures and the final
checks.

**Alternatives:**
- Hash the list in step 7, as planned. Not chosen: every cell checksum would
  be re-authored twice, the first time to a value that hashes no cursor.

### LEXTER-DRAFT-overlay-list-log-D9 — A bar cursor is drawn at a wide character's leading edge only

**Status:** Implemented

**Context:** A cursor over a double-width character is an instance for each
cell (LEXTER-D93). The bar's glyph is a column at the cell's left, so a bar
in each cell would also stand in the middle of the character.

**Decision:** The bar is drawn in a character's first cell alone, at its
leading edge. The underline is drawn in both cells, one line across the
character, and the block copies both.

**Alternatives:**
- A bar in each cell, as the first version drew it. Not chosen: the second
  bar stands inside the character.

Choices made while building:

- **The cursor glyph's position** is found without an atlas: generated
  glyph *k* lies at position *k* in every atlas (LEXTER-D89), so the
  overlays need none to make a cursor.
- **`add-cursor`** makes a cursor of each style: the block's exchanged copy,
  the underline in each cell, the bar in the first, and the hollow block, or
  its halves over a double-width character. `add-glyph-cursor` takes the
  cells to draw in.
- **`add-screen-cursor`** makes nothing while the cursor is hidden, while
  the view is scrolled back into the history, while it lies outside the
  grid, or in the off phase of a blinking cursor; a cursor without focus
  never blinks. The cursor still blinks on the compositor's clock, which
  step 4 replaces with a phase of its own.
- **The flush draws no cursor.** `flush-to-display` neither draws the
  cursor nor builds the cursor's row at every flush, and no longer takes the
  blink phase.
- **A terminal's one cursor.** DECSCUSR and DECSET 12 apply to both of a
  terminal's screens, and the alternate screen starts with the cursor the
  primary has, so a program that leaves the alternate screen leaves the
  cursor it set.
- **A frame when the list changes.** At every tick the compositor builds the
  list from the grid as it stands, flushing first when anything is dirty,
  and draws a frame when the list's bytes differ from those last drawn; a
  moved cursor, or a change of focus, is drawn without a row being dirty.
- **The hollow block's halves** are two narrow generated glyphs, positions 7
  and 8, so the atlas packs no wide entry for them, and each half is read at
  its own position.
- **Test helpers.** `make-test-compositor` and the helpers that read an
  instance move into `tests/helpers.lisp`, since tests in several files use
  them.

### Implementation

- **`src/atlas.lisp`:** the outlined block's halves,
  `src/atlas.lisp:%make-outline-half@1a16348`, at positions 7 and 8, named by
  `+cursor-outline-left-glyph+` and `+cursor-outline-right-glyph+`.
- **`src/overlays.lisp`:** `cursor-glyph` without an atlas, with the
  halves; `src/overlays.lisp:cursor-colour@1a16348`;
  `src/overlays.lisp:add-cursor@1a16348`; `add-glyph-cursor` takes `:cells`.
- **`src/model.lisp`:** `src/model.lisp:add-screen-cursor@1a16348`;
  `set-cursor-blink`;
  `make-screen` takes `:cursor-style`; `flush-to-display` draws no cursor
  and takes no blink phase.
- **`src/grid.lisp`:** `exchange-cell-slots` removed.
- **`src/vt-handler.lisp`:** `src/vt-handler.lisp:handle-decscusr@1a16348`,
  DECSET and DECRST 12, the handler's configured cursor,
  `src/vt-handler.lisp:%set-cursor-shape@1a16348` over both screens, and
  RIS restoring the configured cursor.
- **`src/panes/protocol.lisp`:** the generic `pane-overlays`.
- **`src/panes/profile.lisp`:** the settings `cursor-style` and
  `cursor-blink`.
- **`src/panes/vt-pane.lisp`** and **`src/tn3270-pane/tn3270-pane.lisp`:**
  `pane-overlays` for each; the VT pane starts its handler with the
  profile's cursor.
- **`src/panes/compositor.lisp`:** the overlay list and the copy last
  drawn, `src/panes/compositor.lisp:%build-overlays@1a16348`, the window's
  focus and its callback, a frame
  drawn when the list changes, and the list in compose and capture.
- **`src/test-rig.lisp`:** the overlay list in the cell checksum
  (`src/test-rig.lisp:cell-checksum@1a16348`); the check
  of the shader draws a block cursor where the grid had an exchanged cell.
- **`tools/check-fixtures.lisp`:** the new cell checksums, with the reason.

### Tests

- **Retired:** the grid's two tests of the interim cursor.
- **Changed:** the 3270 pane's test of its build finds its cursor in the
  overlay list, and the grid's test of a cursor on a wide character finds
  the pair untouched.
- **New in `overlays`, 8 tests:**
  - a screen's cursor as an exchanged copy over an untouched grid;
  - its row not built again at each frame;
  - no cursor while hidden, scrolled back, or in its off phase;
  - the hollow block without focus, in either phase;
  - each style over a wide character: the underline in both cells, the bar
    in the first, the hollow block as its halves;
  - a glyph cursor in the colour of the text beneath, reversed, and empty;
  - the focused pane's cursor last in the compositor's list;
  - every cursor hollow in a window without focus.
- **New in `handler`, 5 tests:** DECSCUSR's six styles; DECSET and DECRST
  12; DECSCUSR 0 and RIS restoring the configured cursor; the style across
  the alternate screen; a pane starting with its profile's cursor.
- **New elsewhere:** the outlined block's halves, in `atlas`; the interim
  cursor gone, in `structure`; the cell checksum seeing the cursor, in
  `checksums`.

A bar made to stand in each cell fails the test of wide characters, so it is
not vacuous.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 242 tests and 747 checks:
  739 pass and the same 8 fail.
- **The shader's check** draws a block cursor at the cell that held the
  exchanged one, and compares 12,288 and 49,152 pixels without a difference.
- **The fixtures.** Every pixel checksum holds, in both fonts, on the
  pinned llvmpipe and on the NVIDIA driver: the overlay's block cursor draws
  what the interim cursor drew. Every cell checksum changes, and the windowed
  replay's agrees with the windowless one; the new values are recorded with
  the reason. `tools/check-fixtures.lisp` matches everything on both
  drivers, and every cell checksum with no display.
- **Images.** A terminal's capture at pixel scale 3 in Unifont shows the bar
  after text, the underline across both halves of 一, and, with the window
  unfocused, one hollow box around 一.
- **The demo and the live terminal** run without error, the terminal with a
  host that sets the bar, the blinking underline, and DECSCUSR 0.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 3.

| File | Action | Description |
|---|---|---|
| `src/atlas.lisp` | Modified | The outlined block's halves at positions 7 and 8 |
| `src/overlays.lisp` | Modified | Cursors of each style, and their colour |
| `src/model.lisp` | Modified | A screen's cursor instances; the flush draws no cursor |
| `src/grid.lisp` | Modified | The interim cursor removed |
| `src/vt-handler.lisp` | Modified | DECSCUSR, DECSET 12, and the configured cursor |
| `src/panes/protocol.lisp` | Modified | The `pane-overlays` generic |
| `src/panes/profile.lisp` | Modified | The cursor's settings |
| `src/panes/vt-pane.lisp` | Modified | The VT pane's cursor, and its profile's cursor |
| `src/panes/compositor.lisp` | Modified | The list at each frame, focus, and frames when it changes |
| `src/panes/packages.lisp` | Modified | The new exports |
| `src/tn3270-pane/tn3270-pane.lisp` | Modified | The 3270 pane's cursor |
| `src/packages.lisp` | Modified | The new exports |
| `src/test-rig.lisp` | Modified | The overlay list in the cell checksum |
| `tools/check-fixtures.lisp` | Modified | The re-authored cell checksums |
| `doc/Arch.CellModel.md` | Modified | LEXTER-DRAFT-cell-model-D20, amending LEXTER-D89 |
| `doc/Plan.OverlayList.md` | Modified | The resolutions of LEXTER-O86 and LEXTER-O87 |
| `tests/helpers.lisp` | Modified | Shared helpers moved in |
| `tests/test-overlays.lisp` | Modified | Cursors from screens and from the compositor |
| `tests/test-handler.lisp` | Modified | The cursor's style |
| `tests/test-atlas.lisp` | Modified | The outlined block's halves |
| `tests/test-structure.lisp` | Modified | The interim cursor gone |
| `tests/test-checksums.lisp` | Modified | The cell checksum sees the cursor |
| `tests/test-grid.lisp` | Modified | The interim cursor's tests retired |
| `tests/test-tn3270.lisp` | Modified | The 3270 pane's cursor in the list |
| `tests/test-swatches.lisp` | Modified | A helper moved out |

### Outstanding Work

- **Temporary blinking.** Done in step 4 (the update below).
- **LEXTER-D101** is superseded in practice: its interim cursor is gone.
  Done: the steward marked it superseded (2026-11-21).
- **A cursor colour** from OSC 12, which this phase does not build
  (LEXTER-D143).
- **The Arch's new record,** LEXTER-DRAFT-cell-model-D20, awaits review
  and numbering.
- **Code references.** Done: the update's references are pinned to
  `1a16348`, the commit that holds it.

## Update 2026-11-21 — Step 4: temporary blinking

Step 4 gives each cursor a blink phase of its own: solid while there is
activity, blinking after it, and at rest, shown, once the timeout has passed
(LEXTER-D147, LEXTER-D148).
- **The phase** is a pure function of the time since the pane's last
  activity, the blink interval, and the timeout.
- **Activity** is a key or a character delivered to the pane, the pane
  gaining the focus, or its cursor found elsewhere than at the last frame.
- **By default** a terminal pane's cursor blinks, at intervals of half a
  second, for five seconds after activity.
- **Blinking text** keeps the steady clock.
- **The test rig** draws every cursor at rest, so the fixtures are
  unchanged.

### Problem

After step 3 a blinking cursor blinked on the compositor's steady clock for
as long as it was asked to blink, as the 3270 pane's always did, and a VT
pane's cursor never blinked unless the host asked. A cursor that blinks for
ever draws the eye to a window where no one is working, and one that never
blinks is easy to lose after typing (LEXTER-D147).

### Design Decisions

The decisions are the plan's: LEXTER-D147 and LEXTER-D148. The steward
settled LEXTER-O89 and LEXTER-O90 before this step was built.

### LEXTER-DRAFT-overlay-list-log-D10 — A cursor blinks at half-second intervals for five seconds after activity

**Status:** Implemented

**Context:** LEXTER-O89 asks for the defaults of temporary blinking. The
compositor's interval was half a second, which blinking text also uses.
Alacritty blinks for 5 seconds after activity at intervals of 0.75 seconds,
GTK for 10, and kitty for 15.

**Decision:** Two settings of the profile: `blink-interval`, half a second
by default, the length of a blink phase for blinking text and a blinking
cursor alike; and `cursor-blink-timeout`, 5 seconds by default, how long a
blinking cursor blinks after activity, 0 to blink for ever.

**Alternatives:**
- A timeout of 10 seconds, as GTK has it. Not chosen: the steward asked for
  several seconds of attention, then rest.
- Alacritty's interval of 0.75 seconds with its timeout of 5. Not chosen:
  blinking text would slow with it.

### LEXTER-DRAFT-overlay-list-log-D11 — A terminal pane's cursor blinks by default

**Status:** Implemented

**Context:** LEXTER-O89 also asks whether a VT pane's cursor blinks before a
host asks it to. It did not, so it was easy to lose; with temporary
blinking, a blinking cursor rests a few seconds after activity.

**Decision:** The profile's `cursor-blink` is true by default, so every
terminal pane's cursor calls attention to itself after activity, and then
rests. A host, by DECSCUSR or DECRST 12, or the profile, may still make it
steady.

**Alternatives:**
- A steady cursor unless asked. Not chosen: temporary blinking would serve
  only the hosts that ask for it.

### LEXTER-DRAFT-overlay-list-log-D12 — Keys, the focus, and the cursor's moving are activity

**Status:** Implemented

**Context:** LEXTER-O89 asks what restarts a cursor's blinking. The plan
proposed keys and pastes, the focus, and the cursor's place changing, and
asked whether output that moves the cursor should count.

**Decision:** Three things are activity for a pane:
- a key or a character delivered to it;
- its gaining the focus, by the focus moving to it or its window regaining
  the keyboard;
- its cursor found at another place than at the last frame, whoever moved
  it.

Output that streams keeps the cursor solid, and it blinks once the output
stops; a program that moves the cursor and returns it before the frame, as
`top` redraws, does not count.

**Alternatives:**
- The user's own actions alone, leaving out the host's moving the cursor.
  Not chosen: the steward counts the host's moving it, which shows that
  output has stopped.

### LEXTER-DRAFT-overlay-list-log-D13 — Blinking text keeps blinking when the cursor rests

**Status:** Implemented

**Context:** LEXTER-O90 asks whether blinking text stops when the cursor
rests, as kitty stops it.

**Decision:** Blinking text keeps the steady clock, as LEXTER-D94 and
LEXTER-D148 have it. SGR 5 is the host's request, which a resting cursor
does not change.

**Alternatives:**
- Stop blinking text with the cursor, as kitty does. Not chosen: a window at
  rest would be wholly still, at the cost of what the host asked for.

Choices made while building:

- **The phase.** `cursor-phase-on-p` gives whether a cursor is shown, from
  the seconds since its pane's last activity: shown in even intervals,
  hidden in odd ones, and shown once the timeout has passed. A pane with no
  activity yet, or an activity in the future, is shown.
- **The state is the compositor's.** It keeps each pane's last activity by
  its clock, the time of its last tick, and each pane's cursor place at the
  last frame, from the new pane generic `pane-cursor-place`, and the pane
  that last held the focus. A cursor first drawn is found at a new place, so
  a terminal's cursor blinks for the timeout after it opens.
- **Keys and characters.** The compositor records activity as it delivers a
  key press or repeat, or a character, to the focused pane. Lexter has no
  paste yet; a paste will count when it is built.
- **A fixed phase.** `compositor-compose` and `compositor-capture`, which
  the cell checksum and the test rig use, draw every cursor shown and record
  no activity, so a capture never depends on the time.
- **Settings by name.** The interval is named `blink-interval`, not
  `cursor-blink-interval`, since it serves blinking text as well; the
  compositor's slot of that name is removed, and its steady clock reads the
  setting. `*cursor-blink-on*`, which no reader used since step 3, is
  removed.
- **Frames.** A cursor's change of phase changes the overlay list, which
  draws a frame (step 3). The steady clock of blinking text still draws a
  frame at each of its changes, whether or not anything blinks; drawing only
  what a clock damages is partial redraw, Phase 6 of the cell-model plan.

### Implementation

- **`src/overlays.lisp`:** `src/overlays.lisp:cursor-phase-on-p@f7da87d`.
- **`src/panes/profile.lisp`:** `cursor-blink` true by default; the
  settings `blink-interval` and `cursor-blink-timeout`.
- **`src/panes/protocol.lisp`:** the generic
  `src/panes/protocol.lisp:pane-cursor-place@f7da87d`, with
  methods for the VT pane and the 3270 pane.
- **`src/panes/compositor.lisp`:** each pane's activity and cursor place,
  and the focus's holder;
  `src/panes/compositor.lisp:note-cursor-activity@f7da87d`,
  `src/panes/compositor.lisp:%note-pane-activity@f7da87d`,
  `src/panes/compositor.lisp:%cursor-blink-on@f7da87d`, and
  `src/panes/compositor.lisp:%build-overlays@f7da87d` with each pane's
  phase or a fixed one; `compositor-build-overlays`; activity at keys and
  characters;
  the steady clock read from `blink-interval`.
- **`src/panes/vt-pane.lisp`** and **`src/tn3270-pane/tn3270-pane.lisp`:**
  `pane-cursor-place`; `*cursor-blink-on*` removed.

### Tests

New in `overlays`, 7 tests:
- the phase: shown, hidden, and at rest after the timeout, or for ever;
- a new cursor blinking, then resting, beside a hollow block that never
  blinks;
- typing keeping the cursor solid, and its blinking once typing stops;
- a cursor that moves restarting its blinking, and one moved and returned
  before the frame leaving it at rest;
- gaining the focus restarting the blinking, by the focus or the window;
- a steady cursor never blinking;
- the defaults: blinking, half a second, five seconds.

A phase made to blink for ever fails three of them, the test of the phase
among them, and a cursor place that never changes fails the test of moving,
so neither is vacuous.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 249 tests and 782 checks:
  774 pass and the same 8 fail.
- **The live frame loop.** A hidden terminal driven tick by tick for eight
  seconds, its host printing at the start, shows its cursor, hides it at
  0.53, 1.54, 2.54, and 3.53 seconds, shows it between, and from 5.04
  seconds rests it shown.
- **The fixtures.** The test rig draws every cursor at rest, so every
  checksum is unchanged: `tools/check-fixtures.lisp` matches everything on
  the pinned llvmpipe and on the NVIDIA driver, and every cell checksum with
  no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 4.

| File | Action | Description |
|---|---|---|
| `src/overlays.lisp` | Modified | The cursor's blink phase |
| `src/panes/compositor.lisp` | Modified | Activity, each pane's phase, and the fixed phase of captures |
| `src/panes/profile.lisp` | Modified | The blinking settings and their defaults |
| `src/panes/protocol.lisp` | Modified | The `pane-cursor-place` generic |
| `src/panes/vt-pane.lisp` | Modified | The VT pane's cursor place |
| `src/tn3270-pane/tn3270-pane.lisp` | Modified | The 3270 pane's cursor place |
| `src/panes/packages.lisp` | Modified | The new exports |
| `src/packages.lisp` | Modified | The phase's export |
| `doc/Plan.OverlayList.md` | Modified | The resolutions of LEXTER-O89 and LEXTER-O90 |
| `tests/test-overlays.lisp` | Modified | Temporary blinking |

### Outstanding Work

- **Paste** as activity, when Lexter has a paste.
- **The steady clock's frames,** drawn at every change of blinking text's
  phase whether or not anything blinks, until partial redraw.
- **Code references.** Done: the update's references are pinned to
  `f7da87d`, the commit that holds it.

## Update 2026-11-21 — Step 5: damage

Step 5 builds the planner of the damage that the overlay list does
(LEXTER-D145). `plan-overlay-damage` compares the list a reader takes with
the one it took before, a copy of which the reader keeps in an
`overlay-damage-state`. It gives, as runs of rows, the rows beneath every
instance in one list and not the other, byte for byte. Nothing calls it yet:
partial redraw, Phase 6 of the cell-model plan, will.

### Problem

Until partial redraw, every frame redraws every row, so a cursor that moves
or blinks costs nothing more. Partial redraw redraws only damaged rows, and a
row is damaged when an overlay instance over it is added, moved, removed, or
changed (LEXTER-D113). The list is built afresh at each frame (step 3), so
its instances have no identity from one frame to the next by which a change
could be told.

### Design Decisions

The decision is the plan's: LEXTER-D145. The steward settled three more
before this step was built.

### LEXTER-DRAFT-overlay-list-log-D14 — The damage is runs of rows

**Status:** Implemented

**Context:** LEXTER-D113 and LEXTER-D145 speak of damaged rows, and the grid
is uploaded and redrawn by row.

**Decision:** The planner gives runs of damaged rows, each as its first row
and a count, as `plan-record-uploads` gives the rows to upload. An instance
placed in pixels damages every row it overlaps, and rows beyond the grid are
not counted.

**Alternatives:**
- Each damaged row with the columns its instances cover, so that partial
  redraw could redraw rectangles. Not chosen: finer than anything the grid's
  redraw asks for.

### LEXTER-DRAFT-overlay-list-log-D15 — Instances are matched by their bytes

**Status:** Implemented

**Context:** The compositor builds the list afresh at each frame
(LEXTER-DRAFT-overlay-list-log-D1), so an instance's place in the list says
nothing of what it was in the frame before.

**Decision:** An instance in one list and not the other, byte for byte,
counting repeats, has been added, moved, removed, or changed, and damages
its rows; one in both damages nothing, wherever it stands in each list.

**Alternatives:**
- Compare the lists place by place. Not chosen: removing one instance would
  damage the rows of every instance after it, as each moves up a place.

### LEXTER-DRAFT-overlay-list-log-D16 — The planner is built now, and called from Phase 6

**Status:** Implemented

**Context:** Partial redraw consumes the damage (LEXTER-D145); until then
every frame redraws every row.

**Decision:** This step builds the planner, the state each reader keeps,
and tests that need no GL. Nothing calls the planner at each frame until
partial redraw.

**Alternatives:**
- The renderer computes the damage at every frame, ready for Phase 6. Not
  chosen: work done at every frame that nothing reads.

Choices made while building:

- **The state** is a copy of the instances the reader last took. The
  planner counts the old instances by their bytes in a table, and each new
  instance cancels one of its equals; what is left on either side is
  damage.
- **The rows an instance covers.** One placed in cells covers its row; one
  placed in pixels covers the rows from its top to its bottom pixel, a cell
  high, clipped to the grid.
- **No GL,** like the plan of record uploads, so it is tested in the suite.

### Implementation

- **`src/overlays.lisp`:** `src/overlays.lisp:overlay-damage-state@f00d38b`,
  `src/overlays.lisp:%instance-rows@f00d38b`, and
  `src/overlays.lisp:plan-overlay-damage@f00d38b`.
- **`src/packages.lisp`:** the planner's exports.

### Tests

New in `overlays`, 6 tests:
- a list first taken damaging the rows under it, and taken again nothing;
- a moved instance damaging its old and new rows;
- an instance that moves up the list but not on the screen damaging
  nothing;
- a changed instance damaging its row, and a removed repeat its row;
- an instance in pixels damaging every row it overlaps, clipped to the grid;
- two readers each keeping its own copy.

A planner made to compare the lists place by place fails the third, so it
is not vacuous.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 255 tests and 791 checks:
  783 pass and the same 8 fail.
- **The fixtures.** Nothing is drawn differently: `tools/check-fixtures.lisp`
  matches everything on the pinned llvmpipe and on the NVIDIA driver, and
  every cell checksum with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 5.

| File | Action | Description |
|---|---|---|
| `src/overlays.lisp` | Modified | The planner of overlay damage |
| `src/packages.lisp` | Modified | The planner's exports |
| `tests/test-overlays.lisp` | Modified | Damage |

### Outstanding Work

- **Partial redraw,** which calls the planner, with the plan of record
  uploads and the clock masks (Phase 6 of the cell-model plan).
- **Code references.** Done: the update's references are pinned to
  `f00d38b`, the commit that holds it.

## Update 2026-11-21 — Step 6: highlights

Step 6 draws highlights from the overlay list, without touching the grid
(LEXTER-D115, LEXTER-D142). `add-highlight` covers a run of cells, from a
start to an end, wrapping between a left and a right column. Each cell is a
fill in a highlight colour, with a copy of the cell's glyphs over it in
their own colours. No selection calls it yet; a selection feature will.

### Problem

The cell-model plan has selection highlighting drawn by overlay instances
over the selected cells, and costs no bits of the record (LEXTER-D115).
After step 5, the overlay list could draw cursors, but nothing could
highlight a run of cells.

### Design Decisions

The decisions are the plan's: LEXTER-D115 and LEXTER-D142. The steward
settled LEXTER-O88 and the edges of a run before this step was built.

### LEXTER-DRAFT-overlay-list-log-D17 — A highlighted cell is a fill under its own text

**Status:** Implemented

**Context:** LEXTER-O88 asks how a highlighted cell looks. A cell's colours
are its swatch's four slots in its palette slot, so drawing its text in its
own colours over a highlight colour in one instance would need a swatch of
the highlight and the cell's colours, interned for every combination.

**Decision:** A highlighted cell is two instances: a fill, a record with no
glyphs in the background slot of a highlight swatch the caller gives,
drawing its background; then a copy of the cell, drawing its glyphs alone,
in the cell's own swatch and palette slot. A cell with no glyphs is the fill
alone. The caller chooses the colour, which the selection feature can make
a setting.

**Alternatives:**
- Reverse video: the cell copied with its background and topmost ink
  exchanged, as the block cursor is, one instance a cell. Not chosen: a
  highlight would look like a run of block cursors.

### LEXTER-DRAFT-overlay-list-log-D18 — A run wraps within bounds and takes wide characters whole

**Status:** Implemented

**Context:** A selection runs from where it starts to where it ends,
wrapping across rows, within the pane that holds it, and may begin or end
on either half of a double-width character.

**Decision:** A run wraps from a right column to a left column at each
row's end, the bounds the caller gives, by default the grid's, and runs
from its start to its end inclusive, whichever is given first. A
double-width character half inside the run is highlighted whole, both
halves, as a cursor covers it (LEXTER-D93).

**Alternatives:**
- Exactly the cells from the start to the end, across the whole grid. Not
  chosen: a selection in a pane would run on into its neighbour, and half a
  wide character would be highlighted.

Choices made while building:

- **`highlight-columns`** gives the columns a run covers in a row, so that a
  caller, such as a selection's copying, can find the same cells the
  highlight draws.
- **The fill's palette slot** is the caller's, by default slot 0, the
  default palette, in which a swatch of the display's table is drawn.
- **Order.** The fill comes before the copy in the list, so the copy's
  glyphs are drawn over it; the compositor's order puts a pane's highlight
  before its cursor when panes report both.

### Implementation

- **`src/overlays.lisp`:** `src/overlays.lisp:highlight-columns@b890d45` and
  `src/overlays.lisp:add-highlight@b890d45`.
- **`src/packages.lisp`:** their exports.
- **`src/test-rig.lisp`:**
  `src/test-rig.lisp:%record-drawing-overlays@b890d45` adds a highlight
  across the end of one row and the start of the next.

### Tests

New in `overlays`, 4 tests:
- a highlighted cell as a fill, then a copy of its record that draws no
  background;
- an empty cell highlighted by its fill alone;
- a run wrapping between its bounds, the same whichever end is given
  first;
- a run taking a wide character whole at both ends.

### Verification

- **The suite.** `(asdf:test-system :lexter)` runs 259 tests and 802 checks:
  794 pass and the same 8 fail.
- **The pass.** `check-record-drawing`, with the highlight in its list,
  compares 12,288 and 49,152 pixels without a difference, on the NVIDIA
  driver and on llvmpipe.
- **An image** at pixel scale 3 in Unifont shows a highlight running from
  the middle of one row to its right bound, red text keeping its colour over
  the fill, the next row from its left bound to a wide character it ends
  half inside, taken whole, and a block cursor drawn as before.
- **The fixtures** are unchanged: `tools/check-fixtures.lisp` matches
  everything on the pinned llvmpipe and on the NVIDIA driver, and every cell
  checksum with no display.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 6.

| File | Action | Description |
|---|---|---|
| `src/overlays.lisp` | Modified | Highlights |
| `src/packages.lisp` | Modified | Their exports |
| `src/test-rig.lisp` | Modified | A highlight in the check of the pass |
| `doc/Plan.OverlayList.md` | Modified | The resolution of LEXTER-O88 |
| `tests/test-overlays.lisp` | Modified | Highlights |

### Outstanding Work

- **Selection,** which would call the highlight, copy from the text grid,
  and set the highlight's colour (LEXTER-D142).
- **Code references.** Done: the update's references are pinned to
  `b890d45`, the commit that holds it.

## Update 2026-11-21 — Step 7: the fixtures

Step 7 adds four fixtures of the overlay list's cursors, and checks the
fixtures once more on the pinned llvmpipe. The plan's other part of this
step, hashing the overlay list in the cell checksum and re-authoring the
cell checksums, was done in step 3 (LEXTER-DRAFT-overlay-list-log-D8).
There are now nine fixtures, each checked in two fonts, in order and in
reverse, by its cell checksum and its pixel checksum.

### Problem

The five fixtures of Phases 2 and 3 show the block cursor alone, at the end
of their text, so no fixture held what Phase 4 draws new:
- a glyph cursor in the colour of the text beneath;
- a cursor on a double-width character;
- the bar at a wide character's leading edge;
- the one cell where the overlay's block cursor and the interim cursor
  differ, a cell with no glyphs and background slot 1.

### Design Decisions

The plan's decision is LEXTER-D108. The steward chose the fixtures before
this step was built.

### LEXTER-DRAFT-overlay-list-log-D19 — Four fixtures hold the cursors Phase 4 draws new

**Status:** Implemented

**Context:** A fixture captures one terminal's state, so each cursor that a
fixture is to hold needs one of its own. A host reaches a cursor's style
through DECSCUSR, but not the focus of the window, so the hollow block is
not reached by a blob alone.

**Decision:** Four fixtures, written from byte streams as the first five
were:
- `underline`: red text, the cursor moved back onto it, and DECSCUSR 4;
- `bar-wide`: ideographs, the cursor on the right half of one, and DECSCUSR
  6;
- `block-wide`: ideographs, the block cursor on the right half of one;
- `reverse-blank`: reversed invisible text, the cursor on a cell of it.

**Alternatives:**
- A hidden cursor, by DECTCEM. Not chosen: the suite's test of the cell
  checksum already shows that hiding the cursor changes it.
- The hollow block over a wide character, replayed with the window treated
  as unfocused through an option of the fixture's configuration. Not chosen:
  the suite and the images of steps 3 and 6 cover it, without an option the
  host cannot reach.

Choices made while building:

- **A reversed blank with no glyphs.** A reversed space is built with the
  font's space glyph, a layer, so the block cursor exchanges its slots as
  the interim cursor did. Invisible text is built with no glyphs, so
  reversed invisible text gives the cell with no layers and background slot
  1, whose copy LEXTER-D93 draws in slot 0, and the interim cursor drew
  unchanged.
- **Authored on the pinned driver.** The pixel checksums were taken under
  Xvfb on llvmpipe, and agree with the NVIDIA driver's; the cell checksums
  were taken with no display, and agree with the windowed replay's.
- **Recorded in the tool.** The fixtures' bytes are described in the header
  of `tools/check-fixtures.lisp`, beside the first five.

### The fixtures, examined

Each new fixture was drawn and enlarged, in Terminus and in Unifont:
- `underline`: a red underline under the e of "red", the colour of the text
  beneath (LEXTER-DRAFT-overlay-list-log-D5);
- `bar-wide`: one bar, at the leading edge of 二, and none inside it
  (LEXTER-DRAFT-overlay-list-log-D9); Terminus, which has no ideographs,
  draws the "no glyph" glyph in their cells, and the bar beside the same
  half;
- `block-wide`: a block over both halves of 一 (LEXTER-D93);
- `reverse-blank`: the reversed cells grey, and the cursor's cell black,
  slot 0, where the interim cursor would have drawn it grey, so that the
  cursor could not be seen.

### Implementation

- **`tests/fixtures/`:** `underline.ptyb`, `bar-wide.ptyb`,
  `block-wide.ptyb`, and `reverse-blank.ptyb`, new.
- **`tools/check-fixtures.lisp`:** their checksums in both fonts, and their
  descriptions (`tools/check-fixtures.lisp@1937b57`).

### Tests

The suite is unchanged. The fixtures' tool checks 72 checksums: nine
fixtures, in two fonts, in two orders, by cell and by pixel.

### Verification

- **The fixtures.** `tools/check-fixtures.lisp` matches every checksum and
  GPU store under Xvfb on the pinned llvmpipe and on the NVIDIA driver, and
  every cell checksum with no display.
- **The suite.** `(asdf:test-system :lexter)` runs 259 tests and 802 checks:
  794 pass and the same 8 fail.
- **The pass.** `check-record-drawing` compares 12,288 and 49,152 pixels
  without a difference, on the NVIDIA driver and on llvmpipe.
- **The demo and the live terminal** run without error.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before.

### Files

Table: Files changed by step 7.

| File | Action | Description |
|---|---|---|
| `tests/fixtures/underline.ptyb` | **New** | The underline cursor over red text |
| `tests/fixtures/bar-wide.ptyb` | **New** | The bar on the right half of an ideograph |
| `tests/fixtures/block-wide.ptyb` | **New** | The block cursor on an ideograph |
| `tests/fixtures/reverse-blank.ptyb` | **New** | The block cursor on reversed invisible text |
| `tools/check-fixtures.lisp` | Modified | The new fixtures' checksums and descriptions |

### Outstanding Work

- **The CPU renderer's pixel checksums** beside the GPU's, with Phase 5
  (LEXTER-D112).
- **Code references.** Done: the update's references are pinned to
  `1937b57`, the commit that holds it.

## Update 2026-11-21 — Step 8: the phase complete

Phase 4 is built. Every cursor Lexter draws is an overlay instance, drawn by
a second pass of the grid's own program over the composed grid, and no
cursor is written into the grid any longer (LEXTER-D105, LEXTER-D93):
- the block cursor, a copy of the cell beneath it with its slots exchanged;
- the underline and bar cursors, glyphs in the colour of the text beneath;
- the hollow block, in a pane or window without focus.

A host chooses the cursor's style and blinking. A blinking cursor blinks for
a while after activity and then rests. Highlights are drawn from the same
list, and the rows its changes damage are planned for partial redraw. This
update sums up the phase for review. It changes no code; the final
verification below is on `1937b57`, the commit of step 7.

### What the phase built

Table: Phase 4's parts, as its plan gives them, the decisions behind them,
and the steps that built them.

| Part | Decisions | Step |
|---|---|---|
| The overlay instance, a record and its placement, declared as a manifest; the overlay list | LEXTER-D93, LEXTER-D130, LEXTER-DRAFT-overlay-list-log-D1, LEXTER-DRAFT-overlay-list-log-D2 | 1 |
| The overlay pass, the grid's program drawing the list in a second call, checked against the reference on both drivers | LEXTER-D93, LEXTER-D110, LEXTER-D146, LEXTER-DRAFT-overlay-list-log-D3, LEXTER-DRAFT-overlay-list-log-D4 | 2 |
| Every cursor from the list, in the colour of the text beneath, and the interim cursor removed | LEXTER-D93, LEXTER-DRAFT-overlay-list-log-D5, LEXTER-DRAFT-overlay-list-log-D9 | 3 |
| DECSCUSR, DECSET 12, and the cursor the profile configures | LEXTER-D143, LEXTER-DRAFT-overlay-list-log-D6 | 3 |
| The hollow block without focus, of the pane or of the window, and its halves over a double-width character | LEXTER-D144, LEXTER-DRAFT-cell-model-D20, LEXTER-DRAFT-overlay-list-log-D7 | 3 |
| The overlay list in the cell checksum, and the cell checksums re-authored | LEXTER-D108, LEXTER-DRAFT-overlay-list-log-D8 | 3 |
| Temporary blinking, on the cursor's own phase | LEXTER-D147, LEXTER-D148, LEXTER-DRAFT-overlay-list-log-D10 to LEXTER-DRAFT-overlay-list-log-D13 | 4 |
| The planner of overlay damage | LEXTER-D145, LEXTER-DRAFT-overlay-list-log-D14 to LEXTER-DRAFT-overlay-list-log-D16 | 5 |
| Highlights over runs of cells | LEXTER-D115, LEXTER-D142, LEXTER-DRAFT-overlay-list-log-D17, LEXTER-DRAFT-overlay-list-log-D18 | 6 |
| Four fixtures of the cursors | LEXTER-D108, LEXTER-D112, LEXTER-DRAFT-overlay-list-log-D19 | 7 |

Each of the plan's goals is met. The pixel checksums that the plan expected
to hold through the move to overlays held, in every fixture and both fonts,
and the one cell where the overlay's block cursor and the interim cursor
differ is now held by a fixture of its own.

### Departures from the plan

Where the phase builds more than the plan says, builds it otherwise, or
defers a part:

- **The cell checksum's overlays came in step 3,** not step 7, so that the
  fixtures' cell checksums were re-authored once
  (LEXTER-DRAFT-overlay-list-log-D8).
- **The architecture is amended.** The hollow block over a double-width
  character draws the outlined block's halves, generated glyphs 7 and 8,
  and a line glyph is a position 8–63 whose flags are not 0
  (LEXTER-DRAFT-cell-model-D20, amending LEXTER-D89).
- **The window's focus** counts as well as the pane's: every cursor of a
  window that has lost the keyboard is the hollow block
  (LEXTER-DRAFT-overlay-list-log-D7).
- **The bar** is drawn at a double-width character's leading edge only
  (LEXTER-DRAFT-overlay-list-log-D9), which the plan did not foresee.
- **Activity** counts the cursor's moving by the host, which the plan
  thought might be left out (LEXTER-DRAFT-overlay-list-log-D12). A paste is
  not activity yet, as Lexter has no paste.
- **A terminal pane's cursor blinks by default**
  (LEXTER-DRAFT-overlay-list-log-D11), where it never blinked before
  unless the host asked.
- **The interval** is named `blink-interval`, as it serves blinking text as
  well as the cursor.
- **Double-size lines.** A cursor on a character of a double-size line is
  not yet the four instances LEXTER-D93 gives it, as no writer sets line
  sizes (LEXTER-D114).
- **Deferred, as the plan has it:** the time uniform and animated overlays,
  until an overlay animates; the damage's consumer, partial redraw; a
  cursor colour from OSC 12; selection; and hyperlinks lit by the pointer
  (LEXTER-D142, LEXTER-D143, LEXTER-D145).

### Questions and findings settled

- **The plan's open questions,** LEXTER-O84 to LEXTER-O90, are each
  resolved in the plan, at the steward's direction, with the step that
  built the answer.
- **LEXTER-D101,** the interim cursor, is superseded, as the steward marked
  it, now that it is removed.
- **LEXTER-O60,** how the block cursor learns the cell beneath it, settled
  by LEXTER-D93 before the phase, is now built.
- **LEXTER-O27,** of the critique of the first edition's data structures
  ([LEXTER-0014](Eval.Critique.DataStructures1e.md)), was resolved after
  Phase 3 with the interim cursor keeping a cell's layers until Phase 4
  drew it as an overlay. Phase 4 has drawn it so.
- **Left open:** the architecture's LEXTER-O45, how the block cursor is
  drawn over a tile cell, waits for tiles.

### Decision records

The steward settled 19 decisions as the steps were built, each before its
step, and each is a record in its step's update, with status Proposed for
the steward to accept in review. The architecture's
LEXTER-DRAFT-cell-model-D20 is a twentieth, recorded in the architecture,
as it amends LEXTER-D89.

Table: The phase's decision records, by step.

| Record | Step | Decision |
|---|---|---|
| LEXTER-DRAFT-overlay-list-log-D1 | 1 | The compositor builds one overlay list at each frame |
| LEXTER-DRAFT-overlay-list-log-D2 | 1 | The list holds 48-byte instances, as LEXTER-D93 lays them out |
| LEXTER-DRAFT-overlay-list-log-D3 | 2 | The grid and the overlay list share one program |
| LEXTER-DRAFT-overlay-list-log-D4 | 2 | The overlay list is uploaded whole at every frame |
| LEXTER-DRAFT-overlay-list-log-D5 | 3 | A glyph cursor takes the colour of the text beneath it |
| LEXTER-DRAFT-overlay-list-log-D6 | 3 | DECSCUSR 0 restores the cursor the profile configures |
| LEXTER-DRAFT-overlay-list-log-D7 | 3 | A pane has the focus only while its window does |
| LEXTER-DRAFT-overlay-list-log-D8 | 3 | The cell checksum hashes the overlay list from step 3 |
| LEXTER-DRAFT-overlay-list-log-D9 | 3 | A bar cursor is drawn at a wide character's leading edge only |
| LEXTER-DRAFT-cell-model-D20 | 3 | The outlined block has halves at positions 7 and 8 |
| LEXTER-DRAFT-overlay-list-log-D10 | 4 | A cursor blinks at half-second intervals for five seconds after activity |
| LEXTER-DRAFT-overlay-list-log-D11 | 4 | A terminal pane's cursor blinks by default |
| LEXTER-DRAFT-overlay-list-log-D12 | 4 | Keys, the focus, and the cursor's moving are activity |
| LEXTER-DRAFT-overlay-list-log-D13 | 4 | Blinking text keeps blinking when the cursor rests |
| LEXTER-DRAFT-overlay-list-log-D14 | 5 | The damage is runs of rows |
| LEXTER-DRAFT-overlay-list-log-D15 | 5 | Instances are matched by their bytes |
| LEXTER-DRAFT-overlay-list-log-D16 | 5 | The planner is built now, and called from Phase 6 |
| LEXTER-DRAFT-overlay-list-log-D17 | 6 | A highlighted cell is a fill under its own text |
| LEXTER-DRAFT-overlay-list-log-D18 | 6 | A run wraps within bounds and takes wide characters whole |
| LEXTER-DRAFT-overlay-list-log-D19 | 7 | Four fixtures hold the cursors Phase 4 draws new |

The alternatives of each record are those the steward was offered, with
two exceptions. LEXTER-DRAFT-overlay-list-log-D9's alternative is the code
as it stood, a bar in each cell. LEXTER-DRAFT-overlay-list-log-D19's reasons
for the fixtures not chosen were not given, and are written from this Log's
account.

### Verification

The final verification is on `1937b57`, the code of step 7, which step 8
leaves unchanged:

- **The suite.** `(asdf:test-system :lexter)` runs 259 tests and 802 checks:
  794 pass and 8 fail. The failures are the reproduction tests of the
  terminal-fixes plan's LEXTER-D72, LEXTER-D73, and LEXTER-D74, as before
  the phase.
- **The fixtures.** `tools/check-fixtures.lisp` matches all nine fixtures'
  cell checksums, pixel checksums, and GPU stores, in both fonts and both
  orders, under Xvfb on the pinned llvmpipe and on the NVIDIA driver, and
  every cell checksum with no display.
- **The pass.** `check-record-drawing`, its grid and its overlay list,
  compares 12,288 pixels at pixel scale 1 and 49,152 at scale 2 without a
  difference, on the NVIDIA driver and on llvmpipe.
- **The live frame loop.** A hidden terminal driven tick by tick blinks its
  cursor at half-second intervals after its host prints, and from five
  seconds on rests it shown.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Loading.** Every system loads with the same style warnings as before
  the phase.

Table: The suite's growth through Phase 4.

| After step | Tests | Checks | Passing |
|---|---|---|---|
| Phase 3 | 220 | 664 | 656 |
| 1 | 228 | 698 | 690 |
| 3 | 242 | 747 | 739 |
| 4 | 249 | 782 | 774 |
| 5 | 255 | 791 | 783 |
| 6 | 259 | 802 | 794 |

### Files

Table: Files changed by step 8.

| File | Action | Description |
|---|---|---|
| `doc/Log.OverlayList.md` | Modified | The abstract; earlier outstanding items brought up to date; this summary |

### Outstanding Work

All that the phase leaves, by where it goes.

**Phase 5, the CPU renderer:**
- overlays drawn by the CPU renderer, from the shader's reference;
- both renderers' pixel checksums compared for each fixture
  (LEXTER-D112).

**Phase 6, partial redraw:**
- the overlay damage planned in step 5 consumed, with the plan of record
  uploads and the clock masks (LEXTER-D145);
- frames drawn at blinking text's changes of phase only where something
  blinks.

**Not yet built:**
- selection, which would draw its highlight with `add-highlight`, copy from
  the text grid, and set the highlight's colour (LEXTER-D142);
- a cursor colour from OSC 12 (LEXTER-D143);
- hyperlinks lit by the pointer, with OSC 8;
- the time uniform and animated overlays (LEXTER-D145);
- a paste, which would count as activity;
- a cursor on a double-size line as four instances (LEXTER-D114);
- the block cursor over a tile cell (LEXTER-O45).

**The steward's:**
- accepting or revising LEXTER-DRAFT-overlay-list-log-D1 to
  LEXTER-DRAFT-overlay-list-log-D19, and this Log's review and numbering;
- reviewing and numbering the architecture's LEXTER-DRAFT-cell-model-D20.

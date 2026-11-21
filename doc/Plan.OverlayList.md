---
id:            LEXTER-0027
title:         "The Overlay List (Phase 4): Development Plan"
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
  session:     "Phase 4 plan: the overlay list, cursors, and temporary blinking (2026-11-21); LEXTER-O84 resolved with step 1, LEXTER-O85 with step 2, LEXTER-O86 and LEXTER-O87 with step 3, LEXTER-O89 and LEXTER-O90 with step 4, LEXTER-O88 with step 6 (2026-11-21)"
relates-to:
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-DRAFT-dense-cell-model
  - LEXTER-0014
decisions:
  - LEXTER-D142
  - LEXTER-D143
  - LEXTER-D144
  - LEXTER-D145
  - LEXTER-D146
  - LEXTER-D147
  - LEXTER-D148
open-questions:
  - LEXTER-O84
  - LEXTER-O85
  - LEXTER-O86
  - LEXTER-O87
  - LEXTER-O88
  - LEXTER-O89
  - LEXTER-O90
cites:
  - title:    "Alacritty configuration"
    locator:  "alacritty.org/config-alacritty.html, the [cursor] table: blink_interval, blink_timeout, unfocused_hollow, and style.blinking"
    external: true
  - title:    "kitty configuration"
    locator:  "sw.kovidgoyal.net/kitty/conf/: cursor_blink_interval and cursor_stop_blinking_after"
    external: true
  - title:    "GtkSettings:gtk-cursor-blink-timeout"
    locator:  "docs.gtk.org/gtk3/property.Settings.gtk-cursor-blink-timeout.html"
    external: true
  - title:    "XTerm Control Sequences"
    locator:  "invisible-island.net/xterm/ctlseqs/ctlseqs.html: DECSCUSR (CSI Ps SP q) and DECSET 12"
    external: true
---

# The Overlay List (Phase 4): Development Plan

This document plans Phase 4 of the cell-model revision
([LEXTER-0017](Plan.CellModelRevision.md)): the overlay list of
LEXTER-D105, drawn by a pass of its own over the composed grid, with cursors
as its first use. It assumes the record of the cell-model architecture
([LEXTER-0016](Arch.CellModel.md)) as Phase 3 built it
([LEXTER-DRAFT-dense-cell-model](Log.DenseCellModel.md)), and the overlay
instance that LEXTER-D93 specifies. It adds two things the cell-model plan
does not name: cursor styles that a host can choose, and a cursor that blinks
for a while after activity and then rests solid.

## Problem

Phase 3 left the cursor drawn by an interim rule (LEXTER-D101): the flush
exchanges two slots of the cursor's cell in the composed grid. That rule
draws the right pixels, but:

- **It writes a moment into the model of text.** The grid holds what the
  text looks like; the cursor's exchanged slots are a passing state, which
  LEXTER-D105 keeps apart, in a list of its own.
- **It costs a row every frame.** The flush rebuilds the cursor's row at
  every frame, so that the cursor leaves the cell it left
  (`src/model.lisp:flush-to-display@37d4f6f`), and that row is uploaded
  again whether or not anything changed.
- **Only the block can be drawn.** The model has a cursor style
  (`src/model.lisp:set-cursor-style@37d4f6f`), but nothing draws it, and
  the handler parses neither DECSCUSR, which chooses the style, nor DECSET
  12, which starts and stops blinking. A host such as vim, which asks for a
  bar in insert mode, is ignored.
- **Every pane's cursor looks the same,** so the focused pane cannot be told
  from the others by its cursor.
- **Blinking is all or nothing.** A VT pane's cursor never blinks, since
  DECSET 12 is not parsed, and the 3270 pane's blinks for as long as the
  window is open (`src/tn3270/screen.lisp:make-tn3270-screen@37d4f6f`). A
  cursor that blinks forever draws the eye to a window where no one is
  working, and one that never blinks is easy to lose after typing.
- **Nothing can be highlighted** without rewriting the cells beneath.

## Goals

- Draw an overlay list of LEXTER-D93's instances in one instanced pass after
  the grid, decoded as the grid's records are, and checked pixel for pixel
  against a reference on the NVIDIA driver and on llvmpipe.
- Draw every cursor from the overlay list: the block as a transformed copy
  of the cell beneath it, the underline and bar as glyphs, and the hollow
  block for panes without focus; and remove LEXTER-D101's exchanged slots.
- Let a host choose the cursor's style and blinking, as xterm defines them.
- Blink the cursor after activity, for a while, and then rest it solid.
- Draw highlights over runs of cells from the overlay list, without
  touching the grid.
- Record the rows that overlay changes damage, for partial redraw.
- Keep the fixtures' two checksums meaningful: the cell checksum hashes the
  overlay list with the grid (LEXTER-D108), and the pixel checksums, which
  the move to overlays should not change, are checked to hold.

## Settled Decisions

The decisions this phase builds are the architecture's and the cell-model
plan's: LEXTER-D93, LEXTER-D94, LEXTER-D105, LEXTER-D108, LEXTER-D113, and
LEXTER-D115. The steward settled the records below on 2026-11-21, while this
plan was drawn up; an assistant cannot set them Accepted, so they are
Proposed until the plan is reviewed.

### LEXTER-D142 — Phase 4 draws highlights, and builds no selection

**Status:** Accepted

**Context:** The cell-model plan has selection highlighting drawn by
overlay instances over the selected cells, which costs no bits of the record
(LEXTER-D115). Lexter has no selection: nothing selects text with the mouse
or copies it.

**Decision:** Phase 4 builds the drawing of highlights: a function that
covers a run of cells with overlay instances, tested headless and in the
test rig. Selecting with the mouse, and copying from the text grid, are left
to a selection feature of their own.

**Alternatives:**
- Build selection in Phase 4: dragging when the host is not reporting the
  mouse, the highlight, and copying from the text grid with its wide bits and
  soft wraps (LEXTER-D119). Not chosen: it is a feature of its own, beyond
  the overlay list.
- Defer highlights with selection. Not chosen: the highlight is the overlay
  list's second use, and shows that it serves more than cursors.

### LEXTER-D143 — The handler parses DECSCUSR and DECSET 12

**Status:** Accepted

**Context:** The underline and bar cursors are overlay instances of cursor
glyphs (LEXTER-D93, LEXTER-D89), but no host can ask for them: the handler
parses neither DECSCUSR (`CSI Ps SP q`) nor DECSET 12.

**Decision:** The handler parses DECSCUSR, whose values choose the block,
underline, or bar, each blinking or steady, and DECSET and DECRST 12, which
start and stop blinking. Both set the screen's cursor style and blinking.

**Alternatives:**
- Draw the styles, and let only Lisp code choose them. Not chosen: the
  hosts that choose a cursor, such as vim and shells with a vi mode, do so
  by DECSCUSR.
- Also keep a cursor colour, set by OSC 12 and reset by OSC 112. Not chosen
  for this phase; without it a cursor takes its colour as
  LEXTER-O86 settles.

### LEXTER-D144 — A pane without focus shows the hollow block

**Status:** Accepted

**Context:** Every pane draws its cursor alike, so the cursor cannot show
which pane has the keyboard. The atlas holds an outlined block at position 4
(LEXTER-D89), which no writer uses.

**Decision:** The focused pane draws its cursor in its chosen style. Every
other pane draws the outlined block, an instance that does not draw its
background, so the cell beneath shows through it. It does not blink.

**Alternatives:**
- The chosen style in every pane. Not chosen: the focus is not shown.
- No cursor in a pane without focus. Not chosen: the place where typing
  would resume is lost.

### LEXTER-D145 — Overlay damage is planned now and consumed by partial redraw; the time uniform waits

**Status:** Accepted

**Context:** The cell-model plan's Phase 4 marks the rows under a moved,
added, removed, or animated overlay for redraw, and gives animation a time
uniform that the test rig can fix. Until partial redraw (the plan's Phase
6), every frame redraws every row, and nothing animates.

**Decision:** A planner with no GL compares each frame's overlay list with
the last one a reader took, and gives the rows damaged under the old and new
positions of every instance added, moved, removed, or changed, for each
reader, as LEXTER-D113 has readers keep what they took. It is tested
headless; partial redraw consumes it. The time uniform is added with the
first animated overlay.

**Alternatives:**
- The time uniform now, fixed by the test rig though no shader reads it. Not
  chosen: it would be code with no reader.
- Both in Phase 6. Not chosen: the damage of overlays is easiest to get
  right with the overlay list, while its tests are written.

### LEXTER-D146 — An overlay placed in pixels is placed in the font's pixels, scaled as cells are

**Status:** Accepted

**Context:** An overlay instance is placed in cells or in pixels
(LEXTER-D93). The window is drawn at an integer pixel scale.

**Decision:** A position in pixels counts the pixels of the unscaled grid,
the font's, and is multiplied by the pixel scale as cells are. An overlay
placed in pixels lines up with the cells at every scale, and the reference
renderer and the fixtures do not depend on the scale.

**Alternatives:**
- The window's pixels, unscaled. Not chosen: an overlay could sit between
  the grid's scaled pixels, but its position would change with the scale.

### LEXTER-D147 — A blinking cursor blinks for a while after activity, then rests solid

**Status:** Accepted

**Context:** A cursor that blinks forever draws the eye to a window where
no one is working; one that never blinks is easy to lose after a burst of
typing or a jump. Current terminals settle this with a timeout: Alacritty
stops blinking after 5 seconds, GTK 10 seconds after each interaction, and
kitty after 15 seconds without a keystroke (*Alacritty configuration*,
*GtkSettings:gtk-cursor-blink-timeout*, *kitty configuration*). The
steward proposed this behaviour for Lexter.

**Decision:** A cursor whose style or mode asks it to blink is solid while
there is activity, blinks after the activity stops, and rests solid once
the blink timeout has passed since the last activity. The phase is a pure
function of the time since the last activity, the blink interval, and the
timeout (see Temporary Blinking). A steady cursor never blinks, and a
timeout of 0 blinks for ever.

**Alternatives:**
- Blink for as long as blinking is asked for, as today's 3270 pane does. Not
  chosen: it is the distraction this decision removes.
- Stop blinking after a timeout, and never start again. Not chosen: the
  cursor would not call attention to itself after later activity, which is
  when it is lost.

### LEXTER-D148 — The cursor's blink phase is its own, apart from blinking text's

**Status:** Accepted

**Context:** LEXTER-D94 has blinking text share the cursor's blink clock,
"separated later if that proves useful". A cursor that rests solid, and
whose blinking restarts at each keystroke
(LEXTER-D147), can no longer share a clock with text that
blinks steadily.

**Decision:** Blinking text keeps the window's steady clock, as LEXTER-D94
has it. The cursor's phase is computed from the time since its pane's last
activity, at the same interval, so that typing restarts the cursor's
blinking without disturbing the text's.

**Alternatives:**
- One clock, restarted by activity. Not chosen: every keystroke would
  restart the blinking of every blinking cell in the window.
- Stop blinking text with the cursor, as kitty does. Not chosen here; it is
  LEXTER-O90.

## The Overlay Instance and the List

- **The instance** is LEXTER-D93's 48 bytes: a record, then word 8, the
  position, x in bits 0–15 and y in bits 16–31, both signed; word 9, the
  flags, the unit of the position in bit 0 and draws-background in bit 1;
  words 10 and 11 reserved. It is declared as a SpecOps manifest, the next
  of Lexter's binary formats in LEXTER-D130's order, with accessors and the
  invariant checks of debugging builds.
- **The list** is a growable array of instances in drawing order, the
  instances of later entries drawn over earlier ones. Who holds it, and its
  order, are LEXTER-O84.
- **Writers.** Pure functions make the instances: the block cursor's copy of
  a grid cell, the cursor glyphs' instances, and a highlight's run. None
  needs GL, so the cell checksum of a terminal without a window includes
  them.

## The Overlay Pass

- **One instanced draw after the grid,** whose instances are the list's,
  three `uvec4` attributes each. The vertex shader places an instance from
  word 8, in cells or in the font's pixels, scaled by the pixel scale
  (LEXTER-D146).
- **The fragment shader** is the grid's procedure of Drawing a Pixel,
  shared, not copied. A pixel that no layer covers takes the background slot
  when the instance draws its background, and is discarded otherwise
  (LEXTER-D93); in the grid, every cell draws its background. Whether the
  grid and the list share one program is LEXTER-O85.
- **Checked against the reference.** The test rig's reference of Drawing a
  Pixel, the seed of the CPU renderer (LEXTER-D111), learns overlays, and
  `check-record-drawing` adds instances to its grid: a block copy, an
  underline glyph, an instance placed in pixels less than a cell from the
  grid, instances that overlap, and one that runs past the grid's edge. Every
  pixel is compared on the NVIDIA driver and on llvmpipe.

## Cursors

- **The block cursor** is a copy of the cell beneath it, with its background
  slot and its topmost layer's ink slot exchanged, in an instance that draws
  its background (LEXTER-D93). A cell with no layers takes slot 1 as its
  background if its own was slot 0, and slot 0 otherwise. The copy keeps the
  cell's blink flag. A character of two cells has an instance for each half.
- **The underline and bar cursors** are instances of plain cells whose one
  glyph is a cursor glyph, at atlas positions 2 and 3, drawing no
  background. Their colour is LEXTER-O86.
- **The hollow block,** position 4, in a pane without focus
  (LEXTER-D144).
- **Styles from the host** (LEXTER-D143): DECSCUSR 1 and 2
  the block, 3 and 4 the underline, 5 and 6 the bar, the odd values blinking
  and the even steady; DECSET 12 starts blinking and DECRST 12 stops it.
  What 0 chooses is LEXTER-O87.
- **Made after the flush.** A pane makes its cursor's instances from the
  composed grid once its rows are built, so the copy is of the cell as
  drawn. The cursor's row is no longer built at every frame.
- **Not drawn** while the cursor is hidden by DECTCEM, while the view is
  scrolled back into the history, or in the off phase of its blinking.
- **The 3270 pane** draws its cursor the same way, from its Lexter screen's
  cursor.
- **Removed:** `exchange-cell-slots`, and LEXTER-D101's rule with it.

## Temporary Blinking

The cursor blinks for a while after activity, and then rests solid
(LEXTER-D147), on a phase of its own
(LEXTER-D148).

- **Activity** restarts the cursor's blinking. For the pane that has it:
  - a key or a paste delivered to the pane;
  - the pane gaining the focus;
  - the cursor found at another place than at the last flush.

  The last compares positions from one flush to the next, so a program that
  redraws its screen and returns the cursor where it was, such as `top`,
  does not keep the cursor solid. Which events count is part of
  LEXTER-O89.
- **The phase.** With *s* the time since the pane's last activity, *i* the
  blink interval, and *T* the blink timeout, the cursor is shown when *s* ≥
  *T*, and otherwise when ⌊*s* / *i*⌋ is even. Typing faster than *i* keeps
  the cursor solid, as each key restarts *s* at 0; when the typing stops,
  the cursor shows for one interval, blinks until *T*, and rests. A timeout
  of 0 blinks for ever, as Alacritty and kitty have it.
- **Only a blinking cursor.** A steady style, or DECRST 12, never blinks; a
  cursor in a pane without focus never blinks.
- **A pure function.** The phase is computed from times the compositor
  keeps, with no state of its own, so it is tested headless, and the test
  rig fixes it, drawing the cursor resting solid.
- **Damage.** While the cursor blinks, each change of phase adds or removes
  its instances, and damages its rows (LEXTER-D145); while
  it rests, nothing does. Under partial redraw, a resting window draws
  nothing for its cursor.
- **Configuration.** The interval and the timeout are settings of the
  compositor's profile, so that a workspace or pane can change them. Their
  defaults, and whether a VT pane's cursor blinks by default, are
  LEXTER-O89.

## Damage

A planner with no GL compares the overlay list a reader takes with the one
it took before, and gives the rows damaged: those under the old and new
places of every instance added, moved, removed, or changed. Each reader
keeps the list it took, as each keeps the stamps it took (LEXTER-D113). It
serves partial redraw, the plan's Phase 6; until then every frame redraws
every row (LEXTER-D145).

## Highlights

A function covers a run of cells, from one place in the grid to another,
wrapping across rows, with overlay instances, one for each cell, the two
halves of a wide character together. How a highlighted cell looks is
LEXTER-O88. It is tested headless and checked in the test
rig; no selection uses it yet (LEXTER-D142).

## Checksums and Fixtures

- **The cell checksum** hashes the overlay list after the records, each
  instance normalised as a record is, with its position and flags
  (LEXTER-D108). Phase 3 hashed no overlays, as none existed.
- **Re-authored.** The fixtures' cell checksums change, since the cursor
  leaves the grid for the list. Their pixel checksums should not: the block
  cursor's exchange is the interim cursor's, but for a cell with no layers
  whose background slot is 1, which the interim cursor left unchanged and
  the copy shows in slot 0. A pixel checksum that changes is examined by
  image and recorded with its reason. Cells changing while pixels hold is
  the separation LEXTER-D108 is for.
- **New fixtures** may be added: an underline cursor chosen by DECSCUSR, and
  a cursor on a double-width character.
- **The fixtures' tool** checks both checksums as Phase 3 left it: on the
  pinned llvmpipe, on other drivers as a check of them, and with no display
  for the cell checksums alone.

## Scope and Non-Goals

- **Selection** with the mouse, and copying (LEXTER-D142).
- **The time uniform** and animated overlays
  (LEXTER-D145).
- **A cursor colour** from OSC 12 (LEXTER-D143).
- **Hyperlinks lit by the pointer,** which need OSC 8 and hyperlink ids kept
  beside the cells.
- **Partial redraw,** which consumes the damage planned here.

## Tensions and Risks

- **The order of the list** decides what is drawn over what where overlays
  meet. Cursors stay within their panes, so it matters first for later
  overlays.
- **Activity from the host.** Comparing the cursor's place between flushes
  may still restart blinking for a program that moves its cursor as it
  works, such as a progress bar; whether host output should count at all is
  part of LEXTER-O89.
- **Uploads change.** The cursor's row is no longer built every frame, so
  the rows uploaded fall to those written; the upload tests of Phase 3 show
  it.
- **The 3270 pane's cursor** depends on its screen's cursor being the Lexter
  screen's, as Phase 3 made it (LEXTER-D128).

## Open Questions

### LEXTER-O84 — Who holds the overlay list, and in what order is it drawn?

Each pane could keep the instances it owns, which the compositor gathers at
each frame, or the compositor could build one list at each frame from what
each pane reports. The order might be the panes in workspace order, then
chrome, with the focused pane's cursor last, so that it is drawn over any
neighbour. The current thinking is one list built by the compositor at each
frame, since cursors and highlights are few and cheap to make.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
the compositor builds one list at each frame, from the instances each pane
reports after its flush, the panes in workspace order, then chrome, with the
focused pane's cursor last
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 1). The list
holds 48-byte instances, as LEXTER-D93 lays them out.

### LEXTER-O85 — Do the grid and the overlay list share one program?

One program, with draws-background and the position read from attributes
that the grid's draw fills with constants, would keep one shader to check.
Two programs sharing a fragment function would keep the grid's vertex
shader as it is. Separately: the list is small, so it may be uploaded whole
at each frame, or only when it changes.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
one program draws both, a uniform saying which draw it is, and the list is
uploaded whole at every frame
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 2).

### LEXTER-O86 — What colour are the underline, bar, and hollow cursors?

Without a cursor colour (OSC 12), a glyph cursor could take the colour of
the text beneath it, the topmost layer's ink in the cell's swatch; or the
terminal's default foreground, from the default swatch of its table. The
first keeps the cursor visible on coloured text; the second keeps it one
colour.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
the colour of the text beneath, the topmost layer's ink slot in the cell's
own swatch, or slot 1 in a cell with no layer
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 3).

### LEXTER-O87 — What does DECSCUSR 0 choose?

xterm treats 0 as 1, the blinking block. Other terminals take 0 to mean the
user's configured style. Lexter could do either, given a configured default
style in the profile.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
the cursor the profile configures, a style and whether it blinks, which a
terminal starts with and RIS restores too
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 3).

### LEXTER-O88 — How does a highlighted cell look?

A highlight could be a copy of the cell with its slots exchanged, as the
block cursor is, so that selected text is drawn in reverse; or a fill in a
highlight colour from the display's swatch table, with the cell's glyphs
drawn over it in their own colours. The first needs no colour; the second
is what most current terminals draw.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
a fill in a highlight swatch the caller gives, with a copy of the cell's
glyphs over it in their own colours, two instances a cell; a run wraps
within bounds and takes a wide character whole
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 6).

### LEXTER-O89 — What are temporary blinking's defaults, and what counts as activity?

The interval and the timeout need defaults. The compositor's interval is
0.5 seconds today; Alacritty uses 0.75 seconds and a timeout of 5, GTK a
timeout of 10, and kitty 15. Whether a VT pane's cursor blinks before a
host asks, which it does not today, needs a default of its own. Which
events count as activity: keys and pastes, focus, and the cursor's place
changing are proposed; host output that moves the cursor may be better left
out, so that only the user's own actions restart the blinking.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
an interval of half a second and a timeout of 5 seconds; a terminal pane's
cursor blinks by default; and keys, the focus gained, and the cursor's
moving, by the user or the host, are activity
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 4).

### LEXTER-O90 — Does blinking text stop when the cursor rests?

kitty stops blinking text with the cursor, which removes every blinking
thing from a window at rest. Lexter keeps text blinking on its steady clock
(LEXTER-D148), since SGR 5 is the host's request; stopping
it too would make a resting window still, at the cost of the host's
intent.

**Resolution:** 2026-11-21 — accepted, recorded at the steward's direction:
blinking text keeps blinking on its steady clock when the cursor rests
([LEXTER-DRAFT-overlay-list-log](Log.OverlayList.md), step 4).

## Prior Art

Table: Prior systems and what this plan draws from each.

| System | What to draw from |
|---|---|
| xterm | DECSCUSR's styles, with 0 the blinking block as 1 is, and DECSET 12 (*XTerm Control Sequences*) |
| Alacritty | A blink timeout, 5 seconds by default, 0 to blink for ever, at an interval of 0.75 seconds; a hollow cursor without focus (*Alacritty configuration*) |
| kitty | Stopping the cursor's blinking after keyboard inactivity, 15 seconds by default; blinking text that stops with it, which this plan does not follow (*kitty configuration*) |
| GTK | A blink timeout restarted by each interaction, 10 seconds by default (*GtkSettings:gtk-cursor-blink-timeout*) |
| The cell-model architecture | The overlay instance and the block cursor's copy (LEXTER-D93); the pass that decodes records as the grid does |

## Roadmap

The phase is built in eight steps, each recorded in a dated update of a Log
of its own, in the manner of Phase 3. Each step's open questions are put to
the steward before it is built.

1. **The overlay instance and the list.** The manifest, its accessors and
   invariants; the list; the block cursor's copy, the cursor glyphs'
   instances, and the halves, as pure functions, with the architecture's
   worked record of the block cursor (LEXTER-O84).
2. **The overlay pass.** The draw, the shared procedure of Drawing a Pixel,
   and the reference and its check on both drivers
   (LEXTER-O85).
3. **Cursors as overlays.** Every cursor drawn from the list; DECSCUSR and
   DECSET 12; the hollow block without focus; the 3270 pane; the interim
   cursor removed (LEXTER-O86,
   LEXTER-O87).
4. **Temporary blinking.** Activity, the cursor's own phase, the settings,
   and the test rig's fixed phase (LEXTER-O89,
   LEXTER-O90).
5. **Damage.** The planner of the rows overlay changes damage.
6. **Highlights.** The function that highlights a run of cells
   (LEXTER-O88).
7. **The fixtures.** The overlay list in the cell checksum, the cell
   checksums re-authored, the pixel checksums checked to hold, and any new
   fixtures.
8. **The Log completed,** with the phase summed up for review.

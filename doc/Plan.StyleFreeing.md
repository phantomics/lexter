---
id:            LEXTER-DRAFT-style-freeing
title:         "Freeing Unused Styles: Development Plan"
genre:         Plan
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Freeing the styles no cell uses, after inline colours (2026-11-28)"
relates-to:
  - LEXTER-DRAFT-inline-colours
  - LEXTER-0017
  - LEXTER-0029
  - LEXTER-0016
decisions:
  - LEXTER-DRAFT-style-freeing-D1
  - LEXTER-DRAFT-style-freeing-D2
  - LEXTER-DRAFT-style-freeing-D3
  - LEXTER-DRAFT-style-freeing-D4
  - LEXTER-DRAFT-style-freeing-D5
open-questions:
  - LEXTER-DRAFT-style-freeing-O1
  - LEXTER-DRAFT-style-freeing-O2
  - LEXTER-DRAFT-style-freeing-O3
cites:
  - title:    "Ghostty source"
    locator:  "github.com/ghostty-org/ghostty, src/terminal/style.zig and src/terminal/page.zig: the styles of a page of the screen kept in a reference-counted set, each cell naming its style by an id"
    external: true
  - title:    "Recursive functions of symbolic expressions and their computation by machine, Part I"
    locator:  "John McCarthy, Communications of the ACM 3(4), 1960: free storage reclaimed by marking what is reachable and collecting the rest"
    external: true
---

# Freeing Unused Styles: Development Plan

This plan frees the styles that no cell of a terminal uses, when its table
of styles is full, so that the terminal can intern new ones. It is the step
that LEXTER-DRAFT-inline-colours-D3 settles, at the steward's direction,
after the inline-colour format
([LEXTER-DRAFT-inline-colours](Log.InlineColours.md)) began drawing 24-bit
colour as the host sends it. It keeps the data model of the cell-model
revision ([LEXTER-0017](Plan.CellModelRevision.md)) as it is: a text cell
names its style by a 16-bit id (LEXTER-D127), and a style keeps a cell's
colours and attributes as the host sent them (LEXTER-D118, LEXTER-D125).

## Problem

A terminal interns every combination of colours and attributes that its
host writes as a style, in a table its primary and alternate screens share,
and each text cell names its style by a 16-bit id (LEXTER-D127). The table
holds at most 65,536 styles and never frees one; once it is full, text in a
new style is written in style 0, the default (LEXTER-D169,
[LEXTER-0029](Log.DenseCellModel.md)). LEXTER-D118 left the freeing of
styles to the packing of history, which is not built.

Interning suits text of a few formats: a program that writes headings in
bold red and bold orange, and comments in grey, uses a handful of styles
however many cells it writes. It suits 24-bit colour poorly. Each pair of a
24-bit foreground and background is a style of its own: a picture drawn in
characters, as `chafa` draws one, uses up to one style for each cell, 18,000
at 240 by 75 cells, so that four such screens fill the table, and every
gradient or picture after them is drawn in the default colours. Styles stay
interned after the last cell that used them has scrolled out of the history
or been overwritten; in a long session the table fills with styles no cell
uses. While 24-bit colour was drawn in the nearest palette entry, a full
table cost an approximation already made; drawn as the host sends it, since
the inline-colour format, the loss shows.

## Goals

1. **A new style is refused only when the styles are in use.** Text in a new
   style is written in style 0 only when the cells of the terminal's
   screens and history use 65,536 styles at once, or within the rule of
   LEXTER-DRAFT-style-freeing-O1.
2. **No cell changes.** Every style in use keeps its id, and every id in use
   names the same style, so that no text cell, record, cell checksum, or
   pixel changes when styles are freed; every fixture matches.
3. **No stale id.** Nothing that holds a style id outside the text cells,
   such as the handler's id of its current style, names a freed style, or
   one interned again in its place.
4. **Cheap.** A sweep of a terminal of 240 by 75 cells with 2,000 lines of
   history takes no more than 5 ms; marking those cells' styles took 4.4 ms
   on the steward's desktop, through the text cells' accessors. Streams that
   never fill the table, W4 and W5, parse at their rates as before.

## Settled Decisions

### LEXTER-DRAFT-style-freeing-D1 — A full table marks the styles in use and frees the rest, without renumbering

**Status:** Proposed

**Context:** A style's id is written in every text cell in its style, on
the screens and in the history. Freeing must leave those cells meaning what
they meant (Goal 2). The table interns a style when the handler writes the
first character in it, and when an erase gives a cell its erased style
(`erased-style`).

**Decision:** When `intern-style` finds the table full, it marks the ids
that the text cells of every screen sharing the table use, on the screens
and in their history rows, together with the ids that
LEXTER-DRAFT-style-freeing-D3 keeps; every other id is freed: its style is
taken out of the table's index, and the id is put on a list of free ids,
from which new styles take their ids before the table grows. Ids in use are
never renumbered, so that no cell is rewritten. The style 0, the default, is
never freed.

**Alternatives:**
- Reference counts, as Ghostty keeps for the styles of a page of its screen
  (*Ghostty source*). Not chosen: a count changed on every write, erase,
  scroll, and resize of a cell, in every path that writes text cells, to
  free styles that a sweep finds as well when they are needed.
- Compacting the table, giving the styles in use new ids from 1. Not chosen:
  every cell of the screens and history would be rewritten, and every
  record built again.
- Colours kept in each text cell, styles keeping only the attributes, as
  kitty, Alacritty, and foot keep a cell's colours. Not chosen by the
  steward: it doubles a text cell and deforms the data model.

### LEXTER-DRAFT-style-freeing-D2 — A style table knows the screens that share it

**Status:** Proposed

**Context:** A terminal's primary and alternate screens share its style
table, and the alternate screen is made when the host first asks for it
(`%ensure-alt-screen`); a TN3270 pane's screen has a table of its own. The
table, which a sweep starts from, does not know its screens.

**Decision:** A screen made with a table, or making its own, registers with
it, and marking reads the text cells of every screen registered: the screen
and its history rows. A screen is registered for as long as the table
lives, as the screens of a terminal are.

**Alternatives:**
- A function given to the table that marks for it. Not chosen: every maker
  of a screen would write one, where the screen's own cells are all there
  is to mark.

### LEXTER-DRAFT-style-freeing-D3 — An id held outside the cells is checked against the table's sweeps, and the id interned last is kept

**Status:** Proposed

**Context:** Some holders keep a style id that no cell may hold at the
moment of a sweep. The handler caches the id of its current style
(`%current-style-id`), and an erase may leave it in no cell, as when the
host clears the screen and then writes in the same style. A TN3270 screen
caches the id of each combination of its fields' attributes
(`screen-style-ids`). And an id just interned may not yet be in a cell when
a further intern sweeps: `write-char-at`, given the id, may first erase the
other half of a double-width character, interning its erased style. The
table's own caches are kept by id: each style's swatch, its erased style,
which names another id, and its inline colours. The handler's saved styles
are styles, not ids, and are interned again when restored.

**Decision:** A table counts its sweeps. A holder of an id outside the cells
keeps the count beside the id, and interns its style again when the count
has moved: the handler's id of its current style, and the TN3270 screen's
cache, which it clears. A sweep keeps the id that the table interned last,
so that an id given out is not freed before the call that asked for it has
written it. The table's caches are cleared for every id freed, and an
erased style that names a freed id is forgotten.

**Alternatives:**
- Holders registering their ids with the table, to be marked. Not chosen:
  each holder would keep its registration in step with its cache, where a
  count read when the id is used serves.
- Keeping every id interned since the last sweep. Not chosen: a table that
  fills between two sweeps would then free nothing.

### LEXTER-DRAFT-style-freeing-D4 — A table's limit is its own, so that the suite fills a small one

**Status:** Proposed

**Context:** The suite runs headless and quickly; filling a table of 65,536
styles, many times over, through the handler would slow it, and the limit
is a constant, `+max-styles+`.

**Decision:** A style table is made with a limit, 65,536 by default and
never more, which the tests set small, as 16, to fill, sweep, and refill a
table in a few lines of output. The 16-bit id bounds every limit.

**Alternatives:**
- Tests that fill a table of 65,536. Not chosen: slow, and the cases they
  exercise do not depend on the size.

### LEXTER-DRAFT-style-freeing-D5 — The tool gains a workload of 24-bit colour that fills the table

**Status:** Proposed

**Context:** No workload of `tools/bench-frames.lisp` writes 24-bit colour
(LEXTER-DRAFT-inline-colours, Outstanding Work); the cost of a sweep, and
what a full table does to a stream of pictures, are timing and drawing on a
display, which the suite does not see (LEXTER-D255).

**Decision:** A workload, W8, streams screens of 24-bit colour in which
every cell has a colour of its own, as a picture drawn in characters has,
for long enough to fill the table several times at the large size. The
tool reports, beside its other measures, the sweeps made, the time each
took, the styles each freed, and the cells written in style 0 for want of
an id. It is measured before the freeing is built, and after.

**Alternatives:**
- A sweep timed in the suite alone. Not chosen: it would not show the
  stream's rate, nor the frames, with sweeps among them.

## The Sweep

A sweep, run by `intern-style` when it finds no free id and the table at its
limit:

1. **Mark.** Clear a vector of 65,536 bits; set the bit of style 0, of the
   id interned last, and of every id that a text cell of a registered
   screen names, on the screen and in its history rows.
2. **Free.** For each id whose bit is clear and that holds a style: take the
   style out of the index, clear the id's swatch, erased style, and colours,
   and put the id on the free list. Forget every erased style that names a
   freed id.
3. **Count.** Add one to the table's count of sweeps, so that the holders of
   ids outside the cells intern their styles again
   (LEXTER-DRAFT-style-freeing-D3).
4. **Intern.** Give the new style an id from the free list; with none free,
   the table is full in earnest, and LEXTER-DRAFT-style-freeing-O2 decides.

The swatches that freed styles were drawn in stay interned in their swatch
table; freeing swatches is LEXTER-O58's, and the eviction of Phase 7 of
LEXTER-0017.

## Scope and Non-Goals

- **In scope:** the style table, `src/styles.lisp`; the screens'
  registration, `src/model.lisp`; the handler's and the TN3270 screen's
  cached ids; the workload of 24-bit colour in `tools/bench-frames.lisp`;
  tests in the suite.
- **Not in scope:** freeing swatches (LEXTER-O58, LEXTER-D123); the packing
  of history (LEXTER-D118), whose own freeing of styles this plan does not
  foreclose; colours kept in text cells.

## Tensions and Risks

- **Sweeping often.** A table whose styles are nearly all in use, as a
  history full of pictures keeps them, would sweep at every new style and
  free a few each time, 4.4 ms for each: a stream would crawl. The rule of
  LEXTER-DRAFT-style-freeing-O1 bounds it.
- **A sweep inside an operation.** A sweep runs within the write or erase
  that interned a style, with ids in local variables of its callers.
  LEXTER-DRAFT-style-freeing-D3 keeps the one id given out last; a caller
  that held two ids not yet written across an intern would lose the first.
  The paths that intern are few, `%current-style-id` and `erased-style`, and
  the tests exercise a sweep inside each.
- **History in the default style.** Under LEXTER-DRAFT-style-freeing-O2's
  options, a table full in earnest may draw new text, or old history, in
  colours other than the host's.

## Open Questions

### LEXTER-DRAFT-style-freeing-O1 — How often may a table sweep when a sweep frees little?

A sweep costs a few milliseconds whatever it frees. Ways:

- **A sweep after every refusal.** Simple; a nearly full table sweeps at
  every new style.
- **A sweep that freed little waits.** A sweep that frees fewer than a
  sixteenth of the limit, 4,096 ids of 65,536, is followed by no other until
  as many new styles have been asked for; until then a full table refuses
  as LEXTER-DRAFT-style-freeing-O2 decides. A sweep then costs at most about
  a microsecond for each style asked for. This is the plan's recommendation.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
a sweep that frees fewer than a sixteenth of the table's limit, 4,096 ids of
65,536, is followed by no other until as many new styles have been asked
for; until then, a full table refuses new styles as
LEXTER-DRAFT-style-freeing-O2's Resolution has it.

### LEXTER-DRAFT-style-freeing-O2 — What does a table full in earnest do?

When a sweep frees nothing, the screens and history use every style. Ways:

- **Style 0, as now** (LEXTER-D169): the new text is drawn in the default
  colours and attributes; what is on the screen and in the history is kept.
  The plan's recommendation, the case being rare.
- **The nearest style by its colours**, as a full swatch table gives its
  nearest swatch (LEXTER-D123): new text keeps colours near the host's, at
  the cost of a search of the table; LEXTER-D169 rejected it, since a style
  has more than colours to be near in.
- **The oldest history given up:** the styles of the oldest lines of
  history drawn in style 0, to free their ids for the screen.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
style 0, as LEXTER-D169 has it; new text is written in the default style,
and what is on the screens and in the history is kept.

### LEXTER-DRAFT-style-freeing-O3 — Does a terminal sweep at other moments?

A table could also sweep when the history is cleared, by ED 3 or a reset,
or when the host leaves the alternate screen, so that the styles of what it
cleared are free before the table fills. The plan's recommendation is no:
a sweep at the moment of need frees the same styles, and costs nothing
until then.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
a table sweeps only when it finds itself full; clearing the history,
resetting, or leaving the alternate screen does not sweep.

## Prior Art

Table: Prior systems and what this plan draws from each.

| System | What to draw from |
|---|---|
| Ghostty | Cells naming interned styles by id, the styles of a page freed when no cell of the page uses them, by reference counts (*Ghostty source*); this plan frees by marking instead, at the moment of need |
| kitty, Alacritty, foot | Colours kept in each cell, which needs no table of styles; not chosen, since it doubles a text cell |
| Mark and sweep | Reclaiming what nothing reachable names, by marking from the roots and collecting the rest (*Recursive functions of symbolic expressions and their computation by machine, Part I*); the roots here are the screens' text cells, and the id interned last |

## Roadmap

1. **Phase 0: the workload and the baseline.** W8 in
   `tools/bench-frames.lisp` (LEXTER-DRAFT-style-freeing-D5), measured as
   things are: when text begins to take style 0, and the stream's rate. A
   Log records the plan's work, from this phase.
2. **Phase 1: the sweep,** with LEXTER-DRAFT-style-freeing-O1 and
   LEXTER-DRAFT-style-freeing-O2 settled first: a table's limit
   (LEXTER-DRAFT-style-freeing-D4), the screens' registration
   (LEXTER-DRAFT-style-freeing-D2), marking and freeing
   (LEXTER-DRAFT-style-freeing-D1), the count of sweeps, the id interned
   last, and the holders' cached ids (LEXTER-DRAFT-style-freeing-D3); tests
   of each, with faults injected; every fixture checked.
3. **Phase 2: the measurement.** W8 after, the sweeps' times against Goal 4,
   and W4 and W5 against Phase 0. The Log records the phase against the
   goals.

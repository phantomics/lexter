---
id:            LEXTER-DRAFT-style-freeing-log
title:         "Freeing Unused Styles: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Freeing the styles no cell uses: the workloads and the baseline, the sweep, and its measurement (2026-11-28)"
relates-to:
  - LEXTER-DRAFT-style-freeing
  - LEXTER-DRAFT-inline-colours
decisions:
  - LEXTER-DRAFT-style-freeing-log-D1
  - LEXTER-DRAFT-style-freeing-log-D2
  - LEXTER-DRAFT-style-freeing-log-D3
  - LEXTER-DRAFT-style-freeing-log-D4
  - LEXTER-DRAFT-style-freeing-log-D5
---

# Freeing Unused Styles: Development Log

This document chronicles the plan for freeing unused styles
([LEXTER-DRAFT-style-freeing](Plan.StyleFreeing.md)), whose roadmap has
three phases: the workload and the baseline, the sweep, and its
measurement. All three are recorded here.

**Date:** 2026-11-28

## Problem

A terminal's style table holds at most 65,536 styles and freed none; once
full, text in a new style took style 0, the default (LEXTER-D169). Text in
24-bit colour, drawn as the host sends it since the inline-colour format
([LEXTER-DRAFT-inline-colours](Log.InlineColours.md)), gives a style to
each pair of colours, and fills the table with pictures (the plan's
Problem).

## Design Decisions

The plan's decisions, and the Resolutions of its open questions, were
settled before the work; these were made while building and measuring it.

### LEXTER-DRAFT-style-freeing-log-D1 — Pictures that scroll are measured beside pictures drawn in place

**Status:** Proposed

**Context:** LEXTER-DRAFT-style-freeing-D5 asks for one workload of
pictures in 24-bit colour. Pictures drawn over one another, as an animation
or a video drawn in characters is, leave their styles in no cell; pictures
that scroll, as `cat` of several pictures does, keep their styles in the
history, and a sweep can free them only once their lines leave it.

**Decision:** Two workloads of `tools/bench-frames.lisp`, from the same
generator: W8, twelve pictures each drawn from the window's top over the
last, and W9, the same pictures scrolling into the history. At the large
size each picture is 239 by 75 cells, 17,925, every cell an upper half
block in a foreground and background of its own, so that the twelve ask for
215,100 styles.

**Alternatives:**
- W8 alone. Not chosen: the case that freeing cannot help would go
  unmeasured.

### LEXTER-DRAFT-style-freeing-log-D2 — A picture leaves the window's last column empty

**Status:** Proposed

**Context:** A line of a picture as wide as the window, ended by CR and LF,
left a blank line after it in Lexter: Lexter wraps the cursor to the next
line as soon as a character is written in the last column
(`src/vt-handler.lisp:%write-printed-char@4f498b1`), where xterm and the
VT100 keep the cursor in the last column until the next printed character,
and CR clears that pending wrap. Writing the last cell of the bottom line
also scrolls the screen in Lexter, where in xterm it does not.

**Decision:** The pictures are one column narrower than the window, so that
they draw alike in Lexter and in xterm. The fault itself is outside this
plan, and is reported to the steward (Outstanding Work).

**Alternatives:**
- Pictures as wide as the window without line ends, wrapping by autowrap.
  Not chosen: each picture's last cell would scroll the screen in Lexter.

### LEXTER-DRAFT-style-freeing-log-D3 — A table counts the styles it refuses

**Status:** Proposed

**Context:** The plan's goals are stated in styles refused and cells drawn
in the default style for want of an id; the table counted neither.

**Decision:** The style table counts each new style it refuses,
`style-table-refused`. The tool reports, after each run, the styles held,
those refused, the cells of the screen shown that hold a character in style
0, and the sweeps, the styles they freed, and each one's time. Cells in style
0 are counted whatever made them so: in W4 and W5 they are the plain text
those streams write.

**Alternatives:**
- Cells in the default style alone. Not chosen: it does not show the
  refusals of styles whose cells have since scrolled away.

### LEXTER-DRAFT-style-freeing-log-D4 — A sweep keeps the last four ids given out, by every path that gives one

**Status:** Proposed

**Context:** LEXTER-DRAFT-style-freeing-D3 keeps the id interned last. An
id is also given out without interning: the handler gives the id it keeps
of its current style, and `erased-style` the erased style it keeps; and a
write may intern twice before writing, erasing both halves of a
double-width character.

**Decision:** The table keeps the last four ids it gave out, by
`intern-style`, by `erased-style` from its cache, and by the handler's
`%current-style-id` from its own, through `keep-style-id`; a sweep marks
them. The handler interns its style again once the table's count of sweeps
has moved, and reads the count after interning, since the intern may itself
have swept.

**Alternatives:**
- The id interned last alone, as the plan has it. Not chosen: an id given
  from a cache, or a first id followed by a second intern, could be freed
  before it was written.

### LEXTER-DRAFT-style-freeing-log-D5 — A freed id reads as the default style, and is not counted

**Status:** Proposed

**Context:** No cell names a freed id once a sweep has run, but a fault in a
holder could still read one.

**Decision:** `table-style` gives the default style for a freed id, so that a
stale id draws plain text rather than stopping the terminal; the tests check
that no holder keeps one. `style-table-count` counts the styles held, not
the ids freed. A sweep's time is taken by the frame statistics' clock, `now-ns`.

**Alternatives:**
- An error on reading a freed id. Not chosen: a fault would stop the
  terminal's tick, where plain text shows it.

## Implementation

### Phase 0: the workloads, `tools/bench-frames.lisp`

`tools/bench-frames.lisp:picture-file@43bc877` generates W8's and W9's files,
kept in `tools/bench-cache/`; `tools/bench-frames.lisp:%terminal-for@43bc877`
and `tools/bench-frames.lisp:%prepare-feeder@43bc877` cat them as W4 and W5 are
catted; and `tools/bench-frames.lisp:style-measures@43bc877`, called by
`tools/bench-frames.lisp:run-workload@43bc877`, gives the measures of
LEXTER-DRAFT-style-freeing-log-D3, which
`tools/bench-frames.lisp:print-run@43bc877` prints. `src/styles.lisp` gains the
count of refusals.

### Phase 1: the sweep

- **`src/styles.lisp`:** the table's `limit`, `free`, `screens`, `sweeps`,
  `freed`, `sweep-times`, `sweep-wait`, and `kept`, in
  `src/styles.lisp:style-table@43bc877`; `src/styles.lisp:make-style-table@43bc877`
  with `:limit` (LEXTER-DRAFT-style-freeing-D4);
  `src/styles.lisp:register-style-screen@43bc877`
  (LEXTER-DRAFT-style-freeing-D2); `src/styles.lisp:keep-style-id@43bc877`
  (LEXTER-DRAFT-style-freeing-log-D4); `src/styles.lisp:%new-style-id@43bc877`,
  which takes a freed id, a new one below the limit, or one a sweep frees
  when the rule of LEXTER-DRAFT-style-freeing-O1 lets it run;
  `src/styles.lisp:intern-style@43bc877`, which gives style 0 when none is free
  (LEXTER-DRAFT-style-freeing-O2); `src/styles.lisp:sweep-styles@43bc877`
  (LEXTER-DRAFT-style-freeing-D1); and `src/styles.lisp:table-style@43bc877`,
  `src/styles.lisp:erased-style@43bc877`, and
  `src/styles.lisp:style-table-count@43bc877` as
  LEXTER-DRAFT-style-freeing-log-D5 and LEXTER-DRAFT-style-freeing-log-D4
  have them.
- **`src/model.lisp`:** `src/model.lisp:make-screen@43bc877` registers the screen
  with its table, by `src/model.lisp:%register-screen@43bc877`;
  `src/model.lisp:mark-screen-styles@43bc877` marks the styles a screen's text
  cells and history rows name.
- **`src/vt-handler.lisp`:** the handler's `current-style-sweeps`, and
  `src/vt-handler.lisp:%current-style-id@43bc877`, which interns its style again
  after a sweep (LEXTER-DRAFT-style-freeing-D3).
- **`src/tn3270/screen.lisp`:** the screen's `style-sweeps`, and
  `src/tn3270/screen.lisp:%style-id@43bc877`, which clears its cache of ids after
  a sweep.
- **`src/packages.lisp`:** the exports.

A sweep runs only when a table is full and a new style is asked for; no
other moment sweeps (LEXTER-DRAFT-style-freeing-O3).

### Tests

New file `tests/test-style-freeing.lisp`, in the suite `model`, ten tests,
with tables of 4 to 64 styles: a full table freeing the styles no cell
uses, its styles in use keeping their ids; style 0 never freed; the styles
of history and of the alternate screen kept; no record changed by a sweep;
the handler's style interned again after a sweep; the ids given out last
kept; a freed style's caches cleared; a sweep that frees little delaying
the next; a table full in earnest giving style 0; and a TN3270 screen's ids
forgotten after a sweep. The test of LEXTER-D169 in `tests/test-model.lisp`
fills a table of 65,536 styles, every one in use by a cell of a screen of
256 by 256, so that its sweep frees nothing and the new style takes style 0.

### Faults injected

- No cell marked: seven tests fail.
- No id kept: the test of the ids given out last fails.
- The handler's id kept across a sweep: its test fails.
- An erased style naming a freed id kept: the test of the caches fails.
- No waiting after a sweep that frees little: its test fails.
- Style 0 freed: its test fails.
- A TN3270 screen's ids kept across a sweep: its test fails.

## Measurements

Each workload at the large size, 240 by 75 cells, on the NVIDIA driver with
the desktop's compositor on, the swap interval Lexter's: Phase 0 before the
sweep, in `tools/bench-results/styles-0-nvidia-compositor-on.sexp`, and
Phase 2 after, in `tools/bench-results/styles-1-nvidia-compositor-on.sexp`.

Table: The plan's measures before and after the sweep, at the large size.

| Workload | Measure | Phase 0 | Phase 2 |
|---|---|---|---|
| W8, pictures in place | Styles held, refused | 65,536, 149,565 | 24,661, 0 |
| W8 | Cells of the last picture in style 0 | 17,925, all | 0 |
| W8 | Sweeps, styles freed, each sweep's time | — | 4, 190,440, 5.1 to 5.6 ms |
| W8 | MB parsed a second | 9.16 | 8.12 |
| W9, pictures scrolled | Styles held, refused | 65,536, 149,565 | 65,536, 149,565 |
| W9 | Cells of the last picture in style 0 | 17,686, all | 17,686, all |
| W9 | Sweeps, styles freed, each sweep's time | — | 37, 0, 1.2 to 3.9 ms |
| W9 | MB parsed a second | 8.60 | 7.97 |
| W4 | MB parsed a second; sweeps | 1.41; — | 1.43; 0 |
| W5 | MB parsed a second; sweeps | 2.55; — | 2.60; 0 |

What the measurement shows, against the plan's goals:

- **Goal 1, met.** Pictures drawn over one another keep their colours: no
  style is refused, where 149,565 were and the last picture was drawn
  wholly in the default style. Pictures that scroll still lose theirs, as
  the goal allows: every style of the twelve is named by a line of the
  history, which holds 2,000, and the sweeps free none. Freeing helps them
  only once their lines leave the history.
- **Goal 2, met.** No record changes in a sweep, by its test; every fixture
  matches.
- **Goal 3, met,** by the tests of the handler's id, the ids given out
  last, the caches, and the TN3270 screen's ids.
- **Goal 4, in part.** A sweep that frees few styles takes 1.2 to 3.9 ms
  with W9's 900 lines of history, rising with the history's length; one
  that frees most of the table takes 5.1 to 5.6 ms, over the goal's 5,
  spent mostly in taking about 47,600 styles out of the table's index, a
  hash table of styles compared by `equalp`: 0.12 microseconds for each
  style freed. W8 parses at 8.12 MB a second against 9.16, since its styles
  are interned rather than refused; its four sweeps take 2% of the run.
  W9's 37 sweeps, one for each 4,096 styles refused under
  LEXTER-DRAFT-style-freeing-O1's Resolution, take 73 ms of its
  second. W4 and W5 never fill the table, sweep never, and parse as before.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1282
  checks: 1276 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  GPU and the CPU renderer, on the NVIDIA driver and the pinned llvmpipe.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **The tool** loads with no warning.

## Files

Table: Files added or changed by this work, in commit `43bc877`.

| File | Action | Description |
|---|---|---|
| `src/styles.lisp` | Modified | The table's limit, free ids, screens, sweeps, and kept ids; the sweep |
| `src/model.lisp` | Modified | Screens registered; their styles marked |
| `src/vt-handler.lisp` | Modified | The handler's id interned again after a sweep |
| `src/tn3270/screen.lisp` | Modified | The TN3270 screen's ids forgotten after a sweep |
| `src/packages.lisp` | Modified | Exports |
| `tools/bench-frames.lisp` | Modified | W8 and W9; the measures of styles |
| `tests/test-style-freeing.lisp` | **New** | The sweep's tests |
| `tests/test-model.lisp` | Modified | The test of LEXTER-D169, its styles in use |
| `lexter.asd` | Modified | The new test file |
| `tools/bench-results/styles-0-nvidia-compositor-on.sexp` | **New** | Phase 0's measurements |
| `tools/bench-results/styles-1-nvidia-compositor-on.sexp` | **New** | Phase 2's measurements |

## Outstanding Work

- **The wrap at the last column,** a fault outside this plan
  (LEXTER-DRAFT-style-freeing-log-D2): Lexter wraps on writing the last
  column, where xterm waits for the next printed character, so that a line
  as wide as the window ended by CR and LF leaves a blank line, and writing
  the bottom right cell scrolls the screen. Where it is recorded and
  repaired is the steward's to decide. Done: repaired as
  LEXTER-DRAFT-terminal-fixes-1e-D17 of the terminal-fixes plan, and
  recorded in an update of [LEXTER-0033](Log.HandlerFixes.md).
- **A sweep that frees most of the table,** 5.1 to 5.6 ms against Goal 4's
  5: the index could be rebuilt from the styles kept, rather than each freed
  style taken out of it, when most are freed.
- **Code references** to the code this work changes, pinned to the commit
  that holds it. Done: pinned to `43bc877`.

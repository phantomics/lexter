---
id:            LEXTER-DRAFT-xterm-reference
title:         "The xterm Reference: Development Plan"
genre:         Plan
scope:         component
project:       Lexter
component:     test-rig
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Phase 6's efficiency, the measurement step, and an xterm reference (2026-11-24 to 2026-11-26)"
relates-to:
  - LEXTER-0010
  - LEXTER-0017
  - LEXTER-0018
  - LEXTER-0030
  - LEXTER-DRAFT-frame-costs
decisions:
  - LEXTER-DRAFT-xterm-reference-D1
  - LEXTER-DRAFT-xterm-reference-D2
  - LEXTER-DRAFT-xterm-reference-D3
  - LEXTER-DRAFT-xterm-reference-D4
  - LEXTER-DRAFT-xterm-reference-D5
  - LEXTER-DRAFT-xterm-reference-D6
  - LEXTER-DRAFT-xterm-reference-D7
  - LEXTER-DRAFT-xterm-reference-D8
open-questions:
  - LEXTER-DRAFT-xterm-reference-O1
  - LEXTER-DRAFT-xterm-reference-O2
  - LEXTER-DRAFT-xterm-reference-O3
cites:
  - title:    "xterm(1)"
    locator:  "XTerm patch 366, the manual page: XHTML Screen Dump (dump-html, and Media Copy CSI 1 0 i), SVG Screen Dump (CSI 1 1 i), printAttributes, boldColors, colorBDMode, and the colorN resources"
    external: true
  - title:    "XTerm Control Sequences"
    locator:  "invisible-island.net/xterm/ctlseqs/ctlseqs.html: DSR 6, the cursor position report, CSI Pl ; Pc R"
    external: true
  - title:    "Xvfb(1)"
    locator:  "X.Org: the virtual framebuffer X server, its -fp font path and -displayfd options"
    external: true
  - title:    "mkfontdir(1) and fonts.dir"
    locator:  "X.Org: mkfontdir writes a directory's fonts.dir, an index of its files and their XLFD names"
    external: true
  - title:    "vttest"
    locator:  "invisible-island.net/vttest: Thomas Dickey's test of VT100-compatible terminals, checked by eye against the screens it describes"
    external: true
---

# The xterm Reference: Development Plan

This document plans a tool that replays the same bytes in xterm and in
Lexter and reports, cell by cell, where the two screens differ: in the
characters, their attributes and colours, and the cursor's position. xterm
is the reference that terminal programs are written against, and like
Lexter it draws bitmap fonts, so the steward already compares the two side
by side, by eye; the tool makes that comparison exact and fast. It reads
xterm's screen from xterm itself, through the screen dump it writes in
XHTML, so it needs no OCR and no screenshot. It runs xterm on a virtual X
server, beside the test rig of [LEXTER-0010](Log.ScreenshotTestRig.md),
whose blobs it replays, and reads Lexter's screen from a terminal with no
window. Comparing pixels, by capturing xterm's window and drawing Lexter's
with the CPU renderer ([LEXTER-0030](Plan.CPURenderer.md)), is a later
addition.

## Problem

- **Comparison by eye is slow and imprecise.** Two windows side by side show
  that something differs, but not which cell, which attribute, or which
  colour index, and a difference in one cell of a full screen is easily
  missed.
- **Screenshots of xterm fail on the steward's desktop.** XFCE's screenshot
  tool does not capture xterm's window there, and a screenshot would still
  need OCR to become a report.
- **The fixtures check Lexter against itself.** The test rig's cell and
  pixel checksums (LEXTER-D108, LEXTER-D112) show that Lexter's output has
  not changed, not that it is right; what a screen should look like after a
  stream of bytes is decided by reading the specifications and by xterm's
  behaviour, case by case.
- **Later Formats need a reference.** The steps of the cell-model plan's
  Later Formats ([LEXTER-0017](Plan.CellModelRevision.md)) add strikethrough,
  overline, coloured and further underline styles, direct colour, and DEC
  double-size lines, all of which xterm implements.

## Goals

- From one stream of bytes, an exact report of every cell in which xterm's
  screen and Lexter's differ, and of the cursor's position in each.
- No display needed on the steward's desktop, and no OCR.
- Differences that are deliberate kept apart from faults, so that a report
  shows what is new.
- The parser of xterm's dump and the comparison tested in the headless
  suite.
- Runs over the fixtures, any `.ptyb` blob, and any file of bytes.

## Settled Decisions

The steward settled the records below on 2026-11-26, while this plan was
drawn up; an assistant cannot set them Accepted, so they are Proposed until
the plan is reviewed.

### LEXTER-DRAFT-xterm-reference-D1 — xterm's screen is read from its own XHTML dump

**Status:** Proposed

**Context:** xterm can write its screen to a file in three ways (*xterm(1)*):
as text through the printer, with attributes as control sequences when
`printAttributes` is 2; as XHTML, with the action `dump-html` or the control
sequence `CSI 1 0 i`; and as SVG, with `CSI 1 1 i`. The dumps are available
only when xterm is built with screen-dump support, which the xterm installed
on the steward's machine, patch 366, is. Reading the screen from its pixels
would need a capture and OCR; matching cells to the font's bitmaps would
make OCR exact, but it would be a second project.

**Decision:** The tool reads xterm's screen from the XHTML dump, triggered by
`CSI 1 0 i` at the end of the bytes replayed. The dump holds the characters
and, for each run of them, their colours as RGB and their attributes: bold,
italic, underline, faint, strikeout, reverse, and blink.

**Alternatives:**
- OCR of a capture, matching each cell against the font's bitmaps. Not
  chosen: it reads what xterm drew, not what it holds, so bold drawn by
  overstriking, the cursor, and glyphs alike in two characters confuse it;
  it is kept for the later comparison of pixels.
- The printer, with `printAttributes` 2. Not chosen: the attributes come as
  control sequences that must be parsed again, and the printer is reached
  through a shell command of its own.
- The SVG dump. Not chosen: it holds the same information, positioned for
  drawing rather than in rows.

### LEXTER-DRAFT-xterm-reference-D2 — xterm runs on a virtual X server, with the font from a directory the tool makes

**Status:** Proposed

**Context:** xterm draws core X fonts named by XLFD, which the X server finds
on its font path; Lexter's fonts live beside its repository, in a directory
with no `fonts.dir` (*mkfontdir(1) and fonts.dir*). XFCE's screenshot tool
does not capture xterm there, and a run on the desktop would open windows
over the steward's work.

**Decision:** For each run the tool makes a temporary font directory, links
the chosen font file into it, and runs `mkfontdir` there, taking the font's
XLFD name from the `fonts.dir` it writes. It starts `Xvfb` with that
directory on its font path, choosing a free display with `-displayfd`
(*Xvfb(1)*), and runs xterm on it in UTF-8 mode, with no internal border and
no scroll bar, at the grid's columns and rows. Nothing is written into the
font directories Lexter reads.

**Alternatives:**
- The steward's desktop. Not chosen: windows open over the steward's work,
  and the font must be added to the desktop server's font path.
- `mkfontdir` in Lexter's font directory. Not chosen: it writes files where
  the steward keeps fonts.

### LEXTER-DRAFT-xterm-reference-D3 — xterm is given Lexter's palette, and default colours of their own

**Status:** Proposed

**Context:** The dump gives colours as RGB. Lexter's default palette has
VGA's first sixteen colours, which are not xterm's, and keeps the default
foreground and background apart from colour indices: a cell in the default
colour and a cell in colour 7 may look alike, but are different to a host
that later changes the palette. xterm can draw bold text in bright colours
(`boldColors`) and in a colour of its own (`colorBDMode`).

**Decision:** xterm's colours 0 to 255 are set, by resources, to Lexter's
palette, and its default foreground and background to two RGB values that
no palette entry holds, so that each RGB value in the dump names one index
or one default. Bold is drawn in the colour the host sent, with
`boldColors` and `colorBDMode` off, and the comparison takes Lexter's
colours from its styles, which hold what the host sent (LEXTER-D125). A
palette changed by the host, by OSC 4 or OSC 104, changes both terminals,
so the comparison resolves Lexter's indices through its palette as it stands
after the bytes.

**Alternatives:**
- xterm's own palette, mapped back to indices. Not chosen: an RGB value
  shared by two indices, or by an index and a default, would be ambiguous.
- Colours compared as indices alone. Not chosen: the dump has no indices.

### LEXTER-DRAFT-xterm-reference-D4 — The bytes reach both terminals unchanged, and are recorded, not live

**Status:** Proposed

**Context:** A program run inside xterm writes through a terminal device,
whose output processing turns each line feed into a carriage return and a
line feed; Lexter's replay feeds bytes straight to its handler
(`src/test-rig.lisp:replay-cells@9e93f3f`). A live program asks the
terminal for its attributes and size, and what it writes next depends on
the answers, which differ between xterm and Lexter.

**Decision:** Inside xterm a script sets the terminal device raw, with no
echo and no output processing, writes the bytes, asks for the cursor's
position (LEXTER-DRAFT-xterm-reference-D7), and writes `CSI 1 0 i`. Lexter
replays the same bytes in a terminal with no window, as the rig does. The
bytes are recorded ones: a `.ptyb` blob, a file of bytes, or a session
recorded by the rig's `dump-terminal`; live programs are left for later
(LEXTER-DRAFT-xterm-reference-O2).

**Alternatives:**
- Running the same program live in both. Not chosen yet: each terminal's
  answers to the program's queries change what it writes, so the screens
  can differ though both terminals are right.

### LEXTER-DRAFT-xterm-reference-D5 — Both screens are put in one form for each cell, as xterm's dump describes it

**Status:** Proposed

**Context:** The dump describes cells as xterm draws them: reverse video and
faint text are written as colours, not as flags (*xterm(1)*), and a
double-width character takes two columns, whose layout follows xterm's own
width tables. Lexter's screen holds, for each cell, its codepoints, its wide
bit, a continuation marker in the cells a character covers, and a style id
naming the attributes the host sent (LEXTER-D119, LEXTER-D127,
`src/model.lisp:cell-codepoints@9e93f3f`).

**Decision:** Both screens are turned into rows of one form, a cell for each
column, before they are compared:

- the cell's codepoints, or a mark that the character before it covers it;
- its foreground and background as drawn: the RGB value of a palette index,
  or a default, with reverse video applied;
- its attributes: bold, italic, underline, faint, strikeout, blink, and
  invisible, as the dump gives them.

Lexter's side is made from the text grid and the styles, not from the
records, so that the comparison is of what each terminal holds, and drawing
is left to the comparison of pixels. Which of the dump's details the form
keeps, such as how it writes wide characters, blank cells, and the default
background, is fixed by the first step (LEXTER-DRAFT-xterm-reference-O1).

**Alternatives:**
- Lexter's records, decoded. Not chosen: they hold how Lexter draws, after
  its presentation rules, where the dump holds what xterm holds and draws in
  one.
- Comparing the dump with Lexter's dump in the same XHTML. Not chosen: it
  would make Lexter write a format only for this tool, and the comparison
  would still need a form of its own.

### LEXTER-DRAFT-xterm-reference-D6 — Deliberate differences are reported, and kept on a list of their own

**Status:** Proposed

**Context:** Lexter departs from xterm by design in places: it takes
widths from Unicode 17.0 (LEXTER-D122), where xterm uses tables of its own;
its styles keep no italic or faint attribute
(`src/styles.lisp:style@9e93f3f`); and until Later Formats its handler reads
some attributes that xterm keeps, such as strikethrough and overline, only
in part. A report that shows these on every run hides what is new.

**Decision:** At the steward's direction, the tool does not configure xterm
to hide a deliberate difference. It reports every difference, and a list of
known differences, kept as data beside the tool, sorts those it matches into
a section of their own, after the others. Each entry describes a kind of
difference, such as the width of a set of codepoints or an attribute that
Lexter does not draw, and names the record that makes it deliberate. An
entry no longer matched is reported, so that the list does not outlive the
differences it describes.

**Alternatives:**
- Configuring xterm to match Lexter where it can, such as its width tables.
  Not chosen by the steward: the reference would no longer be xterm as
  programs meet it.
- Leaving deliberate differences in the main report. Not chosen: they would
  bury the faults.

### LEXTER-DRAFT-xterm-reference-D7 — The cursor's position comes from a cursor position report

**Status:** Proposed

**Context:** The XHTML dump may not show the cursor, and a cursor drawn as
reversed colours could not be told from reverse video. A program asks a
terminal where its cursor is with DSR 6, `CSI 6 n`, and the terminal answers
`CSI Pl ; Pc R` (*XTerm Control Sequences*).

**Decision:** After the bytes, the script in xterm writes `CSI 6 n`, reads
the answer from the terminal device, and writes it to a file the tool
reads. Lexter's cursor is read from its screen. The two positions are
compared, and with them whether the cursor waits at the right margin to
wrap, where the answer shows it.

**Alternatives:**
- The cursor from the dump. Not chosen until the first step shows that the
  dump holds it.

### LEXTER-DRAFT-xterm-reference-D8 — The parser and the comparison are in the rig's system, and the tool drives xterm

**Status:** Proposed

**Context:** The headless suite must test the parser of the dump and the
comparison, which need no display, while running xterm needs Xvfb, xterm,
and `mkfontdir`. The rig's system `lexter/test` already replays blobs in a
terminal with no window, and the fixtures' tool `tools/check-fixtures.lisp`
is a script run from the repository's root.

**Decision:** The parser of xterm's dump, the form of a cell, the reading of
Lexter's screen, the comparison, the list of known differences, and the
report are a file of the rig's system, `src/xterm-reference.lisp`, in a
package of its own. A script, `tools/xterm-reference.lisp`, makes the font
directory, starts Xvfb and xterm, collects the dump and the cursor's
position, and runs the comparison over the files it is given, or over the
fixtures by default. The suite tests the parser against a small dump kept in
`tests/fixtures/`, and the comparison against screens built in memory. The
parser reads the form xterm writes, decoding its character references, and
rejects anything else, so it needs no XML library.

**Alternatives:**
- Everything in the script. Not chosen: the suite could not test the parser
  and the comparison.
- A general XML parser, such as Plump or CXML. Not chosen: one program writes
  the dump, in one form, and a new dependency would serve only this tool.

## The Run

For each stream of bytes, at a font, columns, and rows the caller gives:

1. **Fonts.** A temporary directory holds a link to the font file and the
   `fonts.dir` that `mkfontdir` writes there; its XLFD name is read from it
   (LEXTER-DRAFT-xterm-reference-D2).
2. **Display.** Xvfb is started with that directory and the system's
   `misc` fonts on its font path, at a free display.
3. **xterm** is started in an empty working directory, in UTF-8 mode, with
   the font, no border, no scroll bar, the grid's geometry, Lexter's palette
   and the default colours of LEXTER-DRAFT-xterm-reference-D3, and a script
   to run.
4. **The script** sets the terminal device raw, writes the bytes, asks for
   and records the cursor's position, and writes `CSI 1 0 i`
   (LEXTER-DRAFT-xterm-reference-D4, LEXTER-DRAFT-xterm-reference-D7).
5. **Collection.** The tool waits, with a timeout, for the dump and the
   cursor's file to appear in the working directory, then ends xterm.
   Xvfb serves every stream of one run.
6. **Lexter** replays the same bytes in a terminal with no window, at the
   same font and size.
7. **Comparison.** Both screens are put in the form of
   LEXTER-DRAFT-xterm-reference-D5 and compared cell by cell, with the
   cursor's positions.
8. **The report.**

## The Report

For each stream of bytes:

- **A summary:** the cells that differ, the rows they lie in, the cursor's
  positions, and the known differences matched.
- **Each row that differs:** xterm's line and Lexter's, one above the other,
  with a caret under each column that differs.
- **Each cell that differs:** its row and column, and the fields of each
  side that differ, as in

  ```
  r3 c17   xterm "é" fg 7 bold      lexter "e" fg 7
  r5 c40   xterm fg #AA0000 bg default      lexter fg default bg default
  ```

- **Known differences:** the cells matched by each entry of the list, with
  the record the entry names, and the entries that matched nothing
  (LEXTER-DRAFT-xterm-reference-D6).

The report is printed, and the comparison also returns the differences as
data, for use at the REPL.

## Checks

- **The suite, headless,** in a child suite of its own:
  - a small XHTML dump, written by xterm and kept in `tests/fixtures/`,
    parsed into the expected rows: characters, colours, attributes, a wide
    character, and character references;
  - a dump in another form refused;
  - screens of Lexter's built in memory, compared with rows given as data,
    each kind of difference found and nothing else;
  - the list of known differences sorting what it matches, and reporting
    entries that match nothing.
- **The tool** run over the fixtures under Xvfb, its report kept in the Log,
  as the first record of how Lexter and xterm differ.

## Scope and Non-Goals

- **Comparing pixels,** at the steward's direction a later addition:
  capturing xterm's window from Xvfb with `xwd` or CLX's `get-image`, and
  comparing each cell with Lexter's drawn by the CPU renderer, which would
  check glyph choice, width fitting, the underline's place, and bold.
- **Live programs** (LEXTER-DRAFT-xterm-reference-O2).
- **A regression test** of the differences
  (LEXTER-DRAFT-xterm-reference-O3).
- **Scrollback.** The dump holds the screen, and so does the comparison.
- **Changing Lexter** to remove a difference the tool finds: each is a
  finding for the plan whose work it belongs to.

## Tensions and Risks

- **xterm is a reference, not an oracle.** It has faults and choices of its
  own; a difference says the two disagree, and which is right is decided by
  the specifications and the steward, case by case.
- **The dump's form may change** with xterm's version. The parser rejects a
  form it does not know, and the Log records the patch the tool was written
  against.
- **Widths.** Where the two terminals' widths differ, every later column of
  the row differs too; the report must not bury the first cause under its
  consequences, so a row whose characters agree but whose columns shift is
  reported as one difference of width.
- **Timing.** The tool waits for files that xterm writes; a timeout that is
  too short fails on a slow machine, and the wait polls rather than
  sleeping a fixed time.

## Open Questions

### LEXTER-DRAFT-xterm-reference-O1 — How does the dump write wide characters, blanks, default colours, and the cursor?

The manual describes the dump's attributes, but not how it writes a
double-width character and the column it covers, trailing blank cells,
cells in the default background, or the cursor. The first step of the
Roadmap writes dumps of small screens by hand and settles each, and with it
the details of the form of LEXTER-DRAFT-xterm-reference-D5.

### LEXTER-DRAFT-xterm-reference-O2 — Should the tool run live programs in both terminals?

Programs such as editors and pagers draw differently in each terminal when
the terminals answer their queries differently. Running one with the same
answers in both would need a pseudo-terminal of the tool's own between the
program and each terminal, which answers for both; until then, sessions
recorded in one terminal are replayed in both.

### LEXTER-DRAFT-xterm-reference-O3 — Should the differences become a regression test?

The report of the fixtures, once its faults are repaired or listed as
known, could be kept as expected data, so that a new difference fails a
check. It would need xterm and Xvfb wherever the check runs, as the pixel
checksums need a display, and a pinned xterm, as they need a pinned
llvmpipe.

## Prior Art

Table: Prior systems and what this plan draws from each.

| System | What to draw from |
|---|---|
| The test rig ([LEXTER-0010](Log.ScreenshotTestRig.md)) | Recorded bytes replayed deterministically in a terminal with no window, and fixtures kept apart from their expectations |
| xterm's screen dumps (*xterm(1)*) | The screen, written by the terminal itself, as text with colours and attributes |
| vttest (*vttest*) | Terminals tested against xterm's and DEC's behaviour, there checked by eye, here by a tool |
| The prior-art evaluation ([LEXTER-0018](Eval.CellModels.PriorArt.md)) | Reference tests that assert on the screen model rather than on pixels, as Alacritty's and kitty's do |

## Roadmap

The work is built in steps, each recorded in a dated update of a Log of its
own. Each step's open questions are put to the steward before it is built.

1. **The dump.** Dumps of small screens written by hand: wide characters,
   blanks, default colours, reverse video, each attribute, and the cursor
   (LEXTER-DRAFT-xterm-reference-O1); one kept as the suite's fixture.
2. **Running xterm.** The font directory, Xvfb, xterm, the script, and the
   collection of the dump and the cursor's position.
3. **The parser,** and its tests.
4. **The form and the comparison:** Lexter's screen read into the form of a
   cell, and both compared, with their tests.
5. **The report** and the list of known differences.
6. **The fixtures:** the tool run over them, its report recorded.
7. **The Log completed,** with the differences found handed to the plans
   they belong to.

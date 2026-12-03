---
id:            LEXTER-DRAFT-dos-fonts
title:         "Raw DOS Fonts: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "A loader for raw DOS fonts, .F08, .F14, and .F16, 8 pixels wide or 9 as the VGA showed them, mapped by code page 437 (2026-12-01)"
relates-to:
  - LEXTER-0017
  - LEXTER-0044
decisions:
  - LEXTER-DRAFT-dos-fonts-D1
  - LEXTER-DRAFT-dos-fonts-D2
  - LEXTER-DRAFT-dos-fonts-D3
  - LEXTER-DRAFT-dos-fonts-D4
  - LEXTER-DRAFT-dos-fonts-D5
---

# Raw DOS Fonts: Development Log

This document records a step taken at the steward's direction, between the
one-bit tiles ([LEXTER-DRAFT-glyph-tiles](Log.GlyphTiles.md)) and the tile
format of the Later Formats ([LEXTER-0017](Plan.CellModelRevision.md)): a
loader for the fonts that DOS font editors write as `.F08`, `.F14`, and
`.F16` files, so that the fonts of DOS machines and their video boards can
be drawn as they were.

**Date:** 2026-12-01

## Problem

Lexter loaded PCF and BDF fonts, and, through the system `lexter/pbm`, fonts
drawn as a grid of glyphs in a PBM image, with a CP437 font among them. The
fonts of DOS are most often kept as raw fonts: files with no header, 256
glyphs in the order of the code page, each glyph a byte for each of its rows,
the high bit its leftmost pixel. Such a font is 8 pixels wide and its file
256 times its height: 2,048 bytes for 8 by 8, 4,096 for 8 by 16. It carries
no metrics and no map to Unicode. The VGA showed these fonts 9 pixels wide
in text mode: in its line-graphics mode the ninth column repeats the eighth
for bytes 0xC0–0xDF, so that box drawing joins, and is blank for the rest.
The steward gathered nine such fonts in `~/src/chat/dosfonts`.

## Design Decisions

The steward settled LEXTER-DRAFT-dos-fonts-D1 and LEXTER-DRAFT-dos-fonts-D2
before the step was built, and accepted LEXTER-DRAFT-dos-fonts-D3 as it was
proposed; LEXTER-DRAFT-dos-fonts-D4 and LEXTER-DRAFT-dos-fonts-D5 are the
assistant's.

### LEXTER-DRAFT-dos-fonts-D1 — Raw fonts are loaded, and the PBM loader stays

**Status:** Proposed

**Context:** DOS fonts come in several forms: raw fonts; PSF, the Linux
console's format, with a small header and its own Unicode table, in which a
9-by-16 VGA font is already at hand; and FONTX2, the format of Japanese
DOS/V, with a header and, for its 16-by-16 Shift-JIS fonts, a table of code
ranges. The PBM loader reads a CP437 font from an image.

**Decision:** At the steward's direction, the loader reads raw fonts only,
and the PBM loader and its system stay: PBM serves fonts that are not DOS's,
and tile sets, such as Kenney's one-bit tiles converted to gzipped PBM.

**Alternatives:**
- PSF and raw fonts, the PBM loader retired. Not chosen by the steward.
- FONTX2 besides, so that an 8-by-16 font and a 16-by-16 Shift-JIS font
  load as a Japanese chain, the latter's glyphs wide. Not chosen for this
  step by the steward.

### LEXTER-DRAFT-dos-fonts-D2 — A raw font loads 8 pixels wide, or 9 as the VGA showed it

**Status:** Proposed

**Context:** A raw font is 8 pixels wide as stored. The PBM loader's CP437
font is 9 by 16, as DOS looked on a VGA.

**Decision:** At the steward's direction, a raw font loads as it is stored,
8 pixels wide, and with `:vga-9` 9 wide, its ninth column a copy of its
eighth for bytes 0xC0–0xDF and blank for every other byte, as the VGA drew
it in line-graphics mode.

**Alternatives:**
- 9 pixels wide by default. Not chosen by the steward.

### LEXTER-DRAFT-dos-fonts-D3 — The CP437 table is a system of its own, which the core and the telnet client share

**Status:** Proposed

**Context:** A raw font's bytes must be mapped to the codepoints they are
drawn for. The table that maps CP437 to Unicode was the telnet client's,
`+cp437-to-unicode+` in `lexter/telnet`, which depends on `usocket`; the core
`lexter` cannot depend on it, and the telnet client, a standalone library,
does not depend on the core.

**Decision:** The table moves, as it was, to `src/cp437.lisp`, a system of
its own, `lexter/cp437`, with no dependencies, on which both the core and
`lexter/telnet` depend. `lexter/telnet` imports the symbol and exports it
still, so the VT handler and the PBM loader, which name it by that package,
read the same table unchanged. A raw
font is mapped by it by default; `:encoding-table` gives another code page.

**Alternatives:**
- The raw loader in a system that depends on `lexter/telnet`. Not chosen:
  the core's other loaders, and `load-font`, could not reach it.

### LEXTER-DRAFT-dos-fonts-D4 — A font is loaded by its file's extension

**Status:** Proposed

**Context:** Four places chose between the BDF and PCF loaders by a path's
extension: the compositor's font path, the font demo, and the two tools.

**Decision:** `load-font` chooses a loader by the extension: a raw font for
`.F` followed by digits, `.F08`, `.F14`, `.F16`, and the like, a BDF font
for `.bdf`, and otherwise PCF, each gzipped or not, the keys it is given
passed on. The four places call it, so a terminal's `:font-path` and the
font demo's entries take raw fonts, as `:vga-9` among their keys.

### LEXTER-DRAFT-dos-fonts-D5 — A raw font's ascent is one past the last row of its H

**Status:** Proposed

**Context:** The generated glyphs, the underline cursor and the line
glyphs, are placed by the first font's ascent (LEXTER-D89). A raw font has
no metrics; the PBM loader takes its height less 2.

**Decision:** A raw font's ascent is one past the last inked row of its H,
byte 0x48, the baseline on which its capitals stand, or its height less 2
when its H has no ink: 12 for IGSVGA8 and 14 for SPERRYHI, both 8 by 16, and
7 for the 8-by-8 TOSH-SAT.

## Implementation

- **`src/pcf.lisp`:** `src/pcf.lisp:parse-raw-font@2ee8dae`, the font of a raw font's
  bytes, `src/pcf.lisp:%raw-font-ascent@2ee8dae`, and `src/pcf.lisp:load-raw-font@2ee8dae`, which reads a
  file, gzipped or not (LEXTER-DRAFT-dos-fonts-D2,
  LEXTER-DRAFT-dos-fonts-D5); and `src/pcf.lisp:raw-font-path-p@2ee8dae` and
  `src/pcf.lisp:load-font@2ee8dae` (LEXTER-DRAFT-dos-fonts-D4).
- **`src/cp437.lisp`, `src/telnet/packages.lisp`, `lexter.asd`:** the system
  `lexter/cp437`, its table `src/cp437.lisp:+cp437-to-unicode+@2ee8dae` moved
  from `src/telnet/cp437.lisp`, which is removed; `lexter/telnet` imports and
  exports it; the core and the telnet system depend on it
  (LEXTER-DRAFT-dos-fonts-D3).
- **`src/panes/compositor.lisp`, `src/demo.lisp`, `tools/check-fixtures.lisp`,
  `tools/check-tiles.lisp`:** `src/panes/compositor.lisp:%compositor-font-list@2ee8dae`,
  `src/demo.lisp:%load-font@2ee8dae`, `tools/check-fixtures.lisp:%load-font@2ee8dae`,
  and `tools/check-tiles.lisp:check@2ee8dae` load their fonts by `load-font`;
  the font demo's `src/demo.lisp:get-demo-fonts@2ee8dae` lists IGSVGA8,
  SPERRYHI at 9 pixels wide, and TOSH-SAT (LEXTER-DRAFT-dos-fonts-D4).
- **`src/unix-term.lisp`, `src/panes/compositor.lisp`:** the docstrings of a
  font path, in `src/unix-term.lisp:make-terminal@2ee8dae`,
  `src/unix-term.lisp:run-terminal@2ee8dae`,
  `src/panes/compositor.lisp:make-paned-compositor@2ee8dae`, and
  `src/panes/compositor.lisp:run-paned-terminal@2ee8dae`, name the raw fonts.

### Tests

`tests/test-raw-fonts.lisp`, a suite of its own, `raw-fonts`, with no GL,
its fonts built in memory as bytes by `tests/test-raw-fonts.lisp:raw-font-octets@2ee8dae`:

- **Glyphs:** 256 glyphs of a byte a row, the high bit left, 8 pixels wide
  and as high as the length divided by 256,
  `tests/test-raw-fonts.lisp:a-raw-font-is-256-glyphs-of-a-byte-a-row-high-bit-left@2ee8dae`; lengths of
  no whole number of rows, or of more than 32, refused,
  `tests/test-raw-fonts.lisp:a-raw-font-of-another-length-is-refused@2ee8dae`.
- **The ninth column:** copied for 0xC0–0xDF, at both ends of that range,
  and blank for the bytes beside it,
  `tests/test-raw-fonts.lisp:the-vga-s-ninth-column-continues-only-line-graphics@2ee8dae`.
- **The code page:** CP437 by default, byte 0 without a codepoint; another
  table as it says, `tests/test-raw-fonts.lisp:a-raw-font-s-bytes-are-mapped-by-its-code-page@2ee8dae`.
- **The ascent:** one past the H's last row, or the height less 2,
  `tests/test-raw-fonts.lisp:a-raw-font-s-ascent-is-one-past-its-h@2ee8dae`.
- **The atlas:** a raw font's glyph packed at its codepoint,
  `tests/test-raw-fonts.lisp:a-raw-font-packs-into-an-atlas-at-its-codepoints@2ee8dae`.
- **Loading:** the extensions that name raw fonts, gzipped or not, and those
  that do not; a raw font written to a temporary file, loaded by `load-font`
  with `:vga-9`, `tests/test-raw-fonts.lisp:a-font-is-loaded-by-its-extension@2ee8dae`.

### Faults injected

Each was caught by the tests named:

- The low bit taken as the leftmost pixel: the glyphs test and the
  ninth-column test.
- The ninth column copied for every byte, or from the first column: the
  ninth-column test.
- Byte 0 given a codepoint: the code-page test.
- The ascent one short: the ascent test.
- A gzipped path's suffix not stripped: the loading test.
- Fonts of more than 32 rows allowed: the length test.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1464
  checks: 1458 pass and 6 fail, the reproduction tests of LEXTER-O25,
  LEXTER-O31, and LEXTER-O34, as before.
- **The fonts.** IGSVGA8.F16 and SPERRYHI.F16 load 8 by 16, or 9 by 16 with
  `:vga-9`, and TOSH-SAT.F08 8 by 8, each with 255 codepoints. Text, box
  drawing, shading, CP437's symbols, accented letters, and Greek, drawn by
  the CPU renderer and read back, sit at their codepoints; the box drawing
  joins at 8 and at 9 pixels wide, and at 9 the double and single lines run
  through the ninth column as the VGA drew them. SPERRYHI draws byte 0xE2,
  CP437's Γ, as a γ: the font's own drawing.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture in its
  three configurations, on the GPU and the CPU renderer, on the NVIDIA
  driver and the pinned llvmpipe; `tools/check-tiles.lisp` matches its scene.
- **The table's move.** `lexter/telnet` loads alone and gives the table;
  `lexter/pbm` loads `cp437.pbm` as before, 9 by 16 with 255 codepoints.
- **The demos.** `run-font-demo` ran in a window with its fourteen fonts,
  the three DOS fonts among them; a terminal ran Bash in IGSVGA8 by its
  `:font-path`, 80 by 24 cells of 8 by 16 at scale 2.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

## Files

Table: Files changed by this step.

| File | Action | Description |
|---|---|---|
| `src/pcf.lisp` | Modified | The raw font loader, and `load-font` |
| `src/packages.lisp` | Modified | Their exports |
| `src/cp437.lisp` | Created | The CP437 table, moved, in a system of its own |
| `src/telnet/cp437.lisp` | Removed | Moved to `src/cp437.lisp` |
| `src/telnet/packages.lisp` | Modified | The table imported and exported |
| `lexter.asd` | Modified | `lexter/cp437`; the core and telnet depend on it; the suite's file |
| `src/panes/compositor.lisp` | Modified | Fonts loaded by `load-font`; docstrings |
| `src/unix-term.lisp` | Modified | Docstrings of the font path |
| `src/demo.lisp` | Modified | Fonts loaded by `load-font`; the DOS fonts in the list |
| `tools/check-fixtures.lisp` | Modified | Fonts loaded by `load-font` |
| `tools/check-tiles.lisp` | Modified | Fonts loaded by `load-font` |
| `tests/test-raw-fonts.lisp` | Created | The suite `raw-fonts` |
| `tests/helpers.lisp` | Modified | The suite `raw-fonts` among the fast suites |

## Outstanding Work

- **Other formats:** PSF, and FONTX2 with its Shift-JIS fonts, should the
  steward want them (LEXTER-DRAFT-dos-fonts-D1).
- **Other code pages,** as tables beside CP437's, for fonts drawn for them;
  `:encoding-table` takes them now (LEXTER-DRAFT-dos-fonts-D3).

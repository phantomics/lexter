---
id:            LEXTER-DRAFT-font-discovery
title:         "Font Discovery and Font Chains: Development Plan"
genre:         Plan
scope:         component
project:       Lexter
component:     fonts
language:      en
status:        Accepted
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-24
provenance:
  assistant:   opencode
  session:     "Font discovery, font chains, and PBM sheets, after the Phase 5 font demo (2026-11-23)"
relates-to:
  - LEXTER-0030
  - LEXTER-0017
  - LEXTER-0007
  - STACKS-DRAFT-stacks
decisions:
  - LEXTER-DRAFT-font-discovery-D1
  - LEXTER-DRAFT-font-discovery-D2
  - LEXTER-DRAFT-font-discovery-D3
  - LEXTER-DRAFT-font-discovery-D4
  - LEXTER-DRAFT-font-discovery-D5
  - LEXTER-DRAFT-font-discovery-D6
  - LEXTER-DRAFT-font-discovery-D7
  - LEXTER-DRAFT-font-discovery-D8
  - LEXTER-DRAFT-font-discovery-D9
  - LEXTER-DRAFT-font-discovery-D10
open-questions:
  - LEXTER-DRAFT-font-discovery-O1
  - LEXTER-DRAFT-font-discovery-O2
  - LEXTER-DRAFT-font-discovery-O3
cites:
  - title:    "fontconfig"
    locator:  "freedesktop.org/wiki/Software/fontconfig: fc-list patterns, the font cache, and conf.d/70-no-bitmaps.conf"
    external: true
  - title:    "CSS Fonts Module Level 4"
    locator:  "w3.org/TR/css-fonts-4: the font-family fallback list, and the unicode-range descriptor of @font-face"
    external: true
  - title:    "X Logical Font Description Conventions"
    locator:  "X Consortium, XLFD version 1.5: font names, the SPACING and CHARSET_REGISTRY properties, and font paths"
    external: true
  - title:    "Dwarf Fortress and libtcod tilesets"
    locator:  "Dwarf Fortress wiki, Tileset; libtcod documentation: CP437 glyphs in an image of 16 by 16 tiles"
    external: true
  - title:    "cl-netpbm"
    locator:  "Quicklisp cl-netpbm-20201016-hg, src/main.lisp: each PBM bit read as (- 1 bit), so that black is 0, as its test 1x1-black.ascii.pbm holds"
    external: true
  - title:    "mkfontdir(1) and fonts.dir"
    locator:  "X.Org: mkfontdir writes each font directory's fonts.dir, an index of its files and their XLFD names, which xset fp adds to the font path"
    external: true
  - title:    "PC Screen Font (PSF)"
    locator:  "Linux kbd project, the psf and psf2 formats of the console's fonts, setfont(8): 256 or 512 glyphs with an optional table of Unicode values"
    external: true
  - title:    "Netpbm PBM format"
    locator:  "netpbm.sourceforge.net/doc/pbm.html: the P4 header, comments, and rows padded to whole bytes"
    external: true
  - title:    "SpecOps CP437 codec"
    locator:  "SpecOps repository, mod/map/cp437/cp437.lisp, cp437-code @ fe97c62: row #x20 gives the backslash at 0x22"
    external: true
  - title:    "April APL compiler"
    locator:  "github.com/phantomics/april"
    external: true
---

# Font Discovery and Font Chains: Development Plan

This document plans how Lexter finds the fonts on a machine and loads one or
several of them for its glyph atlas. A search scans directories for font
files Lexter can read, reads only their headers, and presents a list. A load
function takes a font, or an ordered list of them, and gives the atlas its
*font chain*. In a chain the first font that covers a codepoint supplies its
glyph, as [LEXTER-0017](Plan.CellModelRevision.md) has it, and a member may
be limited to some codepoints. PBM images of 16 by 16 glyphs become a font
format beside PCF and BDF. The functions are provisional: the catalog meant
to replace the search is Stacks, whose Survey models font files, palettes,
and font stacks as a candidate content type
([STACKS-DRAFT-stacks](../../../lisp/stacks/doc/Survey.Stacks.md#the-lexter-case)).
The font selector itself waits for its own survey (LEXTER-D111).

## Problem

- **Fonts are named by hand.** Every entry point takes a font by its path:
  `run-demo`, `run-cjk-demo`, the compositor's `:font-path`, the rig's
  `check-record-drawing`, and the multi-font demo's list
  (`src/demo.lisp:get-demo-fonts@65b5372`). Nothing finds the fonts a
  machine has.
- **Relative paths depend on the REPL.** A default of `../` resolves against
  `*default-pathname-defaults*`, which each way of starting Lisp sets
  differently. The multi-font demo now resolves its fonts against the
  repository, but the other entry points do not.
- **The system's bitmap fonts are hidden.** `/usr/share/fonts/X11` on the
  steward's machine holds 1,158 PCF files, but fontconfig lists none of
  them, because `70-no-bitmaps.conf` excludes them (*fontconfig*). Most are
  proportional, of no use in a terminal.
- **The chain has no form a user can write.** The atlas already takes an
  ordered list of fonts (`src/atlas.lisp:%plan-atlas@cd7b69f`), and the
  compositor takes it as `:fonts`. But a user has to load each font and
  build the list, and a member supplies every codepoint it covers. A font
  chosen for its Latin letters would also take Unifont's place for its box
  drawing.
- **PBM sheets load by a fixed rule.** `load-pbm-font`, in the optional
  system `lexter/pbm`, takes the image's white as ink, as `cl-netpbm`
  inverts PBM's bits (*cl-netpbm*), though its comment says black
  (`src/pbm.lisp:load-pbm-font@65b5372`). The steward's CP437 sheets, white
  on black, load the right way round; a sheet black on white would load
  inverted. It depends on `cl-netpbm`, an optional system, and nothing
  calls it.

## Goals

- A search, `find-fonts`, that lists the usable fonts of one or more
  directories quickly, with the facts a user chooses by.
- A load function, `load-fonts`, that takes a font or a chain, written as
  plain data, and returns the atlas's font list.
- Chains whose members may be limited to ranges of codepoints.
- PBM sheets of 16 by 16 glyphs as a font format, read correctly whatever
  their colours.
- Font directories that do not depend on how Lisp was started.
- Nothing that a later catalog, Stacks, would have to undo.

## Settled Decisions

### LEXTER-DRAFT-font-discovery-D1 — Fonts are found by searching directories for descriptors

**Status:** Accepted

**Context:** Lexter reads PCF, gzipped PCF, and BDF fonts, and will read
PBM sheets (LEXTER-DRAFT-font-discovery-D7). A user choosing a font needs
to see which fonts there are, and which can share a chain.

**Decision:** `find-fonts` takes a directory, or by default the font
directories (LEXTER-DRAFT-font-discovery-D9), and an option to search
beneath it. It finds the files whose names end in `.pcf`, `.pcf.gz`,
`.bdf`, `.bdf.gz`, or `.pbm`, and returns a list of descriptors
(LEXTER-DRAFT-font-discovery-D3) of the fonts it can use. Proportional
fonts, and files it cannot read as fonts, are left out unless asked for,
each with its reason. `print-fonts` lists descriptors at the REPL, grouped
by cell size, since only fonts of one cell size can share a chain.

**Alternatives:**
- Ask fontconfig, through `fc-list`. Not chosen: it hides bitmap fonts on
  common configurations, does not read PBM, and is a program outside Lisp.
- Keep naming fonts by path. Not chosen: it is the problem.

### LEXTER-DRAFT-font-discovery-D2 — The search reads headers, not bitmaps

**Status:** Accepted

**Context:** Loading a font reads all of its bitmaps: 0.6 seconds for
Unifont's 58,317 glyphs. A search of a thousand files cannot load each.

**Decision:** The search reads what a descriptor needs, and no glyph's
bitmap. The cell size and the wide glyphs are found as the full loads find
them, by the same functions, as
[LEXTER-0007](Log.EnhancedDualWidth.md) settled them for dual-width fonts:
- **PCF:** the table of contents; the properties table, for the family,
  weight, pixel size, spacing, and charset; the metrics table, every
  glyph's metrics, whose number is the glyph count; the accelerators,
  `BDF_ACCELERATORS` or else `ACCELERATORS`, whose ascent and descent give
  the cell's height; and the encodings table. The cell's width is detected
  from the metrics and the encodings, the advance of the reference ASCII
  glyphs (`src/pcf.lisp:%detect-cell-width@65b5372`), and a glyph whose
  advance exceeds it is wide. The bitmaps table is not read. The table of
  contents, the properties table, and the metrics are declared as SpecOps
  manifests, as the PBM header is (LEXTER-DRAFT-font-discovery-D8). Each
  PCF table states its own byte order, and the metrics table whether its
  metrics are compressed, so such a table has a manifest for each form.
- **BDF:** the header's `FONTBOUNDINGBOX`, `FONT_ASCENT`, and `CHARS`, the
  glyph count, and the properties between `STARTPROPERTIES` and
  `ENDPROPERTIES`; then, for each glyph, its `ENCODING` and `DWIDTH` lines,
  a `DWIDTH` beyond the cell's width marking a wide glyph, skipping the
  lines from `BITMAP` to `ENDCHAR`. BDF is text, read line by line as
  `load-bdf` reads it.
- **PBM:** the header, and the glyph size in the file's name.

A gzipped file is still decompressed whole. The cell size a descriptor
gives must be the one the full load gives, and a tool checks this for every
font in the font directories.

**Alternatives:**
- Load each font fully. Not chosen: seconds for a hundred fonts.
- Keep a cache of descriptors. Not chosen yet: it is
  LEXTER-DRAFT-font-discovery-O3.

### LEXTER-DRAFT-font-discovery-D3 — A descriptor holds the facts a catalog would

**Status:** Accepted

**Context:** A descriptor is what the search presents, and what a chain may
name. Stacks would catalogue the same facts as facets of a font file.

**Decision:** A descriptor is a structure of:
- the font's path, and its format, `:pcf`, `:bdf`, or `:pbm`;
- its family, weight, and pixel size;
- its cell width and height;
- its spacing, `:monospaced`, `:charcell`, or `:proportional`;
- its glyph count, and whether it has double-width glyphs;
- its encoding: the charset of a PCF or BDF font, or the code page of a PBM
  sheet.

A descriptor of a font the search could not use also holds the reason. Its
fields are the facets the Stacks Survey names for font files, so that a
catalogued font maps onto a descriptor and back.

**Alternatives:**
- A property list. Not chosen: a structure documents its fields and
  catches misspelt ones.

### LEXTER-DRAFT-font-discovery-D4 — A chain is written as plain data and loaded into the atlas's font list

**Status:** Accepted

**Context:** The atlas plans its glyphs from an ordered list of fonts: for
each codepoint, the first font in the list that covers it supplies the
glyph, and width fitting chooses the first font whose glyph has the wanted
width (LEXTER-0017). Only fonts of one cell size can share the list.

**Decision:** `load-fonts` takes a chain spec and returns the list of
loaded fonts that `pack-atlas`, `build-atlas`, and the compositor's
`:fonts` take. A spec is a member, or a list of members, first member
first. A member is:
- a path, absolute, or relative to the font directories, searched in
  order;
- a descriptor;
- a list of a path or a descriptor and load keys: `:cell-width` and
  `:cell-height`, as `load-bdf` takes them; `:encoding` and `:ink`, for a
  PBM sheet; and `:ranges` (LEXTER-DRAFT-font-discovery-D5).

A list whose second element is a keyword is one member; any other list is a
list of members. A spec of paths holds only strings, keywords, integers,
and lists, so it can be written in a configuration, printed, and read back.
It is also what a Stacks font stack would resolve to.

**Alternatives:**
- A chain object with its own class. Not chosen: plain data is what a
  configuration and a later catalog can both hold.

### LEXTER-DRAFT-font-discovery-D5 — A member may supply only some codepoints

**Status:** Accepted

**Context:** A chain's typical use puts a favourite 8 by 16 font for Latin
text before Unifont, for Unifont's coverage. With precedence over whole
fonts, the favourite font also supplies whatever else it covers, such as
box drawing, where the user may prefer Unifont's. CSS's `unicode-range`
limits an `@font-face` to some codepoints for the same reason
(*CSS Fonts Module Level 4*).

**Decision:** A member's `:ranges` is a list of inclusive pairs of
codepoints, such as `((#x20 #x7E) (#xA0 #x17F))`. The member's font is
loaded and its encoding table restricted to those codepoints, so that the
atlas's planning and width fitting see a font that covers no others. The
atlas is unchanged.

**Alternatives:**
- Ranges handled by the atlas's planning. Not chosen: the planning would
  need a second rule, where restricting the font needs none.
- Named blocks, such as `:latin`. Not chosen yet: pairs are exact, and
  names can be added over them.

### LEXTER-DRAFT-font-discovery-D6 — A chain's cell sizes are checked when it is loaded

**Status:** Accepted

**Context:** The atlas signals an error when the fonts of a chain differ in
cell size, without naming the font or the sizes
(`src/atlas.lisp:%check-cell-sizes@cd7b69f`).

**Decision:** `load-fonts` checks the members' cell sizes, after any
overrides, and signals an error naming the member whose cell size differs
from the first member's, and both sizes.

**Alternatives:**
- Leave the check to the atlas. Not chosen: the error comes too late to name
  the member as the user wrote it.

### LEXTER-DRAFT-font-discovery-D7 — A PBM sheet is 16 by 16 glyphs, its glyph size in its name

**Status:** Accepted

**Context:** A PBM image holds no glyph size, no codepoints, and no ink
colour, only bits. Roguelike tilesets lay CP437 out as 16 by 16 tiles
(*Dwarf Fortress and libtcod tilesets*). The steward's CP437 sheets are 9
by 16 glyphs in 32 columns and 8 rows, white on black.

**Decision:**
- **The layout.** A sheet is exactly 16 glyphs across and 16 down, 256
  glyphs read row by row, all narrow.
- **The name.** The file's name carries the glyph size as a token `WxH`,
  checked against the image's size divided by 16; a sheet whose name has
  none is not a font. It may carry an encoding token. Tokens are separated
  by `-`, `_`, and `.`, as in `vga-9x16.cp437.pbm` or `cp437-8x16.pbm`.
- **The codepoints.** An encoding token names a SpecOps codec, such as
  `cp437`, `cp037`, or `cp310`, and byte N takes the codepoint the codec
  gives for N; a byte the codec has none for has no glyph. Without a
  token, byte N is U+00NN, Latin-1. A member's `:encoding` overrides the
  name.
- **The ink** is the less common colour across the whole sheet, so that a
  sheet loads correctly white on black or black on white; with exactly as
  many of each, black, PBM's ink. A member's `:ink`, `:black` or `:white`,
  overrides it.
- **Other layouts** are converted outside Lexter. The steward retiles his
  sheets with this function, run by the April compiler, whose left
  argument is the glyph height and width and whose right is the sheet's
  bit matrix:

  ```apl
  retile←{(16×⍺)⍴(⎕IO+0 2 1 3)⍉(16 16,⍺)⍴(⎕IO+0 2 1 3)⍉(,⍉2 2⍴((⍴⍵)÷⍺),⍺)⍴⍵}
  ```

  `16 9 retile sheet` turns a sheet of 128 by 288 bits into one of 256 by
  144, glyph *k* at row ⌊*k*÷16⌋ and column 16|*k* of the grid.

**Alternatives:**
- Any grid of 256 glyphs, the glyph size from the name. Not chosen by the
  steward: one layout is a consistent model, and the size in the name is
  checked against it.
- Every sheet taken as CP437. Not chosen: other code pages and Latin-1
  sheets exist.
- PBM's black as ink always. Not chosen: it inverts the steward's sheets.

### LEXTER-DRAFT-font-discovery-D8 — PBM is read in the core, its header a SpecOps manifest

**Status:** Accepted

**Context:** `lexter/pbm` reads PBM through `cl-netpbm`, an optional
system, and maps CP437 through Telnet's table. The search should list PBM
sheets without loading an optional system. Lexter already declares its
binary formats as SpecOps manifests (`src/manifests.lisp`).

**Decision:** The core font module reads P4, the binary PBM, itself:
- **The header** is a SpecOps manifest of the header as it stands: the
  constant magic `P4`, then the width and height, each an ASCII token read
  by a stop rule (*Netpbm PBM format*). The header may hold any whitespace
  between its tokens, and `#` comments, as GIMP writes them, which a stop
  rule cannot now leave out of a field's value: its `feed` can only go on,
  keep, or drop the element that ends the field, and its `trailer` can drop
  only the elements at the end. SpecOps is first extended (the Roadmap's
  first step) with a fourth result of `feed`, `:skip`, by which an element
  is passed over, neither data nor delimiter, in the protocol's generic
  functions and in its inlined effectors alike. The token's rule then skips
  whitespace and comments before the digits, keeps the digits, and drops
  the one whitespace byte that ends them, so that `unmarshal`'s
  `(:end t)` gives where the bits begin. Writing through the same manifest
  gives a header with one space after each token.
- **The bits** are read by position after the header, each row padded to
  whole bytes. A manifest cannot take their count, ⌈W÷8⌉×H, from a
  computation, as a `:count` is a constant or an earlier field; this is
  worth recording in SpecOps.
- **The codecs** are SpecOps's, from `specops.map.cp437` and
  `specops.map.ebcdic`. SpecOps's CP437 table gives the backslash at 0x22
  and has no double quote (*SpecOps CP437 codec*); it is fixed in SpecOps,
  with a test, before Lexter uses it.
- **`load-pbm-font`** takes `(path &key cell-width cell-height encoding
  ink)`, as `load-bdf` takes its keys, and `lexter/pbm`, `cl-netpbm`, and
  `load-cp437-font` are retired.

P1, the ASCII PBM, is left for later.

**Alternatives:**
- Keep `lexter/pbm`, fixed. Not chosen: the search would list PBM sheets
  only when an optional system is loaded.
- Lexter's Telnet table for CP437. Not chosen: SpecOps's codecs give other
  code pages as well, once its table is fixed.
- A pass before the manifest that drops the header's comments and
  whitespace, and a manifest of the canonical header it leaves. Not chosen:
  the pass would find the tokens itself, leaving the manifest little to do,
  and would stay a workaround in Lexter for what SpecOps can be made to do.
- A stop rule as SpecOps has it, the token's digits taken from a value that
  holds the comments too. Not chosen: the field's value would be neither
  the file's text nor the number.
- A header reader written by hand, with no manifest. Not chosen: the format
  would not be declared, and headers could not be written through it.

### LEXTER-DRAFT-font-discovery-D9 — Font directories do not depend on how Lisp was started

**Status:** Accepted

**Context:** Lexter's fonts live beside its repository, in `~/src/chat`, by
the steward's arrangement, and the entry points name them as `../`.

**Decision:** `*font-directories*` is a list of directories, by default the
one that holds the repository, `(asdf:system-relative-pathname :lexter
"../")`. A user adds others, such as `/usr/share/fonts/X11/misc/`. A
relative path in a chain spec is sought in them in order. The entry points
that name fonts by `../` take their defaults through them: `run-demo`,
`run-cjk-demo`, `run-font-demo`, and the rig's `check-record-drawing`.
`run-font-demo` shows the fonts `find-fonts` finds, and `get-demo-fonts`
is retired. The fixtures' tool keeps its paths, as it is run from the
repository's root.

**Alternatives:**
- The current directory. Not chosen: it is the problem.
- An environment variable. Not chosen: a Lisp variable is set where Lexter
  is configured, and an environment variable can still set it.

### LEXTER-DRAFT-font-discovery-D10 — Stacks is the later model, and Lexter does not depend on it now

**Status:** Accepted

**Context:** Stacks, a catalog of things by their facets, has no code yet.
Its Survey names Lexter's font files, palettes, and font stacks as a
candidate content type (STACKS-DRAFT-stacks).

**Decision:** The search stands in for a catalog query and the descriptor
for a catalogued font; a chain spec is what a Stacks font stack would
resolve to. Lexter takes no dependency on Stacks. When Stacks exists, a
system of its own, depending on both, makes a Stacks-backed source of
descriptors and chains; Stacks itself never depends on Lexter. The choice
of the font a terminal uses stays in Lexter's configuration, naming what
the catalog holds.

**Alternatives:**
- Wait for Stacks. Not chosen: fonts need finding now, and Stacks needs a
  client to test against.
- Build the catalog into Lexter. Not chosen: it is the reinvented library
  that Stacks exists to replace.

## The Search

`find-fonts` gives descriptors, and `print-fonts` lists them, a group for
each cell size, as:

```
8x16   unifont-17.0.04.pcf.gz  Unifont Medium   PCF  58317 glyphs, wide
8x16   cp437-8x16.pbm          cp437            PBM    255 glyphs
10x18  terminus-18n.pcf        Terminus Medium  PCF    891 glyphs
10x18  terminus-18b.pcf        Terminus Bold    PCF    891 glyphs
```

The fonts of a group can share a chain. With `:unusable t` the search also
gives proportional fonts and files it could not read, each with its reason,
such as "proportional" or "no glyph size in its name".

## Font Chains

Chain specs, each loaded into the font list of an atlas:

```lisp
;; One font
(load-fonts "terminus-18n.pcf")

;; Unifont's coverage, with Latin letters from a favourite font
(load-fonts '(("favourite-8x16.pcf" :ranges ((#x20 #x7E) (#xA0 #x17F)))
              "unifont-17.0.04.pcf.gz"))

;; A CP437 sheet's box drawing and blocks in front of Unifont
(load-fonts '(("cp437-8x16.pbm" :ranges ((#x2500 #x259F)))
              "unifont-17.0.04.pcf.gz"))
```

The rule that chooses a glyph is the atlas's, unchanged: the first member
covering the codepoint, after ranges, at the width the width policy gives,
fitted as LEXTER-0017 describes.

## Checks

- **A suite, `fonts`,** headless:
  - BDF fonts written to a temporary directory, found and described;
  - a small PCF fixture, converted from the suite's BDF with `bdftopcf` and
    kept in `tests/fixtures/`, its properties and cell size read from its
    header;
  - PBM sheets written through the manifest, white on black and black on
    white, loaded to the same glyphs, with and without an encoding token;
    a name with no size, and a size the image does not match, refused;
  - a chain with ranges, packed into an atlas, in which the restricted
    member supplies its ranges and the next member the rest;
  - a chain of two cell sizes refused, naming the member;
  - a relative path found in the font directories, in order.
- **A tool** compares every descriptor's cell size with its font's full
  load, over the font directories.
- **SpecOps's own suite** gains a test of the CP437 codec at 0x22 and 0x5C,
  and tests of `:skip`: elements passed over before, between, and after
  data, by the generic functions and by the inlined effectors, with limits
  counting only the elements kept.

## Scope and Non-Goals

- **The font selector,** which waits for its survey (LEXTER-D111).
- **Switching the font of a running terminal**
  (LEXTER-DRAFT-font-discovery-O1).
- **Stacks** itself, and the bridge to it (LEXTER-DRAFT-font-discovery-D10).
- **Other formats:** PSF console fonts, P1 PBM, and scalable fonts.
- **Telnet's CP437 table,** which may later move onto SpecOps's codec.

## Tensions and Risks

- **Header and load must agree.** A descriptor whose cell size differs from
  the loaded font's would offer a chain that fails; the tool of the checks
  guards it, and the header readers share the loaders' rules.
- **Gzip is read whole.** A search over many gzipped fonts decompresses
  each, which bounds how quick it is.
- **A sheet's name can be wrong.** A Latin-1 default for a sheet of another
  code page puts its glyphs at the wrong codepoints; only the name or the
  member's keys say otherwise.
- **SpecOps changes first.** The CP437 fix and the stop rules' `:skip` land
  in another repository, with records and tests of their own, before the
  PBM reader can use them. `:skip` changes a protocol other formats use, so
  it must leave every existing rule as it is.

## Open Questions

### LEXTER-DRAFT-font-discovery-O1 — How does a running terminal change its font?

A new chain means a new atlas, and records that name positions in the old
one. Whether the compositor rebuilds its atlas and recomposes every pane,
and what happens to the overlays and the scrollback, is for the selector's
survey.

### LEXTER-DRAFT-font-discovery-O2 — Are palettes found the same way?

Palettes are files of several formats, and in-image objects. A provisional
search for them, beside the fonts', would give the selector palettes to
preview fonts in, as the Stacks Survey's palettes would later.

### LEXTER-DRAFT-font-discovery-O3 — Are descriptors kept between searches?

A cache keyed by path, size, and modification time would make a second
search of a large directory quick. It is a small catalog of its own, and
may be better left to Stacks.

## Prior Art

Table: Prior systems and what this plan draws from each.

| System | What to draw from |
|---|---|
| fontconfig | Fonts described by properties and found by pattern; and a configuration that hides bitmap fonts, which is why Lexter searches for itself |
| CSS font stacks | A fallback list of fonts, each supplying what the earlier lack, and `unicode-range` to limit a member to some codepoints |
| XLFD | The properties a PCF or BDF font carries: family, weight, pixel size, spacing, charset |
| Dwarf Fortress and libtcod tilesets | CP437 glyphs laid out as an image of 16 by 16 tiles |
| X11's `fonts.dir` and `mkfontdir` | An index of the fonts in a directory, with their names, written once and read by the server: a search done ahead, and a cache of descriptors (LEXTER-DRAFT-font-discovery-O3) |
| PSF console fonts | A fixed number of glyphs of one cell size, with a table that gives each glyph its Unicode values: the format's own answer to a PBM sheet's code page |
| Stacks (STACKS-DRAFT-stacks) | The later catalog: font files as referents with facets, and font stacks as compound referents |

## Roadmap

1. **SpecOps:** its CP437 table fixed, and the stop rules' `:skip` added,
   each with its tests and records, in SpecOps.
2. **PBM sheets:** the header manifest, the reader, the ink, the codecs,
   and `load-pbm-font`; `lexter/pbm` retired.
3. **Headers:** the PCF and BDF header readers, and the descriptor.
4. **The search:** `find-fonts`, `print-fonts`, and the font directories.
5. **Chains:** `load-fonts`, its ranges, and its check of cell sizes.
6. **The entry points** moved onto the font directories and the search.
7. **The Log.**

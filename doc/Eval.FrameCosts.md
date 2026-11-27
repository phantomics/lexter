---
id:            LEXTER-0034
title:         "Frame Costs: Trade-off Evaluation"
genre:         Eval
subtype:       tradeoff
scope:         project
project:       Lexter
language:      en
status:        Accepted
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-26
provenance:
  assistant:   opencode
  session:     "Phase 6's efficiency, the measurement step, and an xterm reference (2026-11-24 to 2026-11-26); the measurement's results and departures (2026-11-27)"
relates-to:
  - LEXTER-DRAFT-frame-costs-log
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0013
  - LEXTER-0008
  - LEXTER-0027
  - LEXTER-0028
  - LEXTER-0030
  - LEXTER-0031
cites:
  - title:    "OpenGL 3.3 core profile specification"
    locator:  "Section 4.1.13, timer queries: TIME_ELAPSED, and GetQueryObjectui64v for a result read later"
    external: true
  - title:    "EGL_EXT_buffer_age and GLX_EXT_buffer_age"
    locator:  "Khronos EGL and OpenGL extension registries: BACK_BUFFER_AGE_EXT, queried through glXQueryDrawable"
    external: true
  - title:    "GLFW window guide"
    locator:  "glfw.org/docs/latest/window_guide.html: glfwSwapInterval, and the platform's default interval when it is not called"
    external: true
  - title:    "xterm source"
    locator:  "invisible-island.net/xterm, util.c: scrolling_copy_area, which scrolls by copying the window's pixels"
    external: true
  - title:    "foot source"
    locator:  "codeberg.org/dnkl/foot, render.c: grid_render_scroll, scroll damage applied by moving rows already drawn"
    external: true
---

# Frame Costs: Trade-off Evaluation

This document evaluates where Lexter spends the time of a frame, and how
much each way of spending less would save, to decide whether Phase 6 of the
cell-model revision ([LEXTER-0017](Plan.CellModelRevision.md)), partial
redraw, is built, in what form, and what else is worth doing for efficiency
in large windows. Phase 6 redraws only damaged rows, which the drawn rows of
the cell-model architecture ([LEXTER-0016](Arch.CellModel.md), LEXTER-D113)
and the overlay list's damage planner (LEXTER-D145) already identify, and
needs a target that keeps its pixels between frames
(LEXTER-O64). Its saving is the GPU's work on
the rows that did not change; whether that is large enough to matter, and
whether other costs are larger, is not known, because nothing has been
measured. The measurement is described here, and its results will be added
to this document; until then it holds the method and the options, and no
verdict.

## Method

### What a frame costs now

A frame is drawn only when something has changed: the compositor's tick
renders when a pane has dirty rows, the window was resized, the blink phase
toggled, or the overlay list changed
(`src/panes/compositor.lisp:gui-tick@9e93f3f`). A frame drawn costs:

- **On the CPU:** reading and parsing the panes' output; flushing the panes
  into the composed grid, which builds the dirty rows of each terminal screen
  from its text and styles (LEXTER-D124); uploading the panes' palettes;
  building the overlay list afresh and comparing it with the last one drawn;
  uploading the swatch store's new entries and the rows whose change stamps
  are newer (`src/grid.lisp:plan-record-uploads@9e93f3f`); and issuing two
  instanced draws (`src/renderer.lisp:render-frame@9e93f3f`).
- **On the GPU:** the vertices of every cell, and the fragment shader for
  every pixel of the grid, each of which decodes its record and fetches its
  glyphs, its swatch, and its palette entry; then the overlay list.
- **Presenting:** the buffer swap, after which the desktop's compositor, if
  one runs, composites the whole window. No swap interval is set
  (`src/panes/compositor.lisp:gui-tick@9e93f3f`), so whether the swap waits
  for vertical blank is the driver's default (*GLFW window guide*).

Between ticks, the dispatcher polls GLFW's events and sleeps for one
millisecond (`src/gui.lisp:run-gui-loop@9e93f3f`), so an idle Lexter wakes
about a thousand times a second, and each wake polls every pane.

### Instruments

At the steward's direction, the instruments live in the compositor, off by
default, so that the measurements can be taken again as Lexter changes; a
compositor whose statistics are off does no more work than now.

- **A frame-statistics object** on the compositor, absent by default and
  made by a function that turns it on. While it exists, each tick records,
  into preallocated arrays that hold the last *N* ticks, so that recording
  allocates nothing:
  - the wall-clock time of each stage of the tick: processing output,
    flushing, uploading palettes, building and comparing the overlay list,
    uploading swatches, uploading records, issuing the draws, presenting the
    offscreen target when it is on, and swapping;
  - whether a frame was drawn, and the bytes of output processed;
  - the rows uploaded, and the rows partial redraw *would* have redrawn: the
    union of the dirty rows, the rows whose clock bit is set when that clock
    moved, and the rows `plan-overlay-damage` gives
    (`src/overlays.lisp:plan-overlay-damage@9e93f3f`), computed and
    discarded, so that Phase 6's saving is predicted without building it.
- **GPU timer queries** around the grid's pass, the overlay pass, and the
  offscreen target's blit when it is on, with `TIME_ELAPSED` (*OpenGL 3.3
  core profile specification*). Queries are kept in a ring and read a few
  frames later, so that waiting for a result never stalls the pipeline.
- **The process's CPU time,** from `getrusage`, over each run, beside the
  wall clock, for idle costs.
- **A benchmark tool,** `tools/bench-frames.lisp`, which opens a visible
  compositor window of a given size and scale, runs a workload of the Shared
  Scenario, turns the statistics on, and prints for each stage its mean,
  median, 95th percentile, and maximum, the frames drawn per second, and the
  predicted damage.

Three measurements are taken by the tool alone, in a mode of its own:

- **Area.** The grid drawn with a scissor rectangle of *k* rows, for several
  *k*, to confirm that the GPU's time scales with the area drawn, on which
  the prediction of the saving relies.
- **Scrolls.** In the scrolling workloads, for each frame drawn, the largest
  run of rows of the grid that equals the previous frame's rows moved up by
  some number of rows, found by comparing a copy of the records the tool
  keeps; it predicts what scrolling by copying pixels would save (see
  Scrolling by Copying Pixels).
- **Buffer age.** Whether `GLX_EXT_buffer_age` is offered, and the ages it
  reports over a run (*EGL_EXT_buffer_age and GLX_EXT_buffer_age*), through
  a binding of `glXQueryDrawable` made in the tool, since GLFW's bindings in
  Lisp do not reach the native handles.

### Steps

1. The instruments: the statistics object in the compositor, the timer
   queries in the renderer, and their tests where they need no GL.
2. The benchmark tool and the workloads.
3. The runs, on each driver, size, and setting of the Shared Scenario.
4. The results, added to this document, and the Synthesis completed.

Fixes that the results call for, such as to frame pacing or to idle
wake-ups, are a separate stage of work, at the steward's direction, and are
not made while measuring.

## The Shared Scenario

Every option is judged against the same runs: each workload, at each size,
on each driver, with the swap interval set to 0 and to 1 by the tool, and
once with it left to the driver.

The scenario below is as it was planned. The runs departed from it as the
Log of the measurement (LEXTER-DRAFT-frame-costs-log) records: the large
size was the steward's screen, 1920 by 1200, 240 by 75 cells, and 120 by 37
at scale 2 (LEXTER-DRAFT-frame-costs-log-D1,
LEXTER-DRAFT-frame-costs-log-D10); the runs were trimmed, the idle
workloads at the large size only and the swap interval varied on NVIDIA
only (LEXTER-DRAFT-frame-costs-log-D2); and the text of W4 and W5 was paced
by the tool for the measurement of scrolls
(LEXTER-DRAFT-frame-costs-log-D11).

Table: The workloads.

| Workload | What runs | Fed by |
|---|---|---|
| W1 Idle | A shell prompt and a blinking cursor, for 30 seconds | A real PTY |
| W2 Idle with blinking text | As W1, with a few rows of SGR 5 text | The tool, then nothing |
| W3 Typing | One character echoed for each frame, 1000 characters, with the cursor moving | The tool, one write per frame |
| W4 Scrolling text | `cat` of a generated file of 20 MB of plain text | A real PTY |
| W5 Scrolling colour | `cat` of a generated file of 20 MB with SGR colours in most words, as compiler output and `ls --color` have | A real PTY |
| W6 A full-screen program | Repeated full-screen updates by cursor addressing, from a generated stream, as a TUI redraws | The tool, one screen for each frame |

The generated files and streams are made by the tool from a fixed seed, so
that every run sees the same bytes.

Table: The window sizes, with Unifont's 8 by 16 cells.

| Size | Window | Cells |
|---|---|---|
| Small | 640 × 384 | 80 × 24 |
| Medium | 1600 × 960 | 200 × 60 |
| Large | 3840 × 2160 | 480 × 135 |
| Large at scale 2 | 3840 × 2160 | 240 × 67 |

Table: The drivers.

| Driver | Where | Stands for |
|---|---|---|
| NVIDIA GL 4.6, RTX 2070 SUPER | The steward's X11 desktop, XFCE, with its compositor on and off | A discrete GPU |
| Mesa llvmpipe | Xvfb, as the fixtures use it | A slow GPU, where the fragment shader dominates |

Each run records Lexter's revision, the driver's version, whether the
desktop's compositor is on, and the swap interval.

## The Rubric

- **G1 GPU time per frame,** at the large size: the time saved, in
  milliseconds, under each workload.
- **G2 CPU time per frame:** the time of the stages that run on the CPU, and
  the time saved.
- **G3 Idle cost:** wake-ups and CPU time per second with nothing changing
  (W1, W2).
- **G4 Throughput:** the megabytes per second of W4 and W5, and how many of
  the frames drawn while they run are ever seen, given the display's refresh
  rate.
- **G5 Latency:** the time from a keystroke's echo arriving to the swap that
  shows it (W3).
- **G6 Exactness:** whether the option leaves every fixture's checksums
  unchanged, and keeps the CPU renderer and the GPU drawing the same pixels
  (LEXTER-D112).
- **G7 Portability:** whether it works on both drivers, and would on Wayland
  and on platforms without GLX.
- **G8 Complexity:** the code it adds, and the cases that must be kept
  correct, such as resizing, workspace switches, and palette changes.

## Full Redraw, as Now

The baseline: every frame drawn shades every pixel of the grid.

- **What it saves:** nothing; every other option is measured against it.
- **What it costs:** G1 in full on every frame; on the GPU, a large window is
  about 8.3 million fragments a frame, each a few texel fetches.
- **What decides it:** if G1 at the large size is small beside a frame's
  interval of about 16.7 ms, and beside G2, the GPU's work is not where the
  time goes.

## Partial Redraw on a Persistent Target

Phase 6 as LEXTER-0017 plans it, by the first of LEXTER-O64's routes: the
offscreen target (LEXTER-0008) is kept on, only damaged rows are drawn into
it, each run of rows by one instanced draw, and the target is copied to the
window for each frame presented. Keeping the target on supersedes
LEXTER-D39, which made it optional for the cost of that copy.

- **What it saves:** the fragments of undamaged rows, G1 times the share of
  rows not damaged, which the statistics predict for each workload. Typing
  (W3) and the idle workloads damage one or two rows; a scrolling workload
  (W4, W5) damages every row of its pane on every frame, so it saves nothing
  there.
- **What it costs:** one full-window copy for each frame presented, measured
  by turning the target on; and the cases of G8: the first frame, resizing,
  a workspace switch, and changes to the stores that damage every row
  (LEXTER-D113).
- **G6:** the image must equal a full redraw's after every frame; the CPU
  renderer, which already draws spans of rows (LEXTER-D190), can check that
  without a display.
- **G7:** portable: a framebuffer object is core in OpenGL 3.3.

## Partial Redraw by Buffer Age

LEXTER-O64's second route: the window's back buffer is redrawn only where it
has changed since the frame whose contents it still holds, as the buffer-age
extensions report.

- **What it saves:** as the persistent target, without the copy.
- **What it costs:** the damage of the last *n* frames, for a buffer *n*
  frames old, kept and combined; a full redraw whenever the age is 0,
  unknown, or older than the damage kept; and native bindings to GLX, and to
  EGL on Wayland.
- **What decides it:** the ages the driver reports, which the tool records;
  a driver that reports 0 makes this route a full redraw.
- **G7:** depends on the platform and the driver.

## Scrolling by Copying Pixels

A scrolled region of a pane is drawn by copying its pixels up by the rows
scrolled, and drawing only the rows that enter, as xterm scrolls its window
(*xterm source*) and foot moves the rows it has already drawn (*foot
source*). It needs a target that keeps its pixels, so it would build on the
persistent target; a copy within one framebuffer whose source and
destination overlap needs a second texture.

- **What it saves:** in W4 and W5, the fragments of every row but those that
  enter, which the tool's measurement of scrolls predicts. It is the only
  option here that saves GPU work while text scrolls.
- **What it does not save:** the CPU's work of building every row of the
  scrolled pane from its text and styles, and uploading it, since every row
  of the composed grid changes; avoiding that would need the grid's rows of a
  pane to move without being rebuilt, which the composed grid of several
  panes (LEXTER-D107) does not offer, and is not considered here.
- **G6 and G8:** a scroll must be told apart from a change of every row,
  overlays over the region must be redrawn, and the CPU renderer must copy
  as the GPU does.

## Frame Pacing and Idle Waiting

Two costs that partial redraw does not touch:

- **Pacing.** While output streams in, every tick that finds dirty rows
  draws a frame. With the swap interval at 0, frames may be drawn faster
  than the display shows them; with it at 1, each window's swap waits for
  vertical blank inside the one dispatcher loop that serves every window.
  Either way, frames that are never seen still cost their CPU and GPU time.
  Drawing at most one frame for each refresh, and processing output between
  them, is the candidate fix.
- **Idle waking.** The dispatcher's sleep of one millisecond wakes Lexter a
  thousand times a second; waiting for GLFW's events and the panes' file
  descriptors, with a timeout for the next blink, is the candidate fix.

These are measured here, under G3, G4, and G5, and fixed, if the results
call for it, in a separate stage of work.

## Results

The measurements are recorded in the Log of the frame-cost measurement
(LEXTER-DRAFT-frame-costs-log), with the instruments, the tool, and the
runs; its data are kept in tools/bench-results/, and
tools/bench-tables.lisp prints every table from them. The Shared Scenario
was run as that Log's LEXTER-DRAFT-frame-costs-log-D1 and
LEXTER-DRAFT-frame-costs-log-D2 adjust it: the large size is the steward's
screen, 1920 by 1200; the runs are trimmed; and W4 and W5's text is paced
by the tool for the scrolls (LEXTER-DRAFT-frame-costs-log-D11), since cat
gives Lexter a stream it parses whole in one tick.

Table: The measurements that decide the options, at the large size; medians.

| Measure | NVIDIA, compositor on | NVIDIA, compositor off | llvmpipe |
|---|---|---|---|
| GPU's time for the grid, typing | 0.12 ms | 0.41 ms | — (its queries do not measure it) |
| Drawing a frame, by the wall clock | — | — | 10.2 ms, and 8.3 ms of swap |
| The grid through a scissor of one row, of all | 0.05 of 0.08 ms (GPU) | 0.05 of 0.13 ms (GPU) | 6.1 of 19.3 ms (wall) |
| The offscreen target's blit | 0.04 ms | 0.05 ms | 2.2 ms (query), 3.8 ms (wall) |
| CPU's time for a full screen (W6): parsing, flushing | 6.1, 3.6 ms | 6.1, 3.6 ms | 6.2, 3.6 ms |
| Typing latency, swap interval the driver's / 0 | 15.6 / 2.3 ms | 15.6 / 2.3 ms | 21.0 ms |
| Parsing, W4 / W5 | 1.54 / 2.81 MB/s | 1.54 / 2.88 MB/s | 1.59 / 2.83 MB/s |
| Frames drawn while a 20 MB stream arrives | 0 | 0 | 0 |
| Idle: wake-ups a second, CPU | 930, 2% | 930, 2% | 890, 30% |
| Buffer age | 1 | 2 | not offered |

Scrolling by copying pixels draws about 2 rows a frame where partial redraw
draws them all, when text moves a line a frame; at a screen a frame, or at
the rate Lexter parses, it draws as many rows as partial redraw.



## Synthesis

Partial redraw on a persistent target saves, on the NVIDIA driver, the
GPU's 0.1 to 1 ms of a 16.7 ms frame (G1), less a blit of 0.04 ms, and
nothing of the CPU's time (G2), latency (G5), or throughput (G4). Against
that it brings every case of G8: the first frame, resizing, workspace
switches, palette and swatch-store changes, and an image that must equal a
full redraw's after every frame (G6). On llvmpipe it would save up to 13 ms
of a 19 ms frame, less a 2 to 4 ms blit; llvmpipe stands for a slow GPU, and
no slow GPU Lexter runs on has been measured.

Partial redraw by buffer age saves the same without the blit where the
driver offers it, as NVIDIA's does with ages of 1 and 2, and is not offered
on llvmpipe under Xvfb (G7); it adds the bindings of GLX and EGL to G8.

Scrolling by copying pixels saves only when text moves a line or so a
frame, and only GPU time, which on NVIDIA is negligible.

Frame pacing and idle waiting bear on every driver. A stream is parsed
whole in one tick and drawn in no frame until it ends (G4); the swap's wait
for vertical blank, 13.3 ms of each frame, holds the one dispatcher loop
that serves every window (G5); with the swap interval at 0, four frames in
five are never seen; and the dispatcher wakes 930 times a second at idle
(G3).

Recommendation. None of the three redraw options now: Phase 6 is
deferred until a target whose GPU is slow, such as a Raspberry Pi driving a
small screen, is measured with tools/bench-frames.lisp; the damage it
would draw by is already kept (LEXTER-D113, LEXTER-D145). Frame pacing and
idle waiting come first, as their own plan. The measurement also found two
faults outside its scope, a compositor never collected and a resize lost,
which are repaired as their own changes.
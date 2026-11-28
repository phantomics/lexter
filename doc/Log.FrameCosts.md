---
id:            LEXTER-DRAFT-frame-costs-log
title:         "Frame Costs: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Implemented
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-28
provenance:
  assistant:   opencode
  session:     "The frame-cost measurement, step 1: the instruments (2026-11-26); step 2: the benchmark tool (2026-11-26); step 3: the runs (2026-11-27); step 4: the results (2026-11-27)"
relates-to:
  - LEXTER-0034
  - LEXTER-0017
  - LEXTER-0016
  - LEXTER-0008
  - LEXTER-0028
decisions:
  - LEXTER-DRAFT-frame-costs-log-D1
  - LEXTER-DRAFT-frame-costs-log-D2
  - LEXTER-DRAFT-frame-costs-log-D3
  - LEXTER-DRAFT-frame-costs-log-D4
  - LEXTER-DRAFT-frame-costs-log-D5
  - LEXTER-DRAFT-frame-costs-log-D6
  - LEXTER-DRAFT-frame-costs-log-D7
  - LEXTER-DRAFT-frame-costs-log-D8
  - LEXTER-DRAFT-frame-costs-log-D9
  - LEXTER-DRAFT-frame-costs-log-D10
  - LEXTER-DRAFT-frame-costs-log-D11
  - LEXTER-DRAFT-frame-costs-log-D12
  - LEXTER-DRAFT-frame-costs-log-D13
  - LEXTER-DRAFT-frame-costs-log-D14
  - LEXTER-DRAFT-frame-costs-log-D15
  - LEXTER-DRAFT-frame-costs-log-D16
  - LEXTER-DRAFT-frame-costs-log-D17
  - LEXTER-DRAFT-frame-costs-log-D18
  - LEXTER-DRAFT-frame-costs-log-D19
  - LEXTER-DRAFT-frame-costs-log-D20
---

# Frame Costs: Development Log

This document chronicles the measurement that the frame-costs evaluation
([LEXTER-0034](Eval.FrameCosts.md)) lays out: where the time of a frame
goes, and how much partial redraw, the cell-model revision's Phase 6
([LEXTER-0017](Plan.CellModelRevision.md)), and the other options would
save. The evaluation holds the method and the options; this Log records how
the instruments were built, the runs, and their measurements. The work
follows the evaluation's four steps, and this document gains a dated update
as each lands:

1. **The instruments:** frame statistics in the compositor, GPU timer
   queries in the renderer, and their tests.
2. **The benchmark tool** and the workloads.
3. **The runs,** on each driver, size, and setting.
4. **The results,** recorded here, for the evaluation's Synthesis.

This first part records step 1, and the steward's decisions on the Shared
Scenario, made before it was built.

## Problem

Nothing in Lexter measured a frame. Whether partial redraw is worth
building depends on how the GPU's time for the grid compares with the CPU's
time for the rest of a frame and with the frame's interval
(LEXTER-0034, The Rubric), and none of those were known. The compositor's
tick (`src/panes/compositor.lisp:gui-tick@fc261ab`) reads the panes'
output, flushes them into the composed grid, uploads palettes, builds the
overlay list, and calls the renderer
(`src/renderer.lisp:render-frame@fc261ab`), which uploads swatches and
records and issues the draws; none of these stages was timed, and the rows
partial redraw would redraw were not counted.

The evaluation's Shared Scenario also needed adjusting to the machine it
runs on: its large window, 3840 by 2160, is larger than the steward's
monitor, 1920 by 1200.

## Design Decisions

The steward settled the first four records before step 1 was built; the
rest were made while building it.

### LEXTER-DRAFT-frame-costs-log-D1 — The large size is a window of 1920 by 1200

**Status:** Implemented

**Context:** The Shared Scenario's large size is a window of 3840 by 2160
(LEXTER-0034, The Shared Scenario), and the steward's monitor is 1920 by
1200. A window manager may shrink a window to fit the screen, and without a
desktop compositor the driver may discard the fragments of a window's
default framebuffer that lie off the screen, by the pixel ownership test, so
that the GPU's time would read low.

**Decision:** The large size is a window of 1920 by 1200, the monitor's
size: 240 by 75 cells of Unifont's 8 by 16, and at pixel scale 2, 120 by 37
cells, 1920 by 1184 pixels. The other sizes are as the evaluation has them.

**Alternatives:**
- The large size drawn only into the offscreen target, whose fragments are
  all owned. Not chosen: every run at that size would carry the target's
  copy, which another option, the persistent target, is judged by.
- The large size run only with the desktop's compositor on, which redirects
  the window to a buffer of its own. Not chosen: half the NVIDIA settings
  would have no large size, and the window manager may still shrink it.

### LEXTER-DRAFT-frame-costs-log-D2 — The runs are trimmed, and each is limited in time

**Status:** Implemented

**Context:** Every workload at every size, on each of the NVIDIA desktop
with its compositor on and off and llvmpipe, at three swap settings, is 216
runs (LEXTER-0034, The Shared Scenario). The idle workloads, W1 and W2,
take 30 seconds each, and the scrolling workloads, W4 and W5, could take
minutes on llvmpipe at the large size. A virtual X server has no vertical
blank, so the swap interval means nothing there.

**Decision:** The idle workloads run at the large size only. The swap
interval is varied on NVIDIA only; llvmpipe runs with it left to the driver.
Each run stops at a time limit as well as at the end of its bytes, and a run
that stops at its limit reports the bytes it processed. That is 108 runs on
NVIDIA and 18 on llvmpipe.

**Alternatives:**
- Every run of the evaluation. Not chosen: hours of runs whose differences,
  as idle costs at each size or swap settings on a virtual server, are not
  expected to bear on the Rubric.

### LEXTER-DRAFT-frame-costs-log-D3 — The tool's workloads reach the terminal through a pipe and the PTY

**Status:** Implemented

**Context:** W2, W3, and W6 are fed by the tool, W3 and W6 one write for
each frame (LEXTER-0034, The Shared Scenario). The tool could give the bytes
to the VT handler directly, as the test rig replays fixtures, or write them
where a child in the terminal reads them.

**Decision:** The terminal runs `cat` reading a named pipe the tool makes,
and the tool writes each workload's bytes to the pipe, so that they reach
Lexter through the PTY, and the stage of processing output is measured as a
real program's output is.

**Alternatives:**
- Bytes given to the VT handler directly. Rejected: the stage of reading
  output, which partial redraw does not touch and the Rubric weighs (G2,
  G4), would not be measured.

### LEXTER-DRAFT-frame-costs-log-D4 — The measurements are recorded in this Log

**Status:** Implemented

**Context:** The evaluation says its results are added to it in an update
(LEXTER-0034, Results). An evaluation weighs options against a rubric; the
record of building the instruments and of the runs, with their tables, is
a Log's.

**Decision:** This Log records the instruments, the tool, the runs, and
their measurements. The evaluation keeps its method and options, and its
Results and Synthesis cite this Log.

**Alternatives:**
- The measurements added to the evaluation, as it says. Rejected by the
  steward: an evaluation is not meant to hold such results.

### LEXTER-DRAFT-frame-costs-log-D5 — Frame statistics are an object in the core, which the renderer takes as an argument

**Status:** Implemented

**Context:** The stages of a tick are in the compositor, in `lexter/panes`,
and in the renderer, in the core system `lexter`, which knows nothing of
the compositor. The evaluation asks for statistics absent by default, so
that a compositor whose statistics are off does no more work than now
(LEXTER-0034, Instruments).

**Decision:** The statistics are a structure of their own, in a new core
package, `lexter/frame-stats`, loaded before the renderer. A compositor
holds one while its statistics are on, made by `enable-frame-stats` and
dropped by `disable-frame-stats`; with none, each stage's mark is one test
of a slot. The compositor passes it to `render-frame` as an optional
argument, `:stats`, with which the renderer marks its own stages.

**Alternatives:**
- A special variable bound around the tick. Not chosen: the stages would be
  timed by whatever binds it, and a renderer called outside a tick, as the
  test rig's capture is, could find another's statistics.
- The statistics in `lexter/panes`, with the renderer's stages timed around
  `render-frame` as a whole. Rejected: the uploads of swatches and records
  could not be told apart from the draws.

### LEXTER-DRAFT-frame-costs-log-D6 — Ticks are held in a ring of arrays made with the statistics, beside totals of every tick

**Status:** Implemented

**Context:** Recording must allocate nothing (LEXTER-0034, Instruments), or
the statistics would make the garbage whose collection they measure. A run
of W1 at a thousand ticks a second is 30,000 ticks.

**Decision:** The statistics hold the last *N* ticks, *N* chosen when they
are made, in arrays made then: for each tick, its number and start, the
nanoseconds of each of ten stages and of the whole tick, whether a frame was
drawn, the bytes of output processed, the grid's rows, the rows uploaded,
the rows predicted, and the GPU's nanoseconds for its three passes. Beside
the ring they keep totals of every tick: ticks, frames, bytes, and the
nanoseconds of each stage, so that a run longer than the ring still has its
means. The clock is the monotonic clock, in nanoseconds, from SBCL's
`clock_gettime`, which allocates nothing. A stage's time is the time since
the mark before it, so the stages of a tick add up to no more than the tick.

**Alternatives:**
- `glfw:get-time`. Rejected: it returns a double, which may be allocated.
- `get-internal-real-time`. Rejected: its unit is a microsecond, coarser
  than many stages.
- Every tick kept, in arrays that grow. Rejected: growing allocates, and a
  tool that wants every tick makes the ring as long as its run.

### LEXTER-DRAFT-frame-costs-log-D7 — Damage is predicted from the statistics' own reading of the grid and the overlay list

**Status:** Implemented

**Context:** The rows partial redraw would redraw are to be computed and
discarded, so that Phase 6's saving is predicted without building it
(LEXTER-0034, Instruments). LEXTER-D113 defines them: every dirty row, every
row whose clock bit is set when that clock moves, every row under an
overlay instance added, moved, removed, or changed, and every row when a
store renderers read beside the records changes. Each reader keeps what it
took (LEXTER-D113, LEXTER-D145).

**Decision:** The statistics keep their own stamps of the grid's rows and
their own copy of the overlay list, and after each frame's records are
uploaded, which derives the clock masks, count as damaged: every row whose
stamp is newer than theirs, or every row when the grid is not the one they
took or its size changed, as the renderer decides its uploads
(`src/grid.lisp:plan-record-uploads@fc261ab`); every row with the blink bit
when the blink phase moved; the rows `plan-overlay-damage` gives
(`src/overlays.lisp:plan-overlay-damage@fc261ab`), called only when the
list differs from their copy; and every row when a palette was uploaded.
The dirty rows are the rows uploaded. Prediction allocates nothing but when
the grid or the overlay list changed. Its time is a stage of its own,
`:statistics`, so that it is not counted as the frame's.

**Alternatives:**
- The renderer's own upload record read for the dirty rows. Rejected: the
  prediction would depend on the renderer's internals, and every row it took
  would no longer be dirty for it.
- A swatch range uploaded again after its version is bumped counted as
  damaging every row, as LEXTER-D113 has it. Not done: the renderer's
  uploads do not tell a range uploaded again from a table that grew, which
  damages nothing; a range is uploaded again only after a terminal's table
  is released, which no workload does.

### LEXTER-DRAFT-frame-costs-log-D8 — The GPU's times are read from a ring of queries, and a frame finding none free is not timed

**Status:** Implemented

**Context:** A query's result read in the frame that issued it waits for
the GPU, which would stall the pipeline being measured (LEXTER-0034,
Instruments).

**Decision:** While a renderer's timers are on (`enable-gpu-timers`), a
frame drawn with statistics takes a set of three `TIME_ELAPSED` queries
from a ring of four: around the grid's draw, the overlay list's, and the
offscreen target's blit. At the start of each later frame, every set whose
results are available is read into the statistics, for the tick that took
it, and freed. A frame that finds the next set still pending is not timed,
and its times read -1; a pass not drawn reads 0. A set taken before the
statistics were reset is freed unread.

**Alternatives:**
- A set read when the ring wraps, waiting if need be. Rejected: it stalls,
  if rarely, the frames it is measuring.
- `glQueryCounter` timestamps around each pass. Not chosen: two queries
  for each pass instead of one, for nothing the Rubric asks.

### LEXTER-DRAFT-frame-costs-log-D9 — Each terminal pane counts the bytes it processes

**Status:** Implemented

**Context:** Each tick records the bytes of output processed
(LEXTER-0034, Instruments), which `pane-process-output` reads and parses in
a loop until no more are waiting
(`src/panes/vt-pane.lisp:pane-process-output@fc261ab`), and does not
report.

**Decision:** A terminal pane counts every byte it processes, from its
making, and gives the count by a new generic function of the pane protocol,
`pane-bytes-processed`, 0 for a pane that counts none. The compositor sums
its panes' counts before and after reading output, so that the panes' code
knows nothing of statistics.

**Alternatives:**
- `pane-process-output` made to return the bytes. Rejected: its callers
  take its value as a boolean, and every pane type would change.

## Implementation

- **`src/frame-stats.lisp`:** new, the package `lexter/frame-stats`. The
  structure `src/frame-stats.lisp:frame-stats@b87b314`, made by
  `src/frame-stats.lisp:make-frame-stats@b87b314` and reset by
  `src/frame-stats.lisp:reset-frame-stats@b87b314`; a tick recorded by
  `src/frame-stats.lisp:begin-tick@b87b314`,
  `src/frame-stats.lisp:mark-stage@b87b314`,
  `src/frame-stats.lisp:note-output-bytes@b87b314`, and
  `src/frame-stats.lisp:end-tick@b87b314`;
  `src/frame-stats.lisp:record-gpu-times@b87b314`;
  `src/frame-stats.lisp:predict-damage@b87b314`; and the readers
  `src/frame-stats.lisp:held-ticks@b87b314`,
  `src/frame-stats.lisp:tick-value@b87b314`,
  `src/frame-stats.lisp:samples@b87b314`,
  `src/frame-stats.lisp:stage-total@b87b314`, and
  `src/frame-stats.lisp:summarize@b87b314`. The stages, in a tick's order
  (`src/frame-stats.lisp:*stages*@b87b314`), are `:output` (the blink clock,
  and reading and parsing every pane's output), `:flush` (a pending resize,
  and the flush), `:palettes`, `:overlays` (building and comparing the
  list), `:swatches` (binding and clearing the target, and the swatch
  store's uploads), `:records`, `:draws` (the draws issued, and the overlay
  list kept as drawn), `:statistics`, `:present`, and `:swap`.
- **`src/renderer.lisp`:** `src/renderer.lisp:render-frame@b87b314` takes
  `:stats`, and marks `:swatches`, `:records`, and `:draws`; the GPU timer
  queries, `src/renderer.lisp:enable-gpu-timers@b87b314`,
  `src/renderer.lisp:disable-gpu-timers@b87b314`, and
  `src/renderer.lisp:%collect-gpu-times@b87b314`, time the grid's and the
  overlay list's draws in `render-frame` and the blit in
  `src/renderer.lisp:present-offscreen@b87b314`;
  `src/renderer.lisp:destroy-renderer@b87b314` deletes the queries.
- **`src/panes/compositor.lisp`:** the compositor's slot `frame-stats`,
  `src/panes/compositor.lisp:enable-frame-stats@b87b314` and
  `src/panes/compositor.lisp:disable-frame-stats@b87b314`;
  `src/panes/compositor.lisp:gui-tick@b87b314` begins and ends a tick, marks
  its stages, counts the bytes processed, and predicts each drawn frame's
  damage; `src/panes/compositor.lisp:%upload-pane-palettes@b87b314` returns
  whether it uploaded a palette, which damages every row.
- **`src/panes/protocol.lisp`** and **`src/panes/vt-pane.lisp`:**
  `src/panes/protocol.lisp:pane-bytes-processed@b87b314`, counted by every
  terminal pane in `src/panes/vt-pane.lisp:pane-process-output@b87b314`.
- **`src/packages.lisp`** and **`src/panes/packages.lisp`:** the new
  package and exports, and the grid's stamps and the overlay damage state's
  instances, which the prediction reads.

### Tests

New suite `frame-stats`, in `tests/test-frame-stats.lisp`, 15 tests and 63
checks, with no GL:
- a tick's stages, and the ring's oldest-first order, wrap, totals, and
  reset;
- recording a tick allocating nothing, measured over 100,000 ticks, and
  predicting a steady frame allocating nothing, over 20,000;
- the GPU's times kept only for a tick the ring holds;
- the summary's mean, median, 95th percentile, and maximum;
- the predicted damage of a grid first taken, a dirty row, a blinking row
  when the clock moves, a cursor moved, and a palette uploaded; and the rows
  predicted as uploaded equalling the renderer's own decision over twenty
  frames of random changes;
- a terminal pane, with a scripted backend, counting its bytes, and its
  compositor summing them.

The allocation tests take the least of three measurements, since SBCL's
count of allocation is of every thread, and counts by region, so that a
region opened by another thread during a measurement reads as 32 KB.

### Faults injected

Each fault was compiled into the statistics, and the suite run against it:
- stamps not taken in the prediction: six tests fail;
- an allocation in `begin-tick`, and one in `predict-damage`: the two
  allocation tests fail;
- the blink bit ignored: the blinking row's test fails;
- `plan-overlay-damage` called whatever the list: the steady frame's
  allocation test fails;
- the GPU's times recorded for a tick the ring has dropped: that test fails.

## First Readings

The instruments were run on two workloads that are not the evaluation's, to
see that they record; these are not results.

- **A stream read in one tick.** `seq 1 200000`, 1.49 MB, in a window of
  200 by 60 cells on the NVIDIA driver, was read and parsed in one tick of
  4.1 seconds, which drew no frame until it ended:
  `pane-process-output` reads while bytes are waiting, and `seq` keeps
  writing. Throughput (G4) and the frames seen will depend on this as much
  as on drawing. It is recorded, not changed, as the evaluation's Steps ask.
- **A paced stream,** 300 lines 5 ms apart, in the same window: the grid's
  pass took about 50 µs of the GPU's time at its median, and the swap about
  15 ms, the driver's default swap interval waiting for vertical blank;
  every frame uploaded and damaged all 60 rows, as scrolling does.
- **llvmpipe** under Xvfb, the same paced stream: the timer queries return
  results, about 0.19 ms for the grid's pass, while the `:draws` stage took
  about 6.7 ms of the CPU's time and the swap about 5 ms. llvmpipe
  rasterizes outside the interval its queries measure, so on it the GPU's
  time is to be read from the CPU's stages, not the queries.
- **Float traps.** Under llvmpipe, GL calls signal a floating-point
  invalid operation unless SBCL's traps are masked, as the test rig masks
  them; the benchmark tool must do the same.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1067
  checks: 1061 pass and 6 fail. The failures are the reproduction tests of
  LEXTER-O25 and LEXTER-O34, as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  GPU and the CPU renderer, on the NVIDIA driver and on the pinned llvmpipe,
  Mesa 20.3.5 with LLVM 11.0.1, so drawing is unchanged with statistics off.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks.
- **Loading.** Every system loads with the same style warnings as before.

## Files

Table: Files added or changed by step 1.

| File | Action | Description |
|---|---|---|
| `src/frame-stats.lisp` | **New** | Frame statistics, and the prediction of damage |
| `src/renderer.lisp` | Modified | The renderer's stages, and the GPU timer queries |
| `src/panes/compositor.lisp` | Modified | Statistics turned on and off, and the tick's stages |
| `src/panes/protocol.lisp` | Modified | `pane-bytes-processed` |
| `src/panes/vt-pane.lisp` | Modified | The bytes a terminal pane processes, counted |
| `src/packages.lisp` | Modified | The package `lexter/frame-stats`, and exports |
| `src/panes/packages.lisp` | Modified | Exports |
| `lexter.asd` | Modified | The new source and test files |
| `tests/helpers.lisp` | Modified | The suite `frame-stats` |
| `tests/test-frame-stats.lisp` | **New** | Frame statistics, without GL |

## Outstanding Work

- **Step 2, the benchmark tool,** `tools/bench-frames.lisp`, and the
  workloads: through `run-gui-loop`, so that idle costs are the
  dispatcher's (`src/gui.lisp:run-gui-loop@fc261ab`); the pipe and the
  PTY of LEXTER-DRAFT-frame-costs-log-D3; the swap interval set by the
  tool; the process's CPU time from `getrusage`; and the tool's own modes,
  for the area, the scrolls, and the buffer age. The buffer age can be
  queried with `glXGetCurrentDisplay` and `glXGetCurrentDrawable`, which
  need no handles from GLFW. Done in step 2 (the update below).
- **Step 3, the runs,** under LEXTER-DRAFT-frame-costs-log-D1 and
  LEXTER-DRAFT-frame-costs-log-D2, with Xvfb's screen made at least 1920 by
  1200.
- **Step 4, the results,** recorded here (LEXTER-DRAFT-frame-costs-log-D4).
- **The evaluation** to be brought into line with
  LEXTER-DRAFT-frame-costs-log-D1, LEXTER-DRAFT-frame-costs-log-D2, and
  LEXTER-DRAFT-frame-costs-log-D4, which change its Shared Scenario and where
  its Results are kept; the steward's to make.
- **Code references** to the code this step adds, pinned to the commit that
  holds it. Done: they are pinned to `b87b314`.

## Update 2026-11-26 — Step 2: the benchmark tool

This update records the benchmark tool, `tools/bench-frames.lisp`, which
runs the workloads of the Shared Scenario in a visible window, and its three
modes of its own (LEXTER-0034, Instruments). It was tried on every workload
and mode, on the NVIDIA driver and on llvmpipe; those trials found two
things the scenario had not foreseen, recorded below, and its runs proper are
step 3.

### Problem

Step 1's instruments record a compositor's ticks, but nothing ran the
compositor through a workload, at a size, with a swap interval, and read
them out. The trials also showed that the large window could not be had as
LEXTER-DRAFT-frame-costs-log-D1 asks while the desktop's panel took the
screen's left edge, and that a stream that `cat` gives Lexter is read and
parsed in one tick, so that no frame is drawn while it scrolls.

### Design Decisions

The steward settled LEXTER-DRAFT-frame-costs-log-D10 and
LEXTER-DRAFT-frame-costs-log-D11 when the trials raised them; the rest were
made while building.

### LEXTER-DRAFT-frame-costs-log-D10 — The window has no title bar, at the corner of the work area, and the panel is hidden

**Status:** Implemented

**Context:** A window of 1920 by 1200 pixels, made by the compositor with a
title bar, was shrunk by xfwm4 to 1884 by 1172, 235 by 73 cells: the title
bar and the desktop's panel, 36 pixels at the screen's left edge, leave no
room. A window without a title bar, at the origin, was still kept beside
the panel, 1884 pixels wide. The compositor also lost the window's last
resize: its framebuffer callback compares a new size with the size the
compositor has, not with a resize still pending, so a window shrunk, then
restored before the shrinking was applied, keeps the shrunk size
(`src/panes/compositor.lisp:gui-initialize@b87b314`).

**Decision:** The steward set the panel to hide itself, which gives the
work area the whole screen. The tool removes each window's title bar, places
it at the corner of the work area, sizes it, and checks that the compositor
has the run's cells; a size the compositor lost is scheduled again. A window
may be larger than its cells by less than a cell, as xfwm4 makes the
large-2x window, 1920 by 1184 pixels, fill the screen's 1200; the run
records the window it had.

**Alternatives:**
- The large size made the work area, 1880 by 1200, 235 by 75 cells. Not
  chosen, once the panel could be hidden.
- A full-screen window. Rejected: the desktop's compositor stops compositing
  a full-screen window, so the setting with the compositor on would not be
  measured at that size.

### LEXTER-DRAFT-frame-costs-log-D11 — Streams are measured as `cat` gives them, and the scrolls mode paces them itself

**Status:** Implemented

**Context:** W4 and W5 cat 20 MB to the terminal. In the trials, at the
small size on the NVIDIA driver, W4 was read and parsed in two ticks, 8.3
seconds in all, which drew two frames, at 2.45 MB a second; W5 in three, 5
seconds. `pane-process-output` reads while bytes are waiting
(`src/panes/vt-pane.lisp:pane-process-output@b87b314`), and `cat` keeps
the PTY full faster than Lexter parses. The scrolls mode compares each
frame's rows with the last frame's moved up (LEXTER-0034, Instruments), and
had nothing to compare.

**Decision:** W4 and W5 run as the scenario has them, and measure the
parsing's throughput, the CPU's time, and the frames drawn, few as they
are; that no frame is drawn while a stream arrives is itself a result for
the Rubric (G4, G5) and for Frame Pacing and Idle Waiting. The scrolls mode
feeds W4's and W5's text through the pipe one chunk for each frame drawn,
at three rates: a line a frame; a screen of lines a frame; and as many bytes
a frame as the run of that workload at that size parsed in one refresh, the
rate a terminal drawing once a refresh while it parses would show. Lexter
is not changed.

**Alternatives:**
- An option in Lexter that bounds the bytes a pane processes in a tick, off
  by default, so that W4 and W5 draw frames as a paced terminal would. Not
  chosen: it builds, while measuring, the pacing that LEXTER-0034 leaves to
  a later stage of work.
- The scrolls mode dropped for streams until pacing exists. Not chosen: how
  far text moves between frames bears on scrolling by copying pixels at any
  rate of output.

### LEXTER-DRAFT-frame-costs-log-D12 — The tool runs the terminal in the dispatcher, beside a feeder ticked before it

**Status:** Implemented

**Context:** The idle costs (G3) are those of the dispatcher's loop, which
polls GLFW, ticks every object, and sleeps a millisecond
(`src/gui.lisp:run-gui-loop@b87b314`). W3 and W6 write once for each frame
(LEXTER-0034, The Shared Scenario), and the latency (G5) runs from a
keystroke's echo arriving to the swap that shows it.

**Decision:** Each run drives the terminal with `run-gui-loop`, as Lexter
runs, with a feeder object ticked before the terminal in each turn. The
feeder writes the workload to the pipe, not blocking, and stops the loop
when the workload is done or the run's time is up. In W3 and W6, each item
is written once the last has been processed, counting the carriage return
the PTY gives each line feed, and drawn. An item's latency is the time from
the feeder's write to the end of the first tick after it that processed
output and drew a frame, its swap included; it includes `cat`'s reading of
the pipe and the dispatcher's sleep, as a key's echo would include the
shell's.

**Alternatives:**
- A loop of the tool's own, ticking the terminal. Rejected: the idle costs
  would be the tool's loop's.
- The latency to the swap that presents the frame on the display. Not
  measurable here: the end of the swap call is the last moment the tool
  sees, and with the swap interval at 1 it is near the vertical blank.

### LEXTER-DRAFT-frame-costs-log-D13 — The area is measured by a scissor rectangle, by the GPU's timer and by the wall clock to `glFinish`

**Status:** Implemented

**Context:** The prediction of partial redraw's saving assumes that the
GPU's time scales with the area drawn (LEXTER-0034, Instruments). On
llvmpipe the timer queries do not measure the drawing (step 1, First
Readings).

**Decision:** The area mode fills the window with a W6 screen, and draws
it 200 times through a scissor rectangle of the top *k* rows, for *k* of 1,
an eighth, a quarter, a half, three quarters, and all the rows, each frame
finished with `glFinish` and swapped with the swap interval at 0; and then
200 times into the offscreen target, without and with its blit to the
window. Each is timed by the GPU's queries and by the wall clock from
`render-frame` to the end of `glFinish`, which on llvmpipe is the measure.
The scissor removes fragments, not vertices: every cell's instance is still
processed, so the time at one row overstates what Phase 6, which draws only
the damaged rows' instances, would leave.

**Alternatives:**
- A grid of *k* rows drawn instead of a scissor. Not chosen: the compositor
  draws one grid of the window's size, and the vertex work of the other
  rows is small on the NVIDIA driver; the overstatement is reported.

### LEXTER-DRAFT-frame-costs-log-D14 — The stream workloads wait for the tool before they begin

**Status:** Implemented

**Context:** Before a run is measured, the tool places the window and
ticks the terminal for a second, while the shell prints its prompt; a
`cat` started with the terminal would be read in those ticks.

**Decision:** For W4 and W5 the terminal runs a shell that waits for a line
on the pipe, which the feeder writes when the statistics are on, then cats
the file, creates a marker file, and sleeps. The run ends when the marker
exists and no output has been processed for 300 ms. The tool's own
workloads begin with the feeder's first write.

**Alternatives:**
- The end of a stream known from the bytes processed. Not chosen: the PTY's
  translation of line feeds makes the count the file's size and more, by an
  amount that depends on the PTY's settings.

### LEXTER-DRAFT-frame-costs-log-D15 — Generated bytes come from the tool's own generator, and are kept in a cache

**Status:** Implemented

**Context:** The generated files and streams are made from a fixed seed, so
that every run sees the same bytes (LEXTER-0034, The Shared Scenario).
SBCL's random states are its own, and may change between its versions.

**Decision:** The tool generates every file and stream with a 64-bit linear
congruential generator of its own, from seed 34: words of one to ten
letters, lines of up to 110 columns, and in W5 four words in five in one of
twelve SGR colours, as compiler output and `ls --color` give them. W6's
screens fill every row with words in colours on colours, addressed row by
row. The files of W4 and W5 are made once, and kept in `tools/bench-cache/`,
which Git ignores.

**Alternatives:**
- Recorded output of real programs. Not chosen: it cannot be shared or
  remade from the repository.

### Implementation

- **`tools/bench-frames.lisp`:** new. `run-workload` runs one workload at
  one size with one swap interval; `run-area`, `run-scrolls`, and
  `run-buffer-age` are the three modes; `run-matrix` runs every run and
  mode of LEXTER-DRAFT-frame-costs-log-D2 for the driver and desktop at hand,
  the swap intervals chosen by whether the renderer is llvmpipe; `main`
  reads the options. Each run records its setting: the size, cells, scale,
  and window; the swap interval; the desktop's compositor, read from
  `xprop` and xfwm4's setting, or `none` with no window manager; the GL
  renderer and version; the display's refresh rate; the revision, marked
  when the work tree has changes; and the date. It records the process's
  CPU time and voluntary context switches from `getrusage`, and with
  `--out` appends everything it measured, as a plist, to a file. The buffer
  age is read through `glXQueryDrawable`, only when
  `glXQueryExtensionsString` offers `GLX_EXT_buffer_age`. Floating-point
  traps are masked around every run, as llvmpipe needs.
- **`.gitignore`:** `tools/bench-cache/`.

The tool's functions are exercised by its runs, not by the suite: it is a
script that loads `lexter/panes`, as `tools/check-fixtures.lisp` is.

### Trials

Each workload and mode was run once to see that it works; these are trials,
with short limits, not results.

- **NVIDIA, the desktop's compositor on, the swap interval the driver's.**
  W1 at the small size ticked 931 times a second, with 931 voluntary context
  switches a second and 1.9% of a CPU. W3 typed at 60 frames a second, a
  latency of 15.6 ms at its median, nearly all of it the swap's wait; the
  grid's pass took 0.04 ms of the GPU's time at the small size and 0.13 ms
  at the large. W4 parsed 2.45 MB a second at the small size and 1.76 MB a
  second at the medium, the CPU busy throughout, and drew 2 frames. W6 at
  the large-2x size drew its 500 screens at 60 frames a second.
- **The area, NVIDIA, large.** The grid took 0.094 ms of the GPU's time for
  all 75 rows and 0.020 ms for one, close to proportional to the rows; into
  the offscreen target it took 0.078 ms, and the blit 0.039 ms.
- **The area, llvmpipe, large.** By the wall clock to `glFinish`, 19.3 ms
  for all 75 rows and 5.8 ms for one, while the timer queries read under
  0.25 ms; the blit took 2.1 ms by its query and 3.9 ms more by the wall
  clock.
- **The scrolls, W4, small.** A line a frame, copying pixels would leave
  2.8 rows of 24 to draw, where partial redraw would redraw 23.1; a screen a
  frame, or 40,000 bytes, about 24, as partial redraw would.
- **The buffer age, NVIDIA, small.** `GLX_EXT_buffer_age` is offered, and
  reported an age of 1 for every frame, at each swap interval.
- **llvmpipe, W3 at the large size.** 44.5 frames a second, a latency of
  21 ms at its median; the refresh rate under Xvfb reads 0.

### Verification

- **Every workload,** W1 to W6, at the small size; W3 at the large size;
  W6 at the large-2x size; and W4 at the medium size, on the NVIDIA driver.
- **Every mode:** the area at the large size on both drivers; the scrolls
  of W4 at the small size at all three rates; the buffer age at the small
  size at each swap interval.
- **llvmpipe:** W3 and the area at the large size, under Xvfb with a screen
  of 1920 by 1200.
- **The suite** is unchanged: the tool adds no code to Lexter's systems.

### Files

Table: Files added or changed by step 2.

| File | Action | Description |
|---|---|---|
| `tools/bench-frames.lisp` | **New** | The benchmark tool: workloads, runs, and modes |
| `.gitignore` | Modified | The tool's cache |

### Outstanding Work

- **Step 3, the runs:** `--matrix` on the NVIDIA driver with the desktop's
  compositor on, again with it off, and on llvmpipe under Xvfb, each with
  `--out`. Done in step 3 (the update below).
- **Step 4, the results,** recorded here (LEXTER-DRAFT-frame-costs-log-D4).
  Done in step 4 (the update below).
- **The lost resize** of LEXTER-DRAFT-frame-costs-log-D10, a fault of the
  compositor's framebuffer callback outside this work, which the tool works
  around; to be repaired as its own change. Done in
  [LEXTER-0036](Log.CompositorRepairs.md), which also
  removes the tool's workaround.
- **Code references** to the code this step adds, pinned to the commit that
  holds it.

## Update 2026-11-27 — Step 3: the runs

This update records the runs of the trimmed Shared Scenario
(LEXTER-DRAFT-frame-costs-log-D2): `--matrix` on the NVIDIA driver with the
desktop's compositor on, again with it off, and on llvmpipe under Xvfb. The
runs found a fault that made the tool exhaust its heap, and one in its own
count of scrolls; both were put right and the runs taken again, as recorded
below. Step 4 records what they measured.

### Problem

The first attempt on the NVIDIA driver stopped after 26 runs: SBCL's heap,
1 GB, was exhausted. Every run makes a terminal and a compositor, and none
was ever collected. The desktop's compositor, switched off, left the panel
standing at the screen's left edge, above the test window, though it was
set to hide. Under Xvfb the refresh rate reads 0, and the matrix divided by
it. And the scrolls mode, at a line a frame, counted every row of a frame
that did not scroll as drawn by copying.

### Design Decisions

The steward settled LEXTER-DRAFT-frame-costs-log-D16; the rest were made
while running.

### LEXTER-DRAFT-frame-costs-log-D16 — The panel is quit while the desktop's compositor is off

**Status:** Implemented

**Context:** With xfwm4's compositing switched off, the panel no longer
hides, though its setting still asks it to, and stays mapped at the left
edge, 34 by 1200 pixels, above every window, a full-screen one among them.
The work area still reports the whole screen, so the test window is placed
at its full size beneath the panel, which hides 1.8% of it; without a
compositor, the driver need not draw what the panel hides.

**Decision:** The panel is quit, with `xfce4-panel --quit`, before the
matrix with the compositor off, and started again when it ends.

**Alternatives:**
- The overlap accepted, and recorded. Not chosen: every run with the
  compositor off would draw 1.8% fewer pixels than with it on.
- The panel restarted, in the hope that it would hide again. Not chosen: it
  might not, and quitting it is certain.

### LEXTER-DRAFT-frame-costs-log-D17 — Each run's compositor is emptied when it is destroyed, and each run begins with a full collection

**Status:** Implemented

**Context:** A compositor's `gui-initialize` defines its window's GLFW
callbacks as closures over the compositor
(`src/panes/compositor.lisp:gui-initialize@b87b314`), and SBCL keeps every
alien callback it has made, in `sb-alien::*alien-callback-trampolines*`, so
no compositor is ever collected, nor what it holds: its atlas, its grid,
its workspaces and their panes, and, through the compositor's
`focus-holder` and its tables of the panes' activity, the panes again.
Each run kept about 21 MB, whatever its size; 26 runs exhausted the heap.
The same fault holds in any program that opens many terminals in one image.

**Decision:** The tool, after destroying a run's terminal, empties its
compositor of its workspaces, atlas, grid, renderer, statistics, palette
cache, focus holder, captured pane, layout function, and its tables of
activity, so that the closure keeps only the compositor's shell; the heap
then stays at 59–60 MB from run to run. Each run also begins with a full
collection, so that it starts from a heap of the same size and does not
collect the runs before it. Lexter is not changed; the fault is recorded as
outstanding.

**Alternatives:**
- Each run in a process of its own. Not chosen: the matrix passes each
  stream's measured rate to the scrolls mode, and a run's process would add
  a font's loading and SBCL's start to every run.
- A larger heap. Rejected: the garbage of earlier runs would still be in
  the heap, and later runs' collections would take longer.

### LEXTER-DRAFT-frame-costs-log-D18 — A frame scrolled by copying draws the rows outside the moved run, or its damage when that is less

**Status:** Implemented

**Context:** The scrolls mode counted, for each frame, the rows outside the
longest run of rows moved up from the last frame. A frame that did not
scroll, as at a line a frame while the screen is still filling, has no such
run, and was counted as drawing every row, though partial redraw would
draw only its damaged rows: at the large size, 11.0 rows a frame at a line a
frame, where scrolling frames draw 2.

**Decision:** Scrolling by copying builds on partial redraw (LEXTER-0034,
Scrolling by Copying Pixels), so a frame draws the rows outside the moved
run, or its damaged rows when they are fewer. The scrolls were measured
again with this count, under Xvfb, since the rows a frame changes do not
depend on the driver: at a line and a screen a frame, the three settings
had given the same rows to the second decimal. The rates were those the
matrix measured with the compositor on. The scrolls the matrices recorded with the first count are
kept apart, in `tools/bench-results/scrolls-superseded.sexp`.

**Alternatives:**
- The frames before the screen fills left out. Not chosen: a terminal draws
  them too, and partial redraw's count includes them.

### LEXTER-DRAFT-frame-costs-log-D19 — Without a refresh rate, the paced rate is a sixtieth of a second's parsing

**Status:** Implemented

**Context:** The matrix sets the scrolls mode's third rate to the bytes a
stream's run parsed in one refresh (LEXTER-DRAFT-frame-costs-log-D11).
Xvfb reports a refresh rate of 0.

**Decision:** Where no refresh rate is reported, the rate is the bytes
parsed in a sixtieth of a second, the frame interval of the Rubric
(LEXTER-0034, Full Redraw, as Now).

**Alternatives:**
- The paced rate dropped on llvmpipe. Not chosen: the rate depends on the
  parser, not the driver, and llvmpipe parses as fast.

### LEXTER-DRAFT-frame-costs-log-D20 — The measurements are kept as data, and their tables printed by a tool

**Status:** Implemented

**Context:** The runs make 126 plists of measurements and 39 of the modes,
beside the 72 scrolls superseded, far more than a document can show
(LEXTER-DRAFT-frame-costs-log-D4).

**Decision:** The plists are kept in `tools/bench-results/`, one file for
each setting and one for the scrolls, and `tools/bench-tables.lisp` prints
every table from them; step 4 shows the tables that bear on the Rubric. The
consoles' logs are not kept, as Git ignores them.

**Alternatives:**
- Every table in this Log. Not chosen: some 490 lines of tables, most of
  them repeating one another to within the runs' noise.

### Implementation

- **`tools/bench-frames.lisp`:** the compositor emptied after each run, and
  a full collection before each (LEXTER-DRAFT-frame-costs-log-D17); the
  scrolls' count (LEXTER-DRAFT-frame-costs-log-D18); the paced rate without
  a refresh rate (LEXTER-DRAFT-frame-costs-log-D19); and the probe of the
  renderer given a window title, which GLFW's binding requires.
- **`tools/bench-tables.lisp`:** new; reads the results files and prints
  their tables.
- **`tools/bench-results/`:** new; the measurements.
- **`.gitignore`:** the consoles' logs of the runs.

### The Runs

Table: The runs of step 3.

| Setting | Driver | Runs | Modes | Notes |
|---|---|---|---|---|
| Desktop compositor on | NVIDIA GL 3.3, driver 470.256.02, RTX 2070 SUPER | 54 | 5 | Panel hidden |
| Desktop compositor off | The same | 54 | 5 | Panel quit (LEXTER-DRAFT-frame-costs-log-D16) |
| No window manager | llvmpipe, Mesa 20.3.5, LLVM 11.0.1, Xvfb 1920 by 1200 | 18 | 5 | |
| Scrolls, again | llvmpipe under Xvfb | — | 24 | LEXTER-DRAFT-frame-costs-log-D18 |

Every run was of revision `b87b314`, with the tool not yet committed; no run
stopped at its time limit, and every ring held every tick. The display
refreshes at 60 Hz. The swap interval the NVIDIA driver chooses waits for
vertical blank: its runs measure as those with the interval at 1.

### Files

Table: Files added or changed by step 3.

| File | Action | Description |
|---|---|---|
| `tools/bench-frames.lisp` | Modified | The runs' memory, the scrolls' count, and the paced rate |
| `tools/bench-tables.lisp` | **New** | Tables from the results files |
| `tools/bench-results/nvidia-compositor-on.sexp` | **New** | Runs and modes, NVIDIA, the desktop's compositor on |
| `tools/bench-results/nvidia-compositor-off.sexp` | **New** | Runs and modes, NVIDIA, the desktop's compositor off |
| `tools/bench-results/llvmpipe.sexp` | **New** | Runs and modes, llvmpipe |
| `tools/bench-results/scrolls.sexp` | **New** | The scrolls, counted again |
| `tools/bench-results/scrolls-superseded.sexp` | **New** | The scrolls with the first count |
| `.gitignore` | Modified | The consoles' logs |

### Outstanding Work

- **The compositor's leak** of LEXTER-DRAFT-frame-costs-log-D17, outside
  this work: a compositor's callbacks are closures that keep it for the life
  of the image. To be repaired as its own change, with a test that a
  destroyed compositor is collected. Done in
  [LEXTER-0036](Log.CompositorRepairs.md), whose tests
  show a destroyed compositor no longer held by its window, and whose
  verification shows the heap steady without the tool's emptying of
  compositors, which it removes.
- **Code references** to the code steps 2 and 3 add, pinned to the commit
  that holds them.

## Update 2026-11-27 — Step 4: the results

This update records what the runs of step 3 measured, for the evaluation's
Results and Synthesis (LEXTER-DRAFT-frame-costs-log-D4). Every table the
data hold is printed by

```
sbcl --non-interactive --load tools/bench-tables.lisp \
  tools/bench-results/nvidia-compositor-on.sexp \
  tools/bench-results/nvidia-compositor-off.sexp \
  tools/bench-results/llvmpipe.sexp tools/bench-results/scrolls.sexp
```

and the tables here are drawn from them. Times are milliseconds of the wall
clock, but for the GPU's, which are its timer queries'; a median is given
with its 95th percentile after a slash. "Uploads" are the swatch store's
and the records' together. The settings with the swap interval at 1 measure
as those with the driver's, which waits for vertical blank, and are not
shown. On llvmpipe the timer queries do not measure the drawing (step 1,
First Readings), and are not shown.

### Frames

Table: Frames at the large size, 1920 by 1200, NVIDIA, the desktop's compositor on, the driver's swap interval.

| Workload | Frames/s | Frame | Output | Flush | Uploads | Draws | Swap | GPU grid | Rows damaged | Latency |
|---|---|---|---|---|---|---|---|---|---|---|
| W1 idle | 2.2 | 0.211/14.957 | 0.003/0.011 | 0.003/0.005 | 0.054/0.076 | 0.066/0.078 | 0.063/14.897 | 0.111/0.121 | 1.2 of 75 | — |
| W2 blinking | 2.4 | 0.215/0.262 | 0.005/0.015 | 0.004/0.006 | 0.059/0.074 | 0.066/0.083 | 0.067/0.084 | 0.129/0.210 | 5.4 of 75 | — |
| W3 typing | 60.0 | 13.456/15.440 | 0.012/0.041 | 0.083/0.112 | 0.034/0.061 | 0.037/0.056 | 13.274/15.278 | 0.123/0.201 | 1.0 of 75 | 15.612/17.096 |
| W6 full screens | 60.1 | 13.220/15.336 | 6.123/9.239 | 3.625/5.379 | 0.147/0.177 | 0.019/0.033 | 3.134/5.248 | 0.156/0.291 | 71.6 of 75 | 15.357/17.108 |

Table: W3 and W6 with the swap interval at 0, NVIDIA, the desktop's compositor on.

| Workload | Size | Frames/s | Frame | Output | Flush | Swap | GPU grid | Latency |
|---|---|---|---|---|---|---|---|---|
| W3 typing | small | 318.2 | 0.143/0.196 | 0.010/0.037 | 0.029/0.041 | 0.026/0.034 | 0.023/0.043 | 2.281/2.352 |
| W3 typing | large | 321.7 | 0.187/0.273 | 0.010/0.035 | 0.074/0.108 | 0.025/0.035 | 0.080/0.145 | 2.294/2.416 |
| W6 full screens | small | 203.3 | 1.721/2.052 | 1.037/1.234 | 0.585/0.691 | 0.023/0.035 | 0.018/0.068 | 3.866/4.203 |
| W6 full screens | medium | 98.6 | 6.855/7.482 | 4.218/4.637 | 2.463/2.563 | 0.019/0.045 | 0.170/0.190 | 9.002/9.637 |
| W6 full screens | large | 76.7 | 9.960/10.252 | 6.116/6.319 | 3.615/3.706 | 0.019/0.047 | 0.157/0.295 | 12.108/12.417 |
| W6 full screens | large-2x | 165.9 | 2.651/3.774 | 1.688/2.313 | 0.881/1.355 | 0.016/0.025 | 0.086/0.247 | 4.787/5.922 |

Table: The GPU's time for the grid's pass at the large size, NVIDIA, by the desktop's compositor, the driver's swap interval.

| Workload | Compositor on | Compositor off |
|---|---|---|
| W1 idle | 0.111/0.121 | 0.984/1.021 |
| W3 typing | 0.123/0.201 | 0.410/0.959 |
| W6 full screens | 0.156/0.291 | 0.446/1.089 |

Table: Frames at the large size, llvmpipe under Xvfb.

| Workload | Frames/s | Frame | Output | Flush | Uploads | Draws | Swap | Rows damaged | Latency |
|---|---|---|---|---|---|---|---|---|---|
| W1 idle | 2.2 | 20.690/22.472 | 0.004/0.023 | 0.004/0.005 | 0.107/0.150 | 11.533/12.792 | 9.096/9.624 | 1.3 of 75 | — |
| W3 typing | 45.0 | 18.736/22.401 | 0.015/0.035 | 0.059/0.089 | 0.062/0.083 | 10.176/13.552 | 8.302/9.186 | 1.0 of 75 | 21.008/25.739 |
| W6 full screens | 29.7 | 30.089/34.766 | 6.164/10.182 | 3.612/4.488 | 0.175/0.232 | 9.409/10.730 | 10.548/11.703 | 70.0 of 75 | 32.611/52.127 |

### The Area

Table: The grid drawn through a scissor of its top rows, llvmpipe, medians by the wall clock to `glFinish`.

| Size | 1 row | An eighth | A quarter | A half | Three quarters | All | All, offscreen, and blit |
|---|---|---|---|---|---|---|---|
| Small, 24 rows | 0.836 | 1.021 | 1.182 | 1.624 | 1.836 | 2.185 | 2.407 |
| Medium, 60 rows | 4.282 | 5.390 | 6.695 | 8.476 | 10.534 | 12.567 | 15.339 |
| Large, 75 rows | 6.072 | 7.598 | 9.194 | 12.129 | 15.791 | 19.269 | 23.107 |
| Large-2x, 37 rows | 1.926 | 2.701 | 3.663 | 5.438 | 6.865 | 8.732 | 10.429 |

On NVIDIA the grid's pass took 0.01 to 0.25 ms of the GPU's time at every
size and every number of rows, and did not grow with the rows: the
measurements were taken in order of the rows, from one to all, and the
GPU's clocks, which it raises under load, set them more than the area did.
The offscreen target's blit took 0.013 to 0.053 ms.

### Idle Costs

Table: W1 and W2 at the large size, by setting; every NVIDIA setting within the ranges shown.

| Driver | Ticks/s | Voluntary switches/s | CPU | Frames/s | A tick, mean |
|---|---|---|---|---|---|
| NVIDIA, 6 settings, 12 runs | 924–932 | 925–932 | 2.0–2.5% | 2.24–2.37 | 0.011–0.021 |
| llvmpipe | 889–892 | 999–1005 | 30.0–32.3% | 2.18–2.37 | 0.061–0.065 |

### Streams

Table: W4 and W5, 20 MB each, NVIDIA, the desktop's compositor on, the driver's swap interval; MB parsed a second.

| Size | W4 plain | W5 coloured |
|---|---|---|
| Small, 80 columns | 2.42 | 4.06 |
| Medium, 200 columns | 1.76 | 3.12 |
| Large, 240 columns | 1.54 | 2.81 |
| Large-2x, 120 columns | 2.27 | 3.84 |

Every setting, llvmpipe among them, parsed within 5% of these rates, the
CPU 94 to 100% busy. In every run of W4 and W5 the whole stream was read in
one tick, which drew no frame until it ended: each run drew 2 or 3 frames.

### Scrolls

Table: Rows drawn a frame, means: by copying pixels (LEXTER-DRAFT-frame-costs-log-D18), and by partial redraw; W4's text.

| Size | A line a frame | A screen a frame | The parse rate, a sixtieth of a second's bytes |
|---|---|---|---|
| Small, 24 rows | 2.36 of 23.07 | 23.66 of 24.00 | 23.70 of 24.00, 40,292 bytes |
| Medium, 60 rows | 1.99 of 48.91 | 59.54 of 60.00 | 59.57 of 60.00, 29,256 bytes |
| Large, 75 rows | 1.99 of 57.36 | 74.45 of 75.00 | 74.53 of 75.00, 25,646 bytes |
| Large-2x, 37 rows | 1.99 of 33.01 | 36.66 of 37.00 | 36.66 of 37.00, 37,772 bytes |

W5's text gave the same rows to within 0.1.

### Buffer Ages

Table: `GLX_EXT_buffer_age` after each swap, W3 at the large size, the driver's swap interval.

| Setting | Offered | Ages reported |
|---|---|---|
| NVIDIA, the desktop's compositor on | Yes | 1, in all 1026 frames |
| NVIDIA, the desktop's compositor off | Yes | 2, in all 1021 frames |
| llvmpipe under Xvfb | No | — |

### What the Measurements Show

Against the Rubric (LEXTER-0034, The Rubric), for the Synthesis:

- **G1, the GPU's time.** On the NVIDIA driver the grid's pass takes 0.11
  to 0.16 ms of a frame at the large size with the desktop's compositor on,
  and 0.41 to 0.98 ms with it off, when nothing else keeps the GPU's clocks
  up: at most 6% of a frame's 16.7 ms. It is all partial redraw could save
  there. On llvmpipe, drawing is most of a frame: 10 to 12 ms of draws and 8
  to 11 ms of swap at the large size. A scissor of one row leaves 6.1 of
  19.3 ms, so drawing only the damaged rows could save up to 13 ms of a
  frame, and more where only their instances are drawn, which a scissor
  does not show (LEXTER-DRAFT-frame-costs-log-D13); the swap's copy of the
  window to the server would remain.
- **G2, the CPU's time.** A typing frame's stages, but for the swap, take
  0.15 to 0.2 ms. A full screen at the large size takes 9.7 ms: 6.1 ms
  parsing its 41 KB and 3.6 ms flushing the screen into the grid, so that
  with the swap interval at 0 W6 draws 77 frames a second at the large size
  and 99 at the medium. Partial redraw touches neither.
- **G3, idle.** The dispatcher wakes about 930 times a second, its sleep of
  a millisecond, and takes 2% of a CPU on NVIDIA. On llvmpipe the process
  takes 30% of a CPU at idle, drawing 2.2 frames a second.
- **G4, throughput.** Lexter parses 1.5 to 2.4 MB a second of plain text and
  2.8 to 4.1 of coloured, the less the wider the screen, with the CPU busy
  throughout; the driver and the swap make no difference. While a stream
  arrives no frame is drawn: the pane reads while bytes are waiting
  (`src/panes/vt-pane.lisp:pane-process-output@b87b314`), and the frame
  waits for the whole stream.
- **G5, latency.** The swap decides it: 15.6 ms from an echo's arrival to
  the end of its frame's swap with the driver's swap interval, which waits
  for vertical blank, and 2.3 ms with the interval at 0. The wait, 13.3 ms
  of each frame, is spent in the swap, inside the one dispatcher loop that
  serves every window, reading no output meanwhile.
- **Frames not seen.** With the swap interval at 0, typing draws 300 to 330
  frames a second, and full screens up to 209, on a display of 60 Hz.
- **The options.** Partial redraw on a persistent target would save under
  1 ms a frame on NVIDIA, and up to 13 ms on llvmpipe, less the target's
  blit, 0.04 ms on NVIDIA and 2 to 4 ms on llvmpipe at the large size.
  Partial redraw by buffer age is open on NVIDIA, whose ages of 1 and 2
  keep the last frame or the one before it, and not on llvmpipe under Xvfb.
  Scrolling by copying pixels draws about 2 rows a frame where partial
  redraw draws all of them, but only when text moves a line or so a frame;
  at a screen a frame, or at the rate Lexter parses, it saves nothing.
  Pacing and idle waiting bear on G3, G4, and G5 on every driver.

These are measurements of one machine: an AMD Ryzen 9 3900X, an RTX 2070
SUPER with NVIDIA's driver 470.256.02, xfwm4 4.18, and SBCL 2.3.4.

### Outstanding Work

- **The evaluation's Results and Synthesis,** citing this Log, and its
  Shared Scenario brought into line with LEXTER-DRAFT-frame-costs-log-D1,
  LEXTER-DRAFT-frame-costs-log-D2, and LEXTER-DRAFT-frame-costs-log-D4; the
  steward's to write, or to ask for. Done: the steward wrote the Results and
  the Synthesis, and the Shared Scenario points to this Log's departures.
- **The faults found,** each its own change at the steward's direction: the
  compositor's leak (LEXTER-DRAFT-frame-costs-log-D17), the lost resize
  (LEXTER-DRAFT-frame-costs-log-D10), and a stream read in one tick
  (LEXTER-DRAFT-frame-costs-log-D11), which LEXTER-0034's Frame Pacing and
  Idle Waiting takes up. The first two are done in
  [LEXTER-0036](Log.CompositorRepairs.md); the third is
  left to a plan of its own.
- **llvmpipe's idle cost,** 30% of a CPU at 2.2 frames a second, not
  explained by these measurements.
- **Code references** to the code steps 2 and 3 add, pinned to the commit
  that holds them.

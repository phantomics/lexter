---
id:            LEXTER-DRAFT-frame-costs-log
title:         "Frame Costs: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "The frame-cost measurement, step 1: the instruments (2026-11-26)"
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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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

**Status:** Proposed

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
  structure `frame-stats` and `make-frame-stats` and `reset-frame-stats`;
  `begin-tick`, `mark-stage`, `note-output-bytes`, and `end-tick`, which
  record a tick; `record-gpu-times`; `predict-damage`; and `held-ticks`,
  `tick-value`, `samples`, `stage-total`, and `summarize`, which read them.
  The stages, in a tick's order, are `:output` (the blink clock, and reading
  and parsing every pane's output), `:flush` (a pending resize, and the
  flush), `:palettes`, `:overlays` (building and comparing the list),
  `:swatches` (binding and clearing the target, and the swatch store's
  uploads), `:records`, `:draws` (the draws issued, and the overlay list
  kept as drawn), `:statistics`, `:present`, and `:swap`.
- **`src/renderer.lisp`:** `render-frame` takes `:stats`, and marks
  `:swatches`, `:records`, and `:draws`; the GPU timer queries,
  `enable-gpu-timers`, `disable-gpu-timers`, and `gpu-timers-enabled-p`,
  time the grid's and the overlay list's draws in `render-frame` and the
  blit in `present-offscreen`; `destroy-renderer` deletes the queries.
- **`src/panes/compositor.lisp`:** the compositor's slot `frame-stats`,
  `enable-frame-stats` and `disable-frame-stats`; `gui-tick` begins and ends
  a tick, marks its stages, counts the bytes processed, and predicts each
  drawn frame's damage; `%upload-pane-palettes` returns whether it uploaded
  a palette, which damages every row.
- **`src/panes/protocol.lisp`** and **`src/panes/vt-pane.lisp`:**
  `pane-bytes-processed`, counted by every terminal pane.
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
  need no handles from GLFW.
- **Step 3, the runs,** under LEXTER-DRAFT-frame-costs-log-D1 and
  LEXTER-DRAFT-frame-costs-log-D2, with Xvfb's screen made at least 1920 by
  1200.
- **Step 4, the results,** recorded here (LEXTER-DRAFT-frame-costs-log-D4).
- **The evaluation** to be brought into line with
  LEXTER-DRAFT-frame-costs-log-D1, LEXTER-DRAFT-frame-costs-log-D2, and
  LEXTER-DRAFT-frame-costs-log-D4, which change its Shared Scenario and where
  its Results are kept; the steward's to make.
- **Code references** to the code this step adds, pinned to the commit that
  holds it.

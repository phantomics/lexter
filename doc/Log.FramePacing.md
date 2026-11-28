---
id:            LEXTER-0039
title:         "Frame Pacing and Idle Waiting: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Implemented
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-26
provenance:
  assistant:   opencode
  session:     "Frame pacing, Phase 0: the tool and the baseline (2026-11-28); Phase 1: budgets and due frames (2026-11-28); Phase 3: the swap (2026-11-28); Phase 2: idle waiting (2026-11-28); the mailbox wake of Origin (2026-11-28); frames paced at the display's own rate (2026-11-28)"
relates-to:
  - LEXTER-0038
  - LEXTER-0037
  - LEXTER-0034
  - ORIGIN-DRAFT-mailbox-wake
decisions:
  - LEXTER-D257
  - LEXTER-D258
  - LEXTER-D259
  - LEXTER-D260
  - LEXTER-D261
  - LEXTER-D262
  - LEXTER-D263
  - LEXTER-D264
  - LEXTER-D265
  - LEXTER-D266
  - LEXTER-D267
  - LEXTER-D268
  - LEXTER-D269
  - LEXTER-D270
  - LEXTER-D271
  - LEXTER-D272
  - LEXTER-D273
  - LEXTER-D274
  - LEXTER-D275
  - LEXTER-D276
  - LEXTER-D277
  - LEXTER-DRAFT-frame-pacing-log-D22
---

# Frame Pacing and Idle Waiting: Development Log

This document chronicles the plan of frame pacing and idle waiting
([LEXTER-0038](Plan.FramePacing.md)), phase by phase, as its
roadmap lays them out:

0. **The baseline and the tool.**
1. **Budgets and due frames.**
2. **Idle waiting.**
3. **The swap,** as the plan's LEXTER-O99 is answered;
   built before Phase 2, at the steward's direction.

This first part records Phase 0: what the benchmark tool,
`tools/bench-frames.lisp`, gained to measure the plan's goals, and the
baseline it measured before any of Lexter is changed. Each later phase is a
dated update, measured with the same runs
(LEXTER-D255).

## Problem

The plan states its goals in the measurements of the frame-cost
measurement ([LEXTER-0037](Log.FrameCosts.md)), and two of
them in measurements that tool did not take: the frames drawn while a
stream arrives, against the refresh rate (Goal 1), and two windows served by
one loop (Goal 5). A typist that writes a character only once the last is
drawn, as W3's does, also cannot show a stall: it waits out the stall with
the terminal, and then types to a terminal that answers.

## Design Decisions

### LEXTER-D257 — A run reports what it drew while output arrived

**Status:** Implemented

**Context:** Goal 1 asks for frames at the refresh rate while a stream's
text scrolls. A run's frames a second count every frame of the run,
whether output was arriving or not.

**Decision:** Each run reports, over the span from the start of the first
tick that processed output to the end of the last, the span's length, the
frames drawn in it, their rate, and the longest time in it with no frame
drawn: from the span's start to the first frame, between frames, or from
the last frame to the span's end.

**Alternatives:**
- The frames of the whole run. Rejected: an idle spell before or after the
  stream would set the rate.

### LEXTER-D258 — Two windows of 100 by 75 cells, side by side, in one loop

**Status:** Implemented

**Context:** Goal 5 asks that the goals hold for two windows served by one
loop. The large size fills the screen, and two windows that overlap would
hide part of each other from the driver while no desktop compositor runs.

**Decision:** A pair is two terminals of 100 by 75 cells, 800 by 1200
pixels each, side by side at the corner of the work area, so that they fit
whether the panel is shown or not; each with its own workload, pipe,
statistics, and GPU timers, both ticked by one `run-gui-loop`, each window's
feeder before its terminal. The first window's workload decides when the
run ends. The pairs measured are typing beside a stream, W3 beside W4, and
two full-screen programs, W6 beside W6.

**Alternatives:**
- Two windows of the large size, one over the other. Rejected: the hidden
  pixels would be skipped while no compositor runs.

### LEXTER-D259 — In a pair, the typist types from a thread of its own, on a schedule

**Status:** Implemented

**Context:** W3's typist writes a character once the last has been drawn,
from the loop it measures. When the loop is stalled, as by a stream in the
other window, the typist is stalled with it, and its next character finds a
terminal that answers: the trial of a pair measured typing beside a stream
at 15.5 ms at its median, while the typing window drew nothing for 9.96
seconds.

**Decision:** In a pair, W3 is typed by a thread of the tool's own, which
writes 300 characters, one every 50 ms, 20 a second, whatever the loop is
doing, as a person keeps typing; each character's latency runs from its
write to the end of the first tick after it that processed output and drew
a frame, and characters written before one tick share it. Alone, W3 keeps
its typist of one character a frame, so that its measures stand beside the
evaluation's.

**Alternatives:**
- Every W3 typed by the thread. Not chosen: W3's latency alone would no
  longer compare with the measurements of LEXTER-0034.

### LEXTER-D260 — The plan's runs are one set, run the same way for every phase

**Status:** Implemented

**Context:** Each phase is measured before and after
(LEXTER-D255). The matrix of the measurement takes about
half an hour for each setting, and most of it bears on partial redraw.

**Decision:** The tool's option `--pacing` runs the plan's set for the
driver at hand: W1, W3, W4, W5, and W6 at the large size, and the two pairs,
each with the driver's swap interval and, but on llvmpipe, with the
interval at 0; about five minutes for each setting. It is run with the
desktop's compositor on and off on the NVIDIA driver, and on llvmpipe under
Xvfb.

**Alternatives:**
- The matrix for every phase. Not chosen: its scrolls, areas, and sizes do
  not bear on the plan's goals.

## Implementation

- **`tools/bench-frames.lisp`:** each run's report gains the span of output
  (`tools/bench-frames.lisp:output-span@d7a3b5e`,
  LEXTER-D257); `tools/bench-frames.lisp:run-pair@d7a3b5e`
  and the mode `pair`, with `--second` for the second window's workload
  (LEXTER-D258); a feeder of the kind `:typist`, whose
  thread, `tools/bench-frames.lisp:%typist@d7a3b5e`, types on a schedule, and
  `tools/bench-frames.lisp:latencies@d7a3b5e` letting characters share a tick
  (LEXTER-D259); and
  `tools/bench-frames.lisp:run-pacing@d7a3b5e`, the option `--pacing`
  (LEXTER-D260). A window may be placed off the work
  area's corner, and every pipe and marker file has a number of its own
  (`tools/bench-frames.lisp:cache-file@d7a3b5e`), so that the two terminals
  of a pair do not share one.
- **`tools/bench-tables.lisp`:** tables of the plan's measures, by setting,
  and of the pairs.

## The Baseline

The set was run on revision `183561f`, whose source is that of the
compositor's repairs ([LEXTER-0036](Log.CompositorRepairs.md)),
with the tool's changes not yet committed: on the NVIDIA driver with the
desktop's compositor on, with the panel hidden; with the compositor off,
the panel quit (LEXTER-D247); and on llvmpipe under
Xvfb. Its data are in `tools/bench-results/pacing-0-*.sexp`, and
`tools/bench-tables.lisp` prints every table from them.

Table: The plan's goals at the baseline, at the large size; medians, with 95th percentiles after a slash, ms.

| Goal | Measure | NVIDIA, compositor on | NVIDIA, compositor off | llvmpipe |
|---|---|---|---|---|
| 1 | W4: frames a second while output arrived; longest without a frame | 0.1; 13,209 ms | 0.1; 12,882 ms | 0.1; 13,012 ms |
| 1 | W5: the same | 0.1; 7,055 ms | 0.1; 7,006 ms | 0.1; 6,947 ms |
| 1 | W4, W5: MB parsed a second | 1.50, 2.74 | 1.54, 2.76 | 1.53, 2.78 |
| 2 | Frames a second, swap interval 0: W3, W6 | 332, 74 | 310, 75 | — |
| 3 | W3's latency, the driver's swap interval / 0 | 15.6/16.7 / 2.3/2.4 | 15.7/17.8 / 2.3/2.6 | 20.9/25.7 |
| 4 | W1: wake-ups a second; CPU | 931; 1.9% | 931; 2.1% | 1000; 29.6% |
| 5 | Typing beside a stream: latency, median/p95, max | 2,580/9,305, 10,055 | 2,472/9,197, 9,947 | 2,308/9,033, 9,784 |
| 5 | Two full screens, the driver's swap interval: frames a second, each window | 30.3, 29.6 | 29.9, 29.7 | 32.3, 32.4 |
| 5 | Two full screens: latency, first and second window | 15.7, 31.9 | 16.4, 31.5 | 19.9, 28.6 |

What the baseline shows, against the plan's goals:

- **Goal 1.** A stream is drawn in no frame while it arrives, on every
  driver and swap interval: W4's longest spell without a frame is the whole
  stream, 13 seconds. It parses at the rates the evaluation measured, within
  3%.
- **Goal 2.** With the swap interval at 0, typing draws 310 to 332 frames a
  second, and a full screen 74 to 75, on a display of 60 Hz.
- **Goal 3.** Typing's latency is 15.6 ms with the driver's swap interval,
  which waits for vertical blank, and 2.3 ms with the interval at 0, as the
  evaluation measured.
- **Goal 4.** At idle the loop wakes 931 times a second, 2% of a CPU on the
  NVIDIA driver; on llvmpipe, 1000 times and 30%.
- **Goal 5.** A stream in one window stalls the other: typing beside it
  takes 2.3 to 2.6 seconds at its median to appear, and up to 10 seconds,
  on every driver. Two full-screen programs with the driver's swap interval
  share the refresh, 30 frames a second each, as each waits for vertical
  blank in its own swap in turn; the second window's typing waits for the
  first's swap too, 32 ms at its median against 16 ms. With the interval at
  0 they draw 78 to 81 frames a second each, and their latencies are 7 to 10
  ms.
- **On llvmpipe** the process takes 4.9 to 5.5 CPUs while it draws, its
  rasterizer's threads, and wakes 1500 to 2300 times a second.

## Verification

- **The tool.** Every workload of the set ran on the three settings, 35
  runs, none stopped at its time limit; the pairs placed both windows at
  their size, beside the panel when it was shown.
- **The suite** is unchanged: Phase 0 changes no code of Lexter.

## Files

Table: Files added or changed by Phase 0.

| File | Action | Description |
|---|---|---|
| `tools/bench-frames.lisp` | Modified | The span of output, pairs, the typist's thread, and the plan's set |
| `tools/bench-tables.lisp` | Modified | Tables of the plan's measures and of the pairs |
| `tools/bench-results/pacing-0-nvidia-compositor-on.sexp` | **New** | The baseline, NVIDIA, the desktop's compositor on |
| `tools/bench-results/pacing-0-nvidia-compositor-off.sexp` | **New** | The baseline, NVIDIA, the desktop's compositor off |
| `tools/bench-results/pacing-0-llvmpipe.sexp` | **New** | The baseline, llvmpipe |

## Outstanding Work

- **Phase 1, budgets and due frames** (LEXTER-D252,
  LEXTER-D253), with LEXTER-O101 and
  LEXTER-O102 answered. Done in Phase 1 (the update below).
- **Code references** to the code this phase adds, pinned to the commit that
  holds it. Done: they are pinned to `d7a3b5e`.

## Update 2026-11-28 — Phase 1: budgets and due frames

This update records Phase 1: a compositor reads output within a budget, the
panes in turn, and draws a frame only when one is due
(LEXTER-D252, LEXTER-D253), with the
answers of LEXTER-O101 and LEXTER-O102.
Its first measurement found the tool's latency wrong for paced frames, and
streams parsing at 76% of their rate on the NVIDIA driver and 10% on
llvmpipe; the tool was corrected, the steward set a share of drawing while
output waits, and Phase 1 was measured again.

### Problem

A tick read every pane's output until none was waiting, and drew a frame
whenever something had changed (Problem of LEXTER-0038). The
baseline drew 0.1 frames a second while a stream arrived, stalled a second
window for 10 seconds, and drew 310 to 332 frames a second of typing with
the swap interval at 0.

### Design Decisions

The steward settled LEXTER-D262 when the first
measurement raised it; the rest were made while building and measuring.

### LEXTER-D261 — A pane's reading takes limits, and says whether more may be waiting

**Status:** Implemented

**Context:** `pane-process-output` read until no output was waiting, and
returned whether it had processed any. The budget, and the panes' taking
turns, need it to stop sooner, and the compositor to know whether it
stopped with output left (LEXTER-D252).

**Decision:** The generic function takes two keys: `deadline`, a time of
the monotonic clock of frame statistics
(`src/frame-stats.lisp:now-ns@b87b314`) after which a pane stops, after one read at
least; and `reads`, the most reads it makes. It returns a second value,
true when it stopped at a limit and more output may be waiting. A terminal
pane, and so a telnet pane, honours both; a TN3270 pane polls its client
once, as before, since a 3270 host sends a screen and waits. The compositor
reads each pane once in turn, until none has more waiting or its deadline
has passed after a round.

**Alternatives:**
- A new generic function for one read, beside the old. Not chosen: two
  functions for one act, and every pane type would define both.

### LEXTER-D262 — While output waits, frames take a tenth of a window's time at most

**Status:** Implemented

**Context:** The first measurement drew 56 frames a second while a stream
arrived, at the large size on the NVIDIA driver, and parsed it at 76% of the
baseline's rate: each frame's flush and draw took about 4.5 ms. On
llvmpipe a frame took about 25 ms, longer than the refresh interval, and a
stream parsed at 10% of its rate. Goal 1 asks for 90%.

**Decision:** While output is still waiting when a tick stops reading, the
next frame is due no sooner than the last frame's drawing time, from its
flush to the end of its swap, divided by a share, a setting of the profile,
`drawing-share`, a tenth by default; never sooner than the refresh interval.
Typing, and anything else that leaves no output waiting, keeps the refresh
interval.

**Alternatives:**
- A share of a quarter, favouring frames: about 44 frames a second and 80%
  of the rate. Not chosen by the steward.
- No share, and Goal 1 amended. Not chosen by the steward.

### LEXTER-D263 — A tick reads for a refresh interval at most

**Status:** Implemented

**Context:** With the drawing share, a streaming window's next frame may be
45 ms away on the NVIDIA driver, or 250 ms on llvmpipe; a tick that read
until then would hold the loop from every other window as long.

**Decision:** A tick reads until the next frame is due, for 2 ms at least,
and for a refresh interval at most; a streaming window reads on in its
following ticks until its frame is due, while the loop serves the others
between them.

**Alternatives:**
- The budget alone, to the next frame. Rejected: a stream in one window
  would delay a second window's frames by the first's frame spacing.

### LEXTER-D264 — A write's latency runs to the first frame drawn after the tick that read it

**Status:** Implemented

**Context:** The tool measured a write's latency to the end of the first
tick after it that both processed output and drew a frame. With frames
paced, one tick reads a full screen and draws nothing, and a later tick
draws it, reading nothing: no tick did both, and the first measurement of
Phase 1 matched W6's writes with frames hundreds of milliseconds later,
136 to 552 ms at the median where a frame came 16 ms after each write.

**Decision:** A write's latency runs from the write to the end of the first
frame drawn by, or after, the first tick after it that processed output.
At the baseline every tick that read also drew, so the baseline's latencies
are those the corrected measure gives; the first measurement of Phase 1 is
kept apart, in `tools/bench-results/superseded/pacing-1-first-*.sexp`, and
Phase 1 was measured again.

**Alternatives:**
- The first frame after the write, whichever tick read it. Rejected: a frame
  drawn before the bytes were read would count.

### LEXTER-D265 — The display's rate is read when the window is made

**Status:** Implemented

**Context:** LEXTER-O102 takes the primary monitor's
video mode, 60 Hz where it reports none, and a `frame-rate` setting that
may lower it.

**Decision:** A compositor reads the primary monitor's refresh rate when it
makes its window, and computes its frame interval from it and the setting
at each tick, so that the setting may be changed while it runs. A
compositor without a window paces by 60 Hz.

**Alternatives:**
- The rate read at each tick. Not chosen: a call into GLFW at every tick
  for a value that changes when the monitor's mode does.

### Implementation

- **`src/panes/protocol.lisp`**, **`src/panes/vt-pane.lisp`**, and
  **`src/tn3270-pane/tn3270-pane.lisp`:** `pane-process-output` with its
  keys and second value (`src/panes/protocol.lisp:pane-process-output@788dc5d`,
  and its methods in `src/panes/vt-pane.lisp@788dc5d` and
  `src/tn3270-pane/tn3270-pane.lisp@788dc5d`;
  LEXTER-D261).
- **`src/panes/profile.lisp`:** the settings `frame-rate` and
  `drawing-share`, in `src/panes/profile.lisp:pane-profile@788dc5d`.
- **`src/panes/compositor.lisp`:** the compositor's `monitor-refresh`,
  `last-frame`, `last-frame-cost`, `frame-pending`, `clock-moved`, and
  `output-waiting`; `src/panes/compositor.lisp:frame-interval-ns@788dc5d`,
  `src/panes/compositor.lisp:compositor-frame-interval-ns@788dc5d`,
  `src/panes/compositor.lisp:compositor-next-frame-ns@788dc5d`,
  `src/panes/compositor.lisp:compositor-frame-due-p@788dc5d`,
  `src/panes/compositor.lisp:compositor-read-deadline@788dc5d`,
  `src/panes/compositor.lisp:%read-output@788dc5d`,
  `src/panes/compositor.lisp:%note-frame-changes@788dc5d`, and
  `src/panes/compositor.lisp:%note-frame-drawn@788dc5d`; and
  `src/panes/compositor.lisp:gui-tick@788dc5d`, which reads within the
  budget, keeps what changed until a frame is due, and only then flushes,
  builds the overlay list, and draws, recording the frame's drawing time.
- **`src/panes/packages.lisp`:** the settings' readers and writers.
- **`tools/bench-frames.lisp`:** `tools/bench-frames.lisp:latencies@788dc5d`
  as LEXTER-D264 measures.

### Tests

New suite `pacing`, in `tests/test-pacing.lisp`, 15 tests and 34 checks,
with no GL: a pane's reading without a limit, with a number of reads, past
its deadline, and with nothing waiting; the panes read in turn, a round past
the deadline, and whether output is still waiting; a tick's budget, its 2 ms
at least and its refresh interval at most; the frame interval from the
display and the setting; a frame due a refresh interval after the last, and
by its cost while output waits; and a change kept until a frame draws it.
The pane with a scripted backend moved from `tests/test-frame-stats.lisp`
to `tests/helpers.lisp`, with a journal of the order its reads are made in.

### Faults injected

- Each pane drained in turn: the test of the panes' taking turns fails.
- No minimum to the budget, or no cap on it: the tests of the budget fail.
- A setting that raises the rate: the test of the interval fails.
- Changes not cleared by a frame: the test of a change kept fails.
- No drawing share: the test of frames spaced by their cost fails.

### Measurements

The plan's set (LEXTER-D260) on the three settings,
as Phase 0, with the tool's corrected latency; the data are in
`tools/bench-results/pacing-1-*.sexp`.

Table: The plan's goals after Phase 1, at the large size, beside the baseline; medians, with 95th percentiles after a slash, ms.

| Goal | Measure | Baseline, NVIDIA | Phase 1, NVIDIA, compositor on / off | Baseline, llvmpipe | Phase 1, llvmpipe |
|---|---|---|---|---|---|
| 1 | W4: frames a second while output arrived | 0.1 | 31.0 / 31.1 | 0.1 | 4.8 |
| 1 | W4: longest without a frame | 12,882–13,209 | 133 / 226 | 13,012 | 259 |
| 1 | W4, W5: MB parsed a second | 1.50–1.54, 2.74–2.76 | 1.29, 2.33 / 1.27, 2.34 | 1.53, 2.78 | 1.28, 2.32 |
| 2 | Frames a second, swap interval 0: W3, W6 | 310–332, 74–75 | 57.6, 57.9 / 57.5, 58.3 | — | — |
| 3 | W3's latency, the driver's swap interval | 15.6/16.7 | 16.3/16.5 / 16.3/17.0 | 20.9/25.7 | 21.4/26.1 |
| 3 | W3's swap, the driver's swap interval | 13.3 | 0.05 / 0.09 | — | — |
| 4 | W1: wake-ups a second | 931 | 932 / 931 | 1000 | 1000 |
| 5 | Typing beside a stream, the driver's swap interval: latency, max | 2,580/9,305, 10,055 | 12.1/28.8, 72 / 13.9/31.7, 82 | 2,308/9,033, 9,784 | 16.9/28.4, 36 |
| 5 | Typing beside a stream, swap interval 0 | 2,610/9,335, 10,086 | 7.9/50.7, 66 / 8.8/50.9, 68 | — | — |
| 5 | Two full screens, the driver's swap interval: frames a second, each | 30 | 30 / 30 | 32 | 30 |
| 5 | Two full screens, swap interval 0: frames a second, each; latency | 78–81; 7–10 | 55; 16 / 55; 16 | — | — |

What Phase 1 shows, against the plan's goals:

- **Goal 1, in part.** A stream is drawn as it arrives: 31 frames a second
  on the NVIDIA driver, spaced by the drawing share, and 4.8 on llvmpipe,
  where 13 seconds passed without a frame. It parses at 82 to 84% of the
  baseline's rate on every driver, short of 90%. The rest is mostly the
  dispatcher's sleep: a streaming window reads for a refresh interval at
  most, and the loop then sleeps a millisecond, at about 85 ticks a second;
  Phase 2's waiting, which does not wait while output is, takes it up.
- **Goal 2, met.** With the swap interval at 0, no workload draws more than
  the display's 60 frames a second.
- **Goal 3, in part.** The swap no longer holds the loop: with the driver's
  swap interval, a paced frame's swap takes 0.05 ms, where it took 13.3,
  since the driver queues a flip that comes no sooner than the refresh. W3's
  latency is 16.3 ms at its median, against 15.6: W3 types a character the
  moment a frame is drawn, which waits for the next frame, a refresh
  interval later. Typed at 20 characters a second, as the pair's typist
  types, a character finds a frame due and is drawn in 8 to 14 ms.
- **Goal 4.** Unchanged, as Phase 2 is to change it.
- **Goal 5, in part.** Typing beside a stream takes 8 to 17 ms at its
  median, and 82 ms at most, where it took 2.3 to 2.6 seconds and 10
  seconds. Two windows each drawing full screens with the driver's swap
  interval still share the refresh, 30 frames a second each: each window
  swaps once a refresh, and the second swap of a refresh waits for the next.
  With the swap interval at 0 they draw 55 frames a second each.
- **Goal 6, met.** Every fixture matches.

For the gate of LEXTER-O99: with one window, paced frames
take the swap's wait out of the loop whatever the swap interval; with two
windows and the driver's swap interval, the swaps still divide the refresh
between them. The swap interval at 0, with frames paced, serves two
windows at 55 frames a second each, and tears where no desktop compositor
presents it.

### Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1114
  checks: 1108 pass and 6 fail. The failures are the reproduction tests of
  LEXTER-O25 and LEXTER-O34, as before; `pty-slow`'s two failures are those
  of LEXTER-O35, awaiting LEXTER-D74.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  NVIDIA driver and the pinned llvmpipe.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **The first measurement** of llvmpipe ran its first second beside the
  tables' tool, started by mistake at the same time; it is superseded.

### Files

Table: Files added or changed by Phase 1.

| File | Action | Description |
|---|---|---|
| `src/panes/protocol.lisp` | Modified | `pane-process-output`'s keys and second value |
| `src/panes/vt-pane.lisp` | Modified | A terminal pane's reading within limits |
| `src/tn3270-pane/tn3270-pane.lisp` | Modified | The TN3270 pane's method, its keys |
| `src/panes/profile.lisp` | Modified | The settings `frame-rate` and `drawing-share` |
| `src/panes/compositor.lisp` | Modified | The budget, due frames, and the drawing share |
| `src/panes/packages.lisp` | Modified | The settings' readers and writers |
| `tests/test-pacing.lisp` | **New** | Reading within a budget, and due frames |
| `tests/helpers.lisp` | Modified | The suite `pacing`; the scripted pane, with its journal |
| `tests/test-frame-stats.lisp` | Modified | The scripted pane moved to the helpers |
| `lexter.asd` | Modified | The new test file |
| `tools/bench-frames.lisp` | Modified | Latency to the first frame after the reading tick |
| `tools/bench-results/pacing-1-*.sexp` | **New** | Phase 1's measurements |
| `tools/bench-results/superseded/pacing-1-first-*.sexp` | **New** | Phase 1's first measurement, superseded |

### Outstanding Work

- **The gate:** LEXTER-O99, settled from these
  measurements. Measured further, with the swap interval set for each window
  of a pair (the update below).
- **Phase 2, idle waiting** (LEXTER-D254), with
  LEXTER-O100 and LEXTER-O103 settled;
  and Goal 1's last tenth of throughput, which the dispatcher's sleep takes.
- **Code references** to the code this phase adds, pinned to the commit that
  holds it. Done: they are pinned to `788dc5d`.

## Update 2026-11-28 — The gate: one window with vertical sync

This update records a measurement for the gate of
LEXTER-O99, at the steward's direction: two windows in one
loop, each with a swap interval of its own, to see whether the driver's wait
for vertical blank on one window alone keeps both windows at the refresh
rate, as both windows at 0 do, while sparing the other window's swap. Phase
1's code is as the update above leaves it.

### Design Decisions

### LEXTER-D266 — A pair's windows may each have a swap interval of their own

**Status:** Implemented

**Context:** Phase 1 measured two windows with the same swap interval:
with the driver's, which waits for vertical blank, they shared the refresh,
30 frames a second each; at 0, 55 each, though a window drawn at 0 may tear
where no desktop compositor presents it.

**Decision:** The tool's pair mode takes a swap interval for each window,
`--swap 1/0`, the first window's and then the second's. Both pairs, typing
beside a stream and two full-screen programs, ran with 1/1, 1/0, 0/1, and
0/0, in one session for each setting of the desktop's compositor, so that
the four compare with one another.

**Alternatives:**
- Phase 1's runs of 1/1 and 0/0 taken as they are, and 1/0 alone added.
  Not chosen: runs of one session compare better.

### Measurements

The data are in `tools/bench-results/vsync-one-window-compositor-on.sexp`
and `tools/bench-results/vsync-one-window-compositor-off.sexp`.

Table: Two windows in one loop, by each window's swap interval, the desktop's compositor on / off: frames a second, and latency, median/p95, ms.

| Swap intervals | Two full screens: frames a second, each | Two full screens: latency, each | Typing beside a stream: latency | The stream: MB a second |
|---|---|---|---|---|
| 1/1 | 30.0, 30.0 / 29.5, 30.4 | 29.4, 29.7 / 29.6, 29.6 | 11.4/26.0 / 13.4/31.0 | 1.33 / 1.33 |
| 1/0 | 53.7, 53.0 / 53.2, 53.0 | 16.1, 15.4 / 15.8, 15.5 | 8.3/50.8 / 8.6/22.1 | 1.33 / 1.33 |
| 0/1 | 54.1, 54.1 / 53.5, 53.5 | 15.7, 15.9 / 15.1, 15.7 | 18.1/33.1 / 18.8/34.2 | 1.31 / 1.22 |
| 0/0 | 55.1, 55.0 / 54.4, 54.0 | 16.1, 15.9 / 15.8, 15.8 | 8.8/19.7 / 9.1/50.4 | 1.33 / 1.33 |

What the measurement shows:

- **Vertical sync on one window serves both.** With the driver's wait on one
  window alone, two full-screen programs draw 53 to 54 frames a second each,
  their latency 15 to 16 ms, near the 54 to 55 of both windows at 0, where
  both windows waiting drew 30 each.
- **Which window waits matters.** When the window with vertical sync is the
  one that draws often, the stream of 0/1, its swap waits for vertical blank
  at times and holds the loop: typing in the other window takes 18 to 19 ms
  at its median, against 8 to 9 ms when the waiting window is the typing one,
  1/0, and the stream parses 1.22 MB a second, against 1.33, with the
  compositor off. A terminal cannot know beforehand which of its windows
  will be busy.
- **Tearing was not seen.** The steward watched the runs with the desktop's
  compositor off and saw no tearing in any window, those at 0 among them.
  W6 replaces every cell with words in random colours at each frame, which
  hides a tear's line; the observation does not show that windows at 0 do
  not tear.

### LEXTER-D267 — Tearing is judged by eye, by a bar that moves steadily

**Status:** Implemented

**Context:** W6's screens of random words hide a tear's line, and the tool
cannot see the screen.

**Decision:** A workload of the tool's own, W7, draws a vertical bar of four
full blocks, as tall as the window, three cells further right at each frame,
written as W6's screens are, a frame once the last is drawn; the steward
watched it, with the desktop's compositor off, in a window of 1600 by 960
pixels, for 20 seconds with the swap interval at 0 and then 20 at 1.

**Alternatives:**
- Tearing found by reading the screen back. Not possible from the
  application: what it can read is its own buffer, before the swap.

### The Test of Tearing

Both runs drew 58 frames a second, their latency 16 ms at the median; the
swap took 0.03 ms at its median at 0, and 0.04 ms at 1, its 95th percentile
1.2 ms (`tools/bench-results/tearing-compositor-off.sexp`). The steward saw,
at 0, tearing in about one bar in five; at 1, one tear and a few faint
flickers. Frames paced by Lexter's clock, at 60 a second, drift against a
display that refreshes at 59.95, so that a swap at 0 lands at any line of
the display's scan.

### Outstanding Work

- **A test of tearing,** with an edge that moves steadily. Done
  (LEXTER-D267).
- **LEXTER-O99,** the steward's to settle. Done: settled
  on 2026-11-28, a setting, `sync-to-monitor`, by default the swap interval
  0 where a desktop compositor runs and 1 where none does, built in Phase 3.

## Update 2026-11-28 — Phase 3: the swap

This update records Phase 3, built before Phase 2 at the steward's
direction: each window's swap interval follows a setting of the profile,
`sync-to-monitor`, as LEXTER-O99's Resolution settles it,
0 where a desktop compositor runs and 1 where none does. Phase 1's code is
as the updates above leave it.

### Problem

The swap interval was the driver's, which waits for vertical blank on the
NVIDIA driver, compositor or none. Two busy windows in one loop then shared
the refresh, 30 frames a second each, where at 0 they drew 55 each
(LEXTER-D266); and at 0 without a compositor, frames
tear (LEXTER-D267).

### Design Decisions

### LEXTER-D268 — The swap interval is applied before a frame, and the compositor asked again every two seconds

**Status:** Implemented

**Context:** A desktop's compositor may be switched on or off while a
terminal runs, as xfwm4's setting does at once. Asking the X server whether
one runs is a round trip, too dear for every frame.

**Decision:** A compositor keeps the swap interval it applied to its window,
and whether a desktop compositor ran when it last asked, and when. Before
each frame it draws, and once when its window is made, it works out the
interval its setting asks for, asking the X server again when its answer is
two seconds old, and calls `glfwSwapInterval` only when the interval
changes. A compositor switched on or off is followed within two seconds and
a frame.

**Alternatives:**
- Asking once, when the window is made. Not chosen: a compositor switched
  off afterwards leaves frames that tear.
- Watching the selection's owner by X events. Not chosen: GLFW owns the
  event queue, and a poll every two seconds costs less than a microsecond a
  frame.

### LEXTER-D269 — A compositor is found by the owner of `_NET_WM_CM_S<screen>`, and assumed off X11

**Status:** Implemented

**Context:** A compositing manager on X11 takes ownership of the selection
`_NET_WM_CM_S<screen>`, by the Extended Window Manager Hints; Wayland,
macOS, and Windows always composite. GLFW gives the X display by
`glfwGetX11Display`, which a build without X11 lacks.

**Decision:** `desktop-compositing-p`, in `lexter/gui`, asks the X server
for the selection's owner on the display's default screen, through Xlib's
`XInternAtom` and `XGetSelectionOwner` called by CFFI; where GLFW has no
X11 display, or Xlib's functions are not loaded, it answers true. With
xfwm4's compositing on, the selection has an owner; with it off, and under
Xvfb, none.

**Alternatives:**
- The screen of the window's monitor rather than the default screen. Not
  chosen: GLFW's X11 windows open on the default screen.

### LEXTER-D270 — The tool's swap sets Lexter's setting, and its runs record the interval applied

**Status:** Implemented

**Context:** The tool set the swap interval itself, after Lexter made the
window, and named the driver's interval `:driver`
(LEXTER-D260). Lexter now applies an interval before
every frame, which would undo the tool's.

**Decision:** `--swap 0` and `--swap 1` set the compositor's setting
`sync-to-monitor` to NIL and T; `--swap auto`, the default, leaves the
setting `:auto`, and replaces `:driver` in the plan's set. Each run records,
beside the swap asked for, the interval Lexter applied, `:swap-interval`.
The runs of earlier phases, with `:driver`, are compared with this phase's
`:auto`: both are what a terminal does when nobody sets the interval.

**Alternatives:**
- The tool calling `glfwSwapInterval` after each tick. Not chosen: it
  would measure an interval Lexter does not choose.

### Implementation

- **`src/gui.lisp`:** `src/gui.lisp:desktop-compositing-p@5ee83f0`,
  exported from `lexter/gui` (LEXTER-D269).
- **`src/panes/profile.lisp`:** the setting `sync-to-monitor`, `:auto`, T,
  or NIL, by default `:auto`, in `src/panes/profile.lisp:pane-profile@5ee83f0`.
- **`src/panes/compositor.lisp`:** the compositor's `swap-interval`,
  `compositing`, and `compositing-checked`;
  `src/panes/compositor.lisp:+compositing-check-ns+@5ee83f0`,
  `src/panes/compositor.lisp:swap-interval-for@5ee83f0`,
  `src/panes/compositor.lisp:%compositing-p@5ee83f0`,
  `src/panes/compositor.lisp:compositor-wanted-swap-interval@5ee83f0`, and
  `src/panes/compositor.lisp:%apply-swap-interval@5ee83f0`, called in
  `src/panes/compositor.lisp:gui-tick@5ee83f0` before a frame is drawn and
  in `gui-initialize` when the window is made
  (LEXTER-D268).
- **`src/packages.lisp`**, **`src/panes/packages.lisp`:** the exports, with
  the setting's readers and writers and `compositor-swap-interval`.
- **`tools/bench-frames.lisp`:**
  `tools/bench-frames.lisp:set-swap-interval@5ee83f0` through the setting,
  `--swap auto`, and the record's `:swap-interval`, in
  `tools/bench-frames.lisp:setting@5ee83f0`
  (LEXTER-D270).

### Tests

Three tests in the suite `pacing`, `tests/test-pacing.lisp`, 12 checks,
with no GL and no X server: the interval each value of the setting gives,
with a desktop compositor and without; a compositor's setting, `:auto` by
default, and the interval each value asks for; and the answer whether a
compositor runs, kept for two seconds.

### Faults injected

- `:auto` inverted, 1 with a compositor and 0 without: the tests of the rule
  and of the setting fail.
- The compositor asked at every frame: the test of the answer kept fails.

### Measurements

The plan's set (LEXTER-D260) on the three settings,
with the swap interval Lexter chooses in place of the driver's; the data are
in `tools/bench-results/pacing-3-*.sexp`. Lexter applied 0 in every run with
the desktop's compositor on, 1 to every run of `:auto` with it off, and 1
on llvmpipe under Xvfb, where no compositor runs.

Table: The plan's goals after Phase 3, at the large size, beside Phase 1, the swap interval left to the terminal (the driver's in Phase 1, Lexter's in Phase 3); medians, with 95th percentiles after a slash, ms.

| Goal | Measure | Phase 1, NVIDIA, compositor on / off | Phase 3, NVIDIA, compositor on / off | Phase 1, llvmpipe | Phase 3, llvmpipe |
|---|---|---|---|---|---|
| — | The swap interval applied | the driver's / the driver's | 0 / 1 | the driver's | 1 |
| 1 | W4: frames a second while output arrived | 31.0 / 31.1 | 31.9 / 30.7 | 4.8 | 4.9 |
| 1 | W4: longest without a frame | 133 / 226 | 76 / 51 | 259 | 254 |
| 1 | W4, W5: MB parsed a second | 1.29, 2.33 / 1.27, 2.34 | 1.30, 2.35 / 1.26, 2.29 | 1.28, 2.32 | 1.30, 2.35 |
| 2 | Frames a second: W3, W6 | 57.8, 58.3 / 57.6, 58.1 | 57.6, 58.4 / 57.6, 58.1 | 44.2, 27.9 | 44.4, 28.5 |
| 3 | W3's latency | 16.3/16.5 / 16.3/17.0 | 16.3/16.5 / 16.3/17.1 | 21.4/26.1 | 21.3/26.3 |
| 3 | W3's swap | 0.05/3.65 / 0.09/2.65 | 0.04/0.05 / 0.08/2.34 | 8.4/9.4 | 8.4/9.3 |
| 4 | W1: wake-ups a second | 932 / 931 | 932 / 931 | 1000 | 997 |
| 5 | Typing beside a stream: latency, max | 12.1/28.8, 72 / 13.9/31.7, 82 | 7.6/19.8, 67 / 13.5/57.5, 88 | 16.9/28.4, 36 | 17.2/28.4, 50 |
| 5 | Typing beside a stream: the stream's frames a second | 20.8 / 21.7 | 43.8 / 21.8 | 9.5 | 9.3 |
| 5 | Two full screens: frames a second, each; latency | 30; 29.4–29.7 / 30; 29.4–29.7 | 55; 16.0–16.2 / 30; 29.6 | 30; 30.7–31.1 | 31; 28.6–29.6 |

What Phase 3 shows, against the plan's goals:

- **Goal 5, for two windows, where a compositor runs.** With the desktop's
  compositor on, the terminal's own choice, 0, lets two windows each drawing
  full screens draw 55 frames a second, where they shared the refresh at 30
  each, their latency 16 ms against 29; a stream beside a typist draws 44
  frames a second against 21, and the typing takes 7.6 ms at its median
  against 12.1. These are the numbers of the swap interval at 0 in Phase 1.
- **Without a compositor, as before.** With the desktop's compositor off,
  and on llvmpipe, Lexter chooses 1, as the driver did, and the measures are
  Phase 1's within the runs' spread. The 95th percentile of typing beside a
  stream, 57.5 ms, against 31.7 in Phase 1 and 31.0 at the gate with the
  same interval (LEXTER-D266), is one run's.
- **Goal 3's swap.** With the compositor on, W3's swap at its 95th
  percentile takes 0.05 ms, where the driver's interval took 3.65.
- **Goals 1, 2, 4, and 6.** Unchanged: Goal 1's throughput, 81 to 84% of the
  baseline, and Goal 4's idle, are Phase 2's.

### Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1126
  checks: 1120 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  NVIDIA driver and the pinned llvmpipe.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

### Files

Table: Files added or changed by Phase 3.

| File | Action | Description |
|---|---|---|
| `src/gui.lisp` | Modified | `desktop-compositing-p` |
| `src/packages.lisp` | Modified | Its export |
| `src/panes/profile.lisp` | Modified | The setting `sync-to-monitor` |
| `src/panes/compositor.lisp` | Modified | The swap interval chosen and applied |
| `src/panes/packages.lisp` | Modified | The setting's readers and writers, `compositor-swap-interval` |
| `tests/test-pacing.lisp` | Modified | Three tests of the swap interval |
| `tools/bench-frames.lisp` | Modified | The swap through the setting; `auto`; the interval applied |
| `tools/bench-results/pacing-3-*.sexp` | **New** | Phase 3's measurements |

### Outstanding Work

- **Phase 2, idle waiting** (LEXTER-D254), with the
  watcher thread of LEXTER-O100's Resolution and Origin's
  mailbox waking the dispatcher, by LEXTER-O103's, made in
  Origin's code by its steward; and Goal 1's last tenth of throughput.
  Done: the update below.
- **Vertical sync on one window,** a further value of `sync-to-monitor`,
  should a system without a compositor need it; the pair mode's `--swap
  A/B` measures it.
- **Code references** to the code this phase adds, pinned to the commit that
  holds it. Done: they are pinned to `5ee83f0`.

## Update 2026-11-28 — Phase 2: idle waiting

This update records Phase 2, built after Phase 3 at the steward's
direction: the dispatchers wait until an object next needs a tick
(LEXTER-D254), and one thread wakes them when output
arrives, as LEXTER-O100's Resolution settles. Origin's
mailbox is to wake its dispatcher, as LEXTER-O103's
Resolution settles, by a change in Origin's code that its steward makes;
the steward chose its shape, a wake function given to `make-mailbox` as
`:wake`. Phase 3's code is as the update above leaves it.

### Problem

Both dispatchers slept a millisecond between rounds, whatever their objects
needed: an idle terminal ticked 930 times a second, and the sleep took a
tenth of a stream's rate of parsing (Phase 1's update above).

### Design Decisions

The steward settled the shape of Origin's wake and the longest wait of its
dispatcher (LEXTER-D275); the rest were made while
building and measuring.

### LEXTER-D271 — The main thread arms a descriptor once it has read it dry, and the watcher disarms it when it fires

**Status:** Implemented

**Context:** LEXTER-O100's Resolution: one thread waits on
every pane's descriptor and posts GLFW an empty event, and does not post
again for the same bytes. A descriptor may hold bytes that a tick, limited
by its budget, leaves unread.

**Decision:** The watcher, in `lexter/gui`, keeps a set of descriptors,
each armed or not. A compositor arms a live pane's descriptor after a tick
whose reading found no more of the pane's output waiting; while output
waits, the dispatcher does not wait, and the descriptor stays disarmed. The
watcher's thread polls the armed descriptors and a pipe of its own, which
wakes the poll when the set changes; when descriptors are readable it
disarms them and calls its wake function once. The wake function is the
dispatcher's: `run-gui-loop` and Origin's dispatcher start the watcher with
one that posts GLFW an empty event, and stop it, joining its thread, before
GLFW is terminated; the starts are counted. Destroying a pane removes its
descriptor from the set before the backend closes it. Since `poll` reports
a descriptor readable for as long as it is, bytes that arrive between the
last read and the arming still wake the dispatcher.

**Alternatives:**
- The watcher posting for every readable descriptor at every poll. Not
  chosen: while a tick has not yet read the bytes, it would post without
  end.
- The thread started at the first arming and left running. Not chosen: an
  empty event posted after GLFW is terminated is an error.

### LEXTER-D272 — A descriptor that wakes the dispatcher and gives nothing waits longer each time

**Status:** Implemented

**Context:** A descriptor may be readable with nothing for the pane to
process: the telnet client takes a connection the server closed as still
connected, while its socket reads as at its end; a PTY whose child has
exited reads as hung up, until the pane finds its child gone.

**Decision:** A compositor arms a descriptor quietly when its pane has
processed no output since the descriptor was last armed. A descriptor that
fired and is armed quietly is left out of the watcher's poll for a delay:
1 ms the first time, twice the last each time after, and 1 s at most; armed
after its pane processed output, it is watched at once and its delay starts
again. A pane whose backend is dead is not armed.

**Alternatives:**
- Making every backend close what has ended. Not chosen as the only
  safeguard: a backend that does not would spin the loop.

### LEXTER-D273 — A compositor's next tick is at once, at its next frame, or at its next blink

**Status:** Implemented

**Context:** A compositor builds its overlay list only when a frame is due,
so that a change of the overlay list alone, as a cursor's move or the focus
changing between panes, is found only then; a cursor blinks in its own
phase for five seconds after its pane's activity (LEXTER-D147); blinking
text, by a steady clock (LEXTER-D94).

**Decision:** `gui-next-deadline` gives, for a compositor: 0 before its
first tick, while output waits, or while a resize waits; the time until its
next frame is due, while a change is kept for a frame or an event has come
since its overlay list was last built; else the time until the blink clock
next turns, or a cursor of the active workspace next changes its phase,
whichever is sooner. Each of the compositor's callbacks marks that an event
has come; a frame's building of the overlay list clears it. The blink clock
turns every half second, whether anything blinks or not, so that an idle
window wakes twice a second, as Goal 4 allows. `wait-for-work` waits for
the least deadline of its objects with `glfwWaitEventsTimeout`, called by
CFFI, which `cl-glfw3` does not bind; with `glfwWaitEvents` when none gives
one; and only polls when any gives 0.

**Alternatives:**
- The blink clock left out while nothing on the screen blinks. Not chosen
  for this phase: it needs each pane to say whether it shows blinking text.
- Every event drawing a frame. Not chosen: an event that changes nothing,
  as the pointer moving over a pane without mouse reporting, would draw.

### LEXTER-D274 — A TN3270 poll that processed data says more may be waiting

**Status:** Implemented

**Context:** The TN3270 client reads its socket's stream until its buffer is
full; bytes left in the stream's buffer do not make the descriptor readable,
so that the watcher would not wake the dispatcher for them.

**Decision:** The TN3270 pane's `pane-process-output` returns, as its second
value, whether it processed data: the next round polls again, and finds
nothing or takes the rest. The terminal panes need no change: a telnet
pane's read checks the stream's buffer, and stops only when it is empty.

**Alternatives:**
- The client reading the stream dry. Not chosen: a change to the client's
  framing of records, outside this plan.

### LEXTER-D275 — Origin's dispatcher gives its mailbox a wake function, and waits half a second at most

**Status:** Implemented

**Context:** LEXTER-O103's Resolution: Origin's mailbox
wakes the dispatcher when a command is sent. Until Origin's change lands, a
command waits for the dispatcher's next wake, and with no window open the
dispatcher would wait for ever.

**Decision:** At the steward's direction: Lexter's bridge makes its mailbox
with `:wake`, a function that posts GLFW an empty event while GLFW is
initialized, guarded by a lock that GLFW's termination also takes; where
Origin's `make-mailbox` does not yet take the keyword, it makes the mailbox
without it. `run-main-loop` waits half a second at most, `:longest-wait`,
in place of `:poll-interval`, which no caller passed; the cap stays once
Origin wakes the dispatcher, as a safeguard. The loop waits, then drains
the mailbox, then ticks; `stop-main-loop` wakes it.

**Alternatives:**
- The cap only until Origin's change lands. Not chosen by the steward.

### LEXTER-D276 — The tool's feeder and observer say when they next need a tick

**Status:** Implemented

**Context:** The tool's feeder and observer are objects of the dispatcher's
loop; with `gui-next-deadline`'s default, 0, the loop would never wait, and
the runs would measure nothing of Phase 2.

**Decision:** The feeder needs a tick at once while it has bytes to write,
when the item it wrote has been shown, and when its run is done; while it
waits for the terminal, no later than its run's end, or the idle
workloads' end; while a stream is written, every 50 ms. The observer gives
its terminal's deadline. The streams are written by `cat` in the terminal's
shell, as before, so that the dispatcher waits for them as for any program.

**Alternatives:**
- The feeders in threads of their own. Not chosen: the items' feeders write
  when a frame has been drawn, which the loop knows.

### Implementation

- **`src/watcher.lisp`** (new): the watcher's set of descriptors,
  `src/watcher.lisp:watch-descriptor@d763494`,
  `src/watcher.lisp:unwatch-descriptor@d763494`,
  `src/watcher.lisp:descriptor-armed-p@d763494`,
  `src/watcher.lisp:next-quiet-delay@d763494`, its thread,
  `src/watcher.lisp:%watch@d763494`,
  `src/watcher.lisp:start-descriptor-watcher@d763494`,
  `src/watcher.lisp:stop-descriptor-watcher@d763494`, and
  `src/watcher.lisp:with-descriptor-watcher@d763494`
  (LEXTER-D271, LEXTER-D272).
- **`src/gui.lisp`:** `src/gui.lisp:gui-next-deadline@d763494`,
  `src/gui.lisp:wait-seconds@d763494`, `src/gui.lisp:wait-for-work@d763494`,
  `src/gui.lisp:post-empty-event@d763494`, and `src/gui.lisp:run-gui-loop@d763494`,
  which waits in place of its sleep, with the watcher started
  (LEXTER-D273).
- **`src/overlays.lisp`:** `src/overlays.lisp:cursor-phase-change-in@d763494`.
- **`src/panes/protocol.lisp`:** `src/panes/protocol.lisp:pane-descriptor@d763494`,
  and a `pane-destroy` method before every pane's, which removes its
  descriptor.
- **`src/panes/vt-pane.lisp`**, **`src/panes/uterm-pane.lisp`**,
  **`src/telnet-pane/telnet-pane.lisp`**, **`src/telnet/client.lisp`:**
  `src/panes/vt-pane.lisp:vt-pane-backend-descriptor@d763494`, the PTY's master
  descriptor and the telnet socket's, by
  `src/telnet/client.lisp:telnet-descriptor@d763494`.
- **`src/tn3270-pane/tn3270-pane.lisp`**, **`src/tn3270/client.lisp`:** the
  TN3270 pane's descriptor, by `src/tn3270/client.lisp:client-descriptor@d763494`,
  and its second value, in `src/tn3270-pane/tn3270-pane.lisp@d763494`
  (LEXTER-D274).
- **`src/panes/compositor.lisp`:** the compositor's `input-pending`,
  `panes-waiting`, and `panes-read`; `src/panes/compositor.lisp:%read-output@d763494`,
  which keeps them; `src/panes/compositor.lisp:%arm-descriptors@d763494`, called
  in `src/panes/compositor.lisp:gui-tick@d763494` after reading;
  `src/panes/compositor.lisp:%event-compositor@d763494`, by which every callback
  marks an event; `src/panes/compositor.lisp:compositor-next-deadline@d763494`
  and its `gui-next-deadline` method.
- **`src/unix-term.lisp`:** the standalone terminal's `gui-next-deadline`,
  in `src/unix-term.lisp@d763494`.
- **`src/origin-gui.lisp`:** `src/origin-gui.lisp:%wake-main-loop@d763494`,
  `src/origin-gui.lisp:%make-gui-mailbox@d763494`,
  `src/origin-gui.lisp:run-main-loop@d763494` with `:longest-wait`, and
  `src/origin-gui.lisp:stop-main-loop@d763494`
  (LEXTER-D275).
- **`src/packages.lisp`**, **`src/panes/packages.lisp`**,
  **`src/packages-unix-term.lisp`**, **`src/telnet/packages.lisp`**,
  **`src/tn3270/packages.lisp`**, **`lexter.asd`:** the exports and the new
  files.
- **`tools/bench-frames.lisp`:** the feeder's and the observer's
  `gui-next-deadline`, in `tools/bench-frames.lisp@d763494`
  (LEXTER-D276).

### Tests

New file `tests/test-waiting.lisp`, in the suite `pacing`, 17 tests and 54
checks, with no GL and no display: a descriptor armed once until it fires,
forgotten when unwatched, and watched after its delay when quiet, the delay
doubling to 1 s; the watcher's thread, on pipes, waking once for a readable
descriptor until it is armed again, taking a descriptor armed while it
waits, and stopping with its last dispatcher; a pane read dry armed, and
quietly when it gave nothing, a pane with output waiting and a dead pane
not armed, and a pane destroyed forgotten; a cursor's next change of phase;
the dispatcher's wait; and a compositor's next tick, at once, at its next
frame, and at its next blink, and an event marking it. The fixture
`with-clean-watcher`, in `tests/helpers.lisp`, gives each test an empty set
and no thread, closes the pipes it makes, and puts back the image's set;
the scripted pane with a descriptor, `descriptor-pane`, is there too.

### Faults injected

- A descriptor not disarmed when it fires: the tests of arming and of the
  watcher's thread fail.
- No delay for a quiet descriptor: the tests of the delay fail.
- Every pane armed, waiting or dead: the tests of the panes' arming fail.
- No cursor phase in the deadline: the tests of the cursor and of an idle
  compositor fail.
- An event not marked: the test of the event fails.
- No removal on destroying a pane: its test fails.
- A change or an event ignored by the deadline: the tests of the frame's
  deadline fail.

### Measurements

The plan's set (LEXTER-D260) on the three settings,
as Phase 3; the data are in `tools/bench-results/pacing-2-*.sexp`. The
dispatcher of Origin, which the tool does not run, was measured by a
script: a terminal of a shell started by `run-main-loop`, idle for 10
seconds after 3, and a command sent at the end.

Table: The plan's goals after Phase 2, at the large size, beside Phase 3, with the swap interval Lexter chooses; medians, with 95th percentiles after a slash, ms.

| Goal | Measure | Phase 3, NVIDIA, compositor on / off | Phase 2, NVIDIA, compositor on / off | Phase 3, llvmpipe | Phase 2, llvmpipe |
|---|---|---|---|---|---|
| 1 | W4: frames a second while output arrived | 31.9 / 30.7 | 29.5 / 32.0 | 4.9 | 4.9 |
| 1 | W4: longest without a frame | 76 / 51 | 127 / 58 | 254 | 257 |
| 1 | W4, W5: MB parsed a second | 1.30, 2.35 / 1.26, 2.29 | 1.40, 2.50 / 1.40, 2.52 | 1.30, 2.35 | 1.38, 2.50 |
| 1 | W4, W5: of the baseline's rates, 1.54 and 2.81 | 84%, 84% / 82%, 81% | 91%, 89% / 91%, 90% | 84%, 84% | 90%, 89% |
| 2 | Frames a second: W3, W6 | 57.6, 58.4 / 57.6, 58.1 | 59.7, 59.1 / 59.7, 58.9 | 44.4, 28.5 | 52.4, 31.4 |
| 3 | W3's latency | 16.3/16.5 / 16.3/17.1 | 16.7/19.0 / 16.7/17.1 | 21.3/26.3 | 18.7/24.1 |
| 3 | W3's swap | 0.04/0.05 / 0.08/2.34 | 0.03/2.15 / 0.08/4.16 | 8.4/9.3 | 8.0/9.2 |
| 4 | W1: wake-ups a second | 932 / 931 | 2 / 2 | 890 | 2 |
| 4 | W1: CPU | 2.1% / 2.2% | 0.2% / 0.1% | 29.5% | 26.4% |
| 4 | Wake-ups a second while W3 is typed, and W4 streamed | 932, 88 / 927, 85 | 239, 15 / 249, 14 | 2299, 310 | 2708, 251 |
| 5 | Typing beside a stream: latency, max | 7.6/19.8, 67 / 13.5/57.5, 88 | 7.7/19.0, 67 / 12.8/30.5, 73 | 17.2/28.4, 50 | 17.0/25.8, 43 |
| 5 | Typing beside a stream: the stream's frames a second | 43.8 / 21.8 | 34.9 / 20.8 | 9.3 | 9.1 |
| 5 | Two full screens: frames a second, each; latency | 55; 16.0–16.2 / 30; 29.6 | 55.4–55.7; 16.6–16.7 / 29.2–30.0; 27.2–32.2 | 31; 28.6–29.6 | 36.7; 24.6–26.2 |
| 5 | Origin's dispatcher, idle: wake-ups a second, CPU | — | 2.5, 0.15% | — | — |

What Phase 2 shows, against the plan's goals:

- **Goal 4, met.** An idle terminal wakes twice a second, for its blink
  clock, where it woke 930 times, and takes 0.1 to 0.2% of a core, where it
  took 2%; as many as four times a second in the five seconds after
  activity, while its cursor blinks in its own phase. Origin's dispatcher,
  idle with a terminal, wakes 2.5 times a second. On llvmpipe the process
  still takes 26% of a core: llvmpipe's own threads, at 101 switches a
  second, and its two frames a second of 20 ms each.
- **Goal 1, all but met.** Without the sleep, W4 parses at 91% of the
  baseline's rate and W5 at 89 to 90%, against 81 to 84% in Phase 3; on
  llvmpipe 90% and 89%. Frames while a stream arrives are as in Phase 3,
  29.5 to 32 a second on the NVIDIA driver.
- **Goal 2, met.** No workload draws more than 59.7 frames a second, the
  display refreshing at 59.95; W3 and W6, which wait for each frame, now
  draw near the rate, where the sleep held them at 57.6 to 58.4.
- **Goal 3, as before.** W3's latency is 16.7 ms at its median, against
  16.3: W3 types the moment a frame is drawn, and without the sleep its
  character arrives sooner after the frame, to wait a whole frame interval,
  16.7 ms at the 60 Hz GLFW reports. The swap's 95th percentile rose, to
  2.1 ms with the compositor on and 4.2 off, as frames come at 59.7 a second
  against a display at 59.95, so that two frames fall in one refresh now and
  then. Typing at 20 characters a second, beside a stream, takes 7.7 ms at
  its median.
- **Goal 5, for both dispatchers.** Both wait; two full screens draw 55 to
  56 frames a second each with a compositor, and 37 on llvmpipe, against
  31. A stream beside a typist drew 34.9 frames a second with the
  compositor on, against 43.8 in Phase 3, at the same rate of parsing; this
  is not yet explained. A command sent to Origin's dispatcher took 76 to
  84 ms, Origin's mailbox not yet waking it.
- **Goal 6, met.** Every fixture matches.

### Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1180
  checks: 1174 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before; `pty-slow`'s two failures are those of LEXTER-O35,
  awaiting LEXTER-D74.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  NVIDIA driver and the pinned llvmpipe.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.
- **Traces.** A terminal's ticks traced under `run-gui-loop` and under
  Origin's dispatcher, idle: a tick at each turn of the blink clock and of
  the cursor's phase, and none else. A first trial at the medium size woke
  7 times a second, with the pointer, it seems, over the window; the traces
  show no other cause.

### Files

Table: Files added or changed by Phase 2.

| File | Action | Description |
|---|---|---|
| `src/watcher.lisp` | **New** | The descriptor watcher |
| `src/gui.lisp` | Modified | `gui-next-deadline`, `wait-for-work`; `run-gui-loop` waits |
| `src/overlays.lisp` | Modified | `cursor-phase-change-in` |
| `src/panes/protocol.lisp` | Modified | `pane-descriptor`; the descriptor removed on destroying a pane |
| `src/panes/vt-pane.lisp` | Modified | `vt-pane-backend-descriptor` |
| `src/panes/uterm-pane.lisp` | Modified | The PTY's descriptor |
| `src/telnet-pane/telnet-pane.lisp` | Modified | The telnet socket's descriptor |
| `src/telnet/client.lisp` | Modified | `telnet-descriptor` |
| `src/tn3270-pane/tn3270-pane.lisp` | Modified | The TN3270 socket's descriptor; the second value |
| `src/tn3270/client.lisp` | Modified | `client-descriptor` |
| `src/panes/compositor.lisp` | Modified | Arming, events marked, the next deadline |
| `src/unix-term.lisp` | Modified | The standalone terminal's deadline |
| `src/origin-gui.lisp` | Modified | Origin's dispatcher waits; its mailbox's wake |
| `src/packages.lisp`, `src/panes/packages.lisp`, `src/packages-unix-term.lisp`, `src/telnet/packages.lisp`, `src/tn3270/packages.lisp` | Modified | Exports |
| `lexter.asd` | Modified | The new files |
| `tests/test-waiting.lisp` | **New** | The watcher, the deadlines, the wait |
| `tests/helpers.lisp` | Modified | `with-clean-watcher`; the pane with a descriptor |
| `tools/bench-frames.lisp` | Modified | The feeder's and the observer's deadlines |
| `tools/bench-results/pacing-2-*.sexp` | **New** | Phase 2's measurements |

### Outstanding Work

- **Origin's mailbox,** taking `:wake` and calling it when a command is
  sent, in Origin's code by its steward (LEXTER-O103);
  Lexter's bridge passes it once `make-mailbox` takes it. Done: the update
  below.
- **W5's rate,** 89 to 90% of the baseline's, at the edge of Goal 1.
- **The frame interval from the display's own rate:** GLFW gives a monitor's
  refresh as a whole number, 60 where the display refreshes at 59.95, so
  that paced frames now and then fall two in one refresh, and the swap
  waits. Done: the update "Frames paced at the display's own rate" below.
- **The stream's frames beside a typist,** fewer than in Phase 3 with the
  compositor on, to be understood. Done: lost to swaps that waited for the
  next refresh, and regained with frames paced at the display's own rate
  (the same update).
- **The blink clock,** which wakes an idle window twice a second whether or
  not anything blinks.
- **Changes made from other threads,** as to a function pane, which no
  descriptor announces: drawn at the next wake, half a second at most,
  unless the thread posts an empty event; and a `run-gui-loop` stop flag
  set from another thread, seen as late.
- **Code references** to the code this phase adds, pinned to the commit that
  holds it. Done: they are pinned to `d763494`.

## Update 2026-11-28 — Origin's mailbox wakes the dispatcher

This update records Lexter's side of LEXTER-O103: Origin's
mailbox now takes a wake function, `:wake`, and calls it after each command
is queued, outside its lock, ignoring an error it signals
(ORIGIN-DRAFT-mailbox-wake, at ORIGIN's revision `a73df37`). Phase 2's code
is as the update above leaves it.

### Design Decisions

### LEXTER-D277 — The bridge's mailbox always has its wake function

**Status:** Implemented

**Context:** Lexter's bridge made its mailbox with `:wake` where Origin's
`make-mailbox` took it, and without it where it did not
(LEXTER-D275). Origin's `make-mailbox` now takes it
(ORIGIN-DRAFT-mailbox-wake-D1).

**Decision:** `%make-gui-mailbox` makes the mailbox with `:wake` alone,
`%wake-main-loop`; an Origin without the keyword is no longer provided for.
The dispatcher's half-second cap stays, as a safeguard should a wake be
missed.

**Alternatives:**
- Keeping the fallback. Not chosen: Lexter's federated Origin is the one
  that takes the keyword, and the fallback would hide a mailbox that does
  not wake.

### Measurements

A script started `run-main-loop` with a terminal of a shell, idle, and sent
the dispatcher, from another thread, ten empty commands by
`run-on-executor` at irregular times, 0.2 to 0.8 s apart; then ten more
with the mailbox's wake function taken away; then stopped the terminal by
`origin:stop`.

Table: A command sent to Origin's idle dispatcher, from send to return, ms.

| Command | Median | Longest |
|---|---|---|
| Empty, the mailbox waking the dispatcher | 0.10 | 3.5 |
| Empty, the mailbox not waking it | 239 | 310 |
| `origin:stop`, waking (Phase 2, not waking: 76–84) | 16–19 | — |

Without the wake a command waits for the dispatcher's next turn of the
blink clock, half a second at most; with it, a tenth of a millisecond.

### Verification

- **The test systems.** `lexter/origin-tests` gives its same 23 passes and
  28 failures; Origin's `origin-tests`, at `a73df37`, 299 checks, all pass.
- `lexter/origin` compiles without warnings.

### Files

Table: Files changed by this update.

| File | Action | Description |
|---|---|---|
| `src/origin-gui.lisp` | Modified | The mailbox always made with `:wake`, in `src/origin-gui.lisp:%make-gui-mailbox@b1fcec4` |

### Outstanding Work

- **Code references** to the code this update changes, pinned to the commit
  that holds it. Done: pinned to `b1fcec4`.

## Update 2026-11-28 — Frames paced at the display's own rate

This update records a follow-up to Phase 2, at the steward's direction:
frames are paced at the display's refresh rate as XRandR gives it, not as
GLFW rounds it. The code of Phase 2 and of the mailbox's wake is as the
updates above leave it.

### Problem

GLFW gives a video mode's refresh rate as a whole number. On X11 it takes
the rate of the XRandR mode, its pixel clock over its total pixels, and
rounds it: the display measured, 154 MHz over 2080 by 1235 pixels,
refreshes at 59.950 Hz, and GLFW says 60. Frames paced at 60 a second, as
Phase 2's waiting lets them be, fell now and then two in one refresh: the
swap's 95th percentile was 2.1 ms with the desktop's compositor on and
4.2 ms with it off, and a stream beside a typist drew fewer frames than in
Phase 3 (Phase 2's update, Outstanding Work).

### Design Decisions

### LEXTER-DRAFT-frame-pacing-log-D22 — A compositor paces its frames at the XRandR mode's rate, unrounded

**Status:** Proposed

**Context:** LEXTER-O102's Resolution paces frames at the primary monitor's
video-mode refresh rate, read when the window is made (LEXTER-D265). GLFW
opens libXrandr privately, so that Lexter cannot call it through GLFW's
symbols; GLFW gives the XRandR CRTC of a monitor by `glfwGetX11Adapter`.

**Decision:** `monitor-refresh-rate`, in `lexter/gui`, computes a monitor's
rate as GLFW does, from its CRTC's current XRandR mode, without rounding:
the pixel clock over the horizontal total times the vertical total, the
vertical total doubled for a double-scanned mode and halved for an
interlaced one, as `xrandr` computes it. It opens libXrandr itself and
finds its functions when called. Where GLFW runs on no X11 display, or
XRandR cannot say, it gives GLFW's whole number, and 0 where that is
unknown, as under Xvfb, where a compositor keeps 60 Hz as before. The
compositor's `monitor-refresh` holds a real number. The tool records the
rate a run was paced at, `:monitor-refresh`, beside GLFW's.

**Alternatives:**
- Pacing a little below GLFW's rate. Not chosen: it guesses, and leaves
  frames slower than the display wherever the rate is exact.
- The rate measured from the swaps' times, as `GLX_OML_sync_control` would
  give it. Not chosen: an extension of GLX that NVIDIA's driver does not
  offer, and a wait for vertical blank to learn from.

### Implementation

- **`src/gui.lisp`:** `src/gui.lisp:mode-refresh-rate@c429a88`,
  `src/gui.lisp:monitor-refresh-rate@c429a88`, by
  `src/gui.lisp:%xrandr-refresh-rate@c429a88`, and the XRandR structures they
  read.
- **`src/panes/compositor.lisp`:**
  `src/panes/compositor.lisp:%primary-monitor-refresh@c429a88` by
  `monitor-refresh-rate`; the compositor's `monitor-refresh`, a real.
- **`src/packages.lisp`:** the exports.
- **`tools/bench-frames.lisp`:** the record's `:monitor-refresh`, in
  `tools/bench-frames.lisp:setting@c429a88`, and its report.

### Tests

One test in the suite `pacing`, `tests/test-pacing.lisp`, 5 checks: a
mode's rate from its pixel clock and totals, 59.95017 Hz for the display
measured and frames 16,680,519 ns apart, a double-scanned and an
interlaced mode, and a mode with no totals. With the rate rounded as GLFW
rounds it, the test fails.

### Measurements

The plan's set (LEXTER-D260) on the NVIDIA driver, with the desktop's
compositor on and off; every run was paced at 59.95017 Hz. llvmpipe under
Xvfb, which reports no rate, is paced as before, and was not measured
again. The data are in
`tools/bench-results/pacing-refresh-nvidia-compositor-on.sexp` and
`tools/bench-results/pacing-refresh-nvidia-compositor-off.sexp`.

Table: Phase 2, paced at GLFW's 60 Hz, beside this update, paced at 59.950 Hz, the swap interval Lexter chooses, at the large size, the desktop's compositor on / off; medians, with 95th percentiles after a slash, ms.

| Measure | Paced at 60 Hz | Paced at 59.950 Hz |
|---|---|---|
| W3's swap | 0.03/2.15 / 0.08/4.16 | 0.03/0.04 / 0.08/1.70 |
| W3's latency | 16.7/19.0 / 16.7/17.1 | 16.8/16.8 / 16.8/16.9 |
| W6's swap | 0.02/0.07 / 0.06/3.25 | 0.02/0.04 / 0.06/1.87 |
| W6's latency | 16.5/19.0 / 16.5/18.3 | 16.5/18.1 / 16.5/18.2 |
| Frames a second: W3, W6 | 59.7, 59.1 / 59.7, 58.9 | 59.7, 59.7 / 59.6, 59.2 |
| W4: frames a second while output arrived; longest without a frame | 29.5; 127 / 32.0; 58 | 31.5; 56 / 31.1; 158 |
| W4, W5: MB parsed a second | 1.40, 2.50 / 1.40, 2.52 | 1.37, 2.48 / 1.36, 2.46 |
| Typing beside a stream: latency, max | 7.7/19.0, 67 / 12.8/30.5, 73 | 7.4/17.5, 59 / 10.5/27.7, 71 |
| Typing beside a stream: the stream's frames a second | 34.9 / 20.8 | 42.5 / 19.2 |
| Two full screens: frames a second, each; latency | 55.4–55.7; 16.6/23.4–16.7/24.9 / 29.2–30.0 | 59.3–59.5; 16.6/17.7–16.7/17.3 / 29.9–30.1 |
| W1: wake-ups a second, CPU | 2, 0.2% / 2, 0.1% | 2, 0.1% / 2, 0.1% |

What the measurement shows:

- **With a compositor, the swap no longer waits.** W3's swap takes 0.04 ms
  at its 95th percentile, where it took 2.15, and its latency 16.8 ms at
  its 95th percentile, where it took 19.0.
- **Two windows gain most.** Two full screens in one loop draw 59.3 to 59.5
  frames a second each, where they drew 55.4 to 55.7, their latency at its
  95th percentile 17.3 to 17.7 ms against 23.4 to 24.9; and a stream beside
  a typist draws 42.5 frames a second, where Phase 2 drew 34.9 and Phase 3
  43.8. The frames a stream lost in Phase 2 were lost to swaps that waited
  for the next refresh.
- **Without a compositor, the swap waits less.** With the swap interval at
  1, W3's swap takes 1.7 ms at its 95th percentile, against 4.2: Lexter's
  clock and the display's still drift, so that a frame begun just before
  vertical blank waits for it.
- **Throughput as before.** W4 and W5 parse at 1.36 to 1.37 and 2.46 to
  2.48 MB a second, against 1.40 and 2.50 to 2.52, 88 to 89% of the
  baseline's rates, within the runs' spread; they draw more frames, 457 for
  W4 against 419 with the compositor on.

### Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1185
  checks: 1179 pass and 6 fail, the reproduction tests of LEXTER-O25 and
  LEXTER-O34, as before.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  NVIDIA driver and the pinned llvmpipe.
- **The rate read.** `monitor-refresh-rate` gives 59.95017 Hz for the
  display, where GLFW gives 60, and 0 under Xvfb.

### Files

Table: Files changed by this update.

| File | Action | Description |
|---|---|---|
| `src/gui.lisp` | Modified | The display's rate from XRandR |
| `src/panes/compositor.lisp` | Modified | Frames paced at it |
| `src/packages.lisp` | Modified | Exports |
| `tests/test-pacing.lisp` | Modified | The test of a mode's rate |
| `tools/bench-frames.lisp` | Modified | The rate a run was paced at |
| `tools/bench-results/pacing-refresh-*.sexp` | **New** | This update's measurements |

### Outstanding Work

- **Code references** to the code this update changes, pinned to the commit
  that holds it. Done: pinned to `c429a88`.
- **The swap's wait without a compositor,** 1.7 ms at its 95th percentile:
  frames timed by vertical blank itself, rather than by Lexter's clock,
  would remove it.

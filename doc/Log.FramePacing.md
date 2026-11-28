---
id:            LEXTER-DRAFT-frame-pacing-log
title:         "Frame Pacing and Idle Waiting: Development Log"
genre:         Log
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Frame pacing, Phase 0: the tool and the baseline (2026-11-28); Phase 1: budgets and due frames (2026-11-28); Phase 3: the swap (2026-11-28)"
relates-to:
  - LEXTER-DRAFT-frame-pacing
  - LEXTER-DRAFT-frame-costs-log
  - LEXTER-0034
decisions:
  - LEXTER-DRAFT-frame-pacing-log-D1
  - LEXTER-DRAFT-frame-pacing-log-D2
  - LEXTER-DRAFT-frame-pacing-log-D3
  - LEXTER-DRAFT-frame-pacing-log-D4
  - LEXTER-DRAFT-frame-pacing-log-D5
  - LEXTER-DRAFT-frame-pacing-log-D6
  - LEXTER-DRAFT-frame-pacing-log-D7
  - LEXTER-DRAFT-frame-pacing-log-D8
  - LEXTER-DRAFT-frame-pacing-log-D9
  - LEXTER-DRAFT-frame-pacing-log-D10
  - LEXTER-DRAFT-frame-pacing-log-D11
  - LEXTER-DRAFT-frame-pacing-log-D12
  - LEXTER-DRAFT-frame-pacing-log-D13
  - LEXTER-DRAFT-frame-pacing-log-D14
---

# Frame Pacing and Idle Waiting: Development Log

This document chronicles the plan of frame pacing and idle waiting
([LEXTER-DRAFT-frame-pacing](Plan.FramePacing.md)), phase by phase, as its
roadmap lays them out:

0. **The baseline and the tool.**
1. **Budgets and due frames.**
2. **Idle waiting.**
3. **The swap,** as the plan's LEXTER-DRAFT-frame-pacing-O1 is answered;
   built before Phase 2, at the steward's direction.

This first part records Phase 0: what the benchmark tool,
`tools/bench-frames.lisp`, gained to measure the plan's goals, and the
baseline it measured before any of Lexter is changed. Each later phase is a
dated update, measured with the same runs
(LEXTER-DRAFT-frame-pacing-D4).

## Problem

The plan states its goals in the measurements of the frame-cost
measurement ([LEXTER-DRAFT-frame-costs-log](Log.FrameCosts.md)), and two of
them in measurements that tool did not take: the frames drawn while a
stream arrives, against the refresh rate (Goal 1), and two windows served by
one loop (Goal 5). A typist that writes a character only once the last is
drawn, as W3's does, also cannot show a stall: it waits out the stall with
the terminal, and then types to a terminal that answers.

## Design Decisions

### LEXTER-DRAFT-frame-pacing-log-D1 — A run reports what it drew while output arrived

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D2 — Two windows of 100 by 75 cells, side by side, in one loop

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D3 — In a pair, the typist types from a thread of its own, on a schedule

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D4 — The plan's runs are one set, run the same way for every phase

**Status:** Proposed

**Context:** Each phase is measured before and after
(LEXTER-DRAFT-frame-pacing-D4). The matrix of the measurement takes about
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
  LEXTER-DRAFT-frame-pacing-log-D1); `tools/bench-frames.lisp:run-pair@d7a3b5e`
  and the mode `pair`, with `--second` for the second window's workload
  (LEXTER-DRAFT-frame-pacing-log-D2); a feeder of the kind `:typist`, whose
  thread, `tools/bench-frames.lisp:%typist@d7a3b5e`, types on a schedule, and
  `tools/bench-frames.lisp:latencies@d7a3b5e` letting characters share a tick
  (LEXTER-DRAFT-frame-pacing-log-D3); and
  `tools/bench-frames.lisp:run-pacing@d7a3b5e`, the option `--pacing`
  (LEXTER-DRAFT-frame-pacing-log-D4). A window may be placed off the work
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
the panel quit (LEXTER-DRAFT-frame-costs-log-D16); and on llvmpipe under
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

- **Phase 1, budgets and due frames** (LEXTER-DRAFT-frame-pacing-D1,
  LEXTER-DRAFT-frame-pacing-D2), with LEXTER-DRAFT-frame-pacing-O3 and
  LEXTER-DRAFT-frame-pacing-O4 answered. Done in Phase 1 (the update below).
- **Code references** to the code this phase adds, pinned to the commit that
  holds it. Done: they are pinned to `d7a3b5e`.

## Update 2026-11-28 — Phase 1: budgets and due frames

This update records Phase 1: a compositor reads output within a budget, the
panes in turn, and draws a frame only when one is due
(LEXTER-DRAFT-frame-pacing-D1, LEXTER-DRAFT-frame-pacing-D2), with the
answers of LEXTER-DRAFT-frame-pacing-O3 and LEXTER-DRAFT-frame-pacing-O4.
Its first measurement found the tool's latency wrong for paced frames, and
streams parsing at 76% of their rate on the NVIDIA driver and 10% on
llvmpipe; the tool was corrected, the steward set a share of drawing while
output waits, and Phase 1 was measured again.

### Problem

A tick read every pane's output until none was waiting, and drew a frame
whenever something had changed (Problem of LEXTER-DRAFT-frame-pacing). The
baseline drew 0.1 frames a second while a stream arrived, stalled a second
window for 10 seconds, and drew 310 to 332 frames a second of typing with
the swap interval at 0.

### Design Decisions

The steward settled LEXTER-DRAFT-frame-pacing-log-D6 when the first
measurement raised it; the rest were made while building and measuring.

### LEXTER-DRAFT-frame-pacing-log-D5 — A pane's reading takes limits, and says whether more may be waiting

**Status:** Proposed

**Context:** `pane-process-output` read until no output was waiting, and
returned whether it had processed any. The budget, and the panes' taking
turns, need it to stop sooner, and the compositor to know whether it
stopped with output left (LEXTER-DRAFT-frame-pacing-D1).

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

### LEXTER-DRAFT-frame-pacing-log-D6 — While output waits, frames take a tenth of a window's time at most

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D7 — A tick reads for a refresh interval at most

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D8 — A write's latency runs to the first frame drawn after the tick that read it

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D9 — The display's rate is read when the window is made

**Status:** Proposed

**Context:** LEXTER-DRAFT-frame-pacing-O4 takes the primary monitor's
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
  LEXTER-DRAFT-frame-pacing-log-D5).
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
  as LEXTER-DRAFT-frame-pacing-log-D8 measures.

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

The plan's set (LEXTER-DRAFT-frame-pacing-log-D4) on the three settings,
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

For the gate of LEXTER-DRAFT-frame-pacing-O1: with one window, paced frames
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

- **The gate:** LEXTER-DRAFT-frame-pacing-O1, settled from these
  measurements. Measured further, with the swap interval set for each window
  of a pair (the update below).
- **Phase 2, idle waiting** (LEXTER-DRAFT-frame-pacing-D3), with
  LEXTER-DRAFT-frame-pacing-O2 and LEXTER-DRAFT-frame-pacing-O5 settled;
  and Goal 1's last tenth of throughput, which the dispatcher's sleep takes.
- **Code references** to the code this phase adds, pinned to the commit that
  holds it. Done: they are pinned to `788dc5d`.

## Update 2026-11-28 — The gate: one window with vertical sync

This update records a measurement for the gate of
LEXTER-DRAFT-frame-pacing-O1, at the steward's direction: two windows in one
loop, each with a swap interval of its own, to see whether the driver's wait
for vertical blank on one window alone keeps both windows at the refresh
rate, as both windows at 0 do, while sparing the other window's swap. Phase
1's code is as the update above leaves it.

### Design Decisions

### LEXTER-DRAFT-frame-pacing-log-D10 — A pair's windows may each have a swap interval of their own

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D11 — Tearing is judged by eye, by a bar that moves steadily

**Status:** Proposed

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
  (LEXTER-DRAFT-frame-pacing-log-D11).
- **LEXTER-DRAFT-frame-pacing-O1,** the steward's to settle. Done: settled
  on 2026-11-28, a setting, `sync-to-monitor`, by default the swap interval
  0 where a desktop compositor runs and 1 where none does, built in Phase 3.

## Update 2026-11-28 — Phase 3: the swap

This update records Phase 3, built before Phase 2 at the steward's
direction: each window's swap interval follows a setting of the profile,
`sync-to-monitor`, as LEXTER-DRAFT-frame-pacing-O1's Resolution settles it,
0 where a desktop compositor runs and 1 where none does. Phase 1's code is
as the updates above leave it.

### Problem

The swap interval was the driver's, which waits for vertical blank on the
NVIDIA driver, compositor or none. Two busy windows in one loop then shared
the refresh, 30 frames a second each, where at 0 they drew 55 each
(LEXTER-DRAFT-frame-pacing-log-D10); and at 0 without a compositor, frames
tear (LEXTER-DRAFT-frame-pacing-log-D11).

### Design Decisions

### LEXTER-DRAFT-frame-pacing-log-D12 — The swap interval is applied before a frame, and the compositor asked again every two seconds

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D13 — A compositor is found by the owner of `_NET_WM_CM_S<screen>`, and assumed off X11

**Status:** Proposed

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

### LEXTER-DRAFT-frame-pacing-log-D14 — The tool's swap sets Lexter's setting, and its runs record the interval applied

**Status:** Proposed

**Context:** The tool set the swap interval itself, after Lexter made the
window, and named the driver's interval `:driver`
(LEXTER-DRAFT-frame-pacing-log-D4). Lexter now applies an interval before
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

- **`src/gui.lisp`:** `desktop-compositing-p`, exported from `lexter/gui`
  (LEXTER-DRAFT-frame-pacing-log-D13).
- **`src/panes/profile.lisp`:** the setting `sync-to-monitor`, `:auto`, T,
  or NIL, by default `:auto`.
- **`src/panes/compositor.lisp`:** the compositor's `swap-interval`,
  `compositing`, and `compositing-checked`; `+compositing-check-ns+`,
  `swap-interval-for`, `%compositing-p`, `compositor-wanted-swap-interval`,
  and `%apply-swap-interval`, called in `gui-tick` before a frame is drawn
  and in `gui-initialize` when the window is made
  (LEXTER-DRAFT-frame-pacing-log-D12).
- **`src/packages.lisp`**, **`src/panes/packages.lisp`:** the exports, with
  the setting's readers and writers and `compositor-swap-interval`.
- **`tools/bench-frames.lisp`:** `set-swap-interval` through the setting,
  `--swap auto`, and the record's `:swap-interval`
  (LEXTER-DRAFT-frame-pacing-log-D14).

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

The plan's set (LEXTER-DRAFT-frame-pacing-log-D4) on the three settings,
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
  same interval (LEXTER-DRAFT-frame-pacing-log-D10), is one run's.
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

- **Phase 2, idle waiting** (LEXTER-DRAFT-frame-pacing-D3), with the
  watcher thread of LEXTER-DRAFT-frame-pacing-O2's Resolution and Origin's
  mailbox waking the dispatcher, by LEXTER-DRAFT-frame-pacing-O5's, made in
  Origin's code by its steward; and Goal 1's last tenth of throughput.
- **Vertical sync on one window,** a further value of `sync-to-monitor`,
  should a system without a compositor need it; the pair mode's `--swap
  A/B` measures it.
- **Code references** to the code this phase adds, pinned to the commit that
  holds it.

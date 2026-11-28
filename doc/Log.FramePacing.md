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
  session:     "Frame pacing, Phase 0: the tool and the baseline (2026-11-28)"
relates-to:
  - LEXTER-DRAFT-frame-pacing
  - LEXTER-DRAFT-frame-costs-log
  - LEXTER-0034
decisions:
  - LEXTER-DRAFT-frame-pacing-log-D1
  - LEXTER-DRAFT-frame-pacing-log-D2
  - LEXTER-DRAFT-frame-pacing-log-D3
  - LEXTER-DRAFT-frame-pacing-log-D4
---

# Frame Pacing and Idle Waiting: Development Log

This document chronicles the plan of frame pacing and idle waiting
([LEXTER-DRAFT-frame-pacing](Plan.FramePacing.md)), phase by phase, as its
roadmap lays them out:

0. **The baseline and the tool.**
1. **Budgets and due frames.**
2. **Idle waiting.**
3. **The swap,** as the plan's LEXTER-DRAFT-frame-pacing-O1 is answered.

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
  (`output-span`, LEXTER-DRAFT-frame-pacing-log-D1); `run-pair` and the mode
  `pair`, with `--second` for the second window's workload
  (LEXTER-DRAFT-frame-pacing-log-D2); a feeder of the kind `:typist`, whose
  thread types on a schedule, and `latencies` letting characters share a
  tick (LEXTER-DRAFT-frame-pacing-log-D3); and `run-pacing`, the option
  `--pacing` (LEXTER-DRAFT-frame-pacing-log-D4). A window may be placed off
  the work area's corner, and every pipe and marker file has a number of its
  own, so that the two terminals of a pair do not share one.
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
  LEXTER-DRAFT-frame-pacing-O4 answered.
- **Code references** to the code this phase adds, pinned to the commit that
  holds it.

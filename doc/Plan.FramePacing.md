---
id:            LEXTER-DRAFT-frame-pacing
title:         "Frame Pacing and Idle Waiting: Development Plan"
genre:         Plan
scope:         project
project:       Lexter
language:      en
status:        Draft
provenance:
  assistant:   opencode
  session:     "Frame pacing and idle waiting, after the frame-cost measurement and the compositor's repairs (2026-11-27)"
relates-to:
  - LEXTER-0034
  - LEXTER-DRAFT-frame-costs-log
  - LEXTER-0036
  - LEXTER-0005
  - LEXTER-0028
decisions:
  - LEXTER-DRAFT-frame-pacing-D1
  - LEXTER-DRAFT-frame-pacing-D2
  - LEXTER-DRAFT-frame-pacing-D3
  - LEXTER-DRAFT-frame-pacing-D4
  - LEXTER-DRAFT-frame-pacing-D5
open-questions:
  - LEXTER-DRAFT-frame-pacing-O1
  - LEXTER-DRAFT-frame-pacing-O2
  - LEXTER-DRAFT-frame-pacing-O3
  - LEXTER-DRAFT-frame-pacing-O4
  - LEXTER-DRAFT-frame-pacing-O5
cites:
  - title:    "Alacritty source"
    locator:  "github.com/alacritty/alacritty, alacritty_terminal/src/event_loop.rs: the PTY reader thread, which parses under the terminal's lock at most MAX_LOCKED_READ, 65,535 bytes, at a time, and sends a Wakeup event to redraw"
    external: true
  - title:    "kitty.conf"
    locator:  "sw.kovidgoyal.net/kitty/conf, Performance tuning: repaint_delay (10 ms), input_delay (3 ms, ignored for less than 1 KB pending), and sync_to_monitor"
    external: true
  - title:    "foot.ini(5)"
    locator:  "codeberg.org/dnkl/foot, doc/foot.ini.5.scd, section tweak: delayed-render-lower and delayed-render-upper, a frame delayed while output keeps arriving, within an upper bound under 16 ms; and Application Synchronized Updates"
    external: true
  - title:    "GLFW input guide"
    locator:  "glfw.org/docs/latest/input_guide.html, Event processing: glfwWaitEventsTimeout, and glfwPostEmptyEvent, which may be called from any thread"
    external: true
---

# Frame Pacing and Idle Waiting: Development Plan

This plan takes up what the frame-cost evaluation
([LEXTER-0034](Eval.FrameCosts.md)) recommends doing first: pacing frames
and waiting while idle, which bear on every driver, where partial redraw
would save under a millisecond a frame on the GPU Lexter is used with. Its
measurements, recorded in the Log of the measurement
([LEXTER-DRAFT-frame-costs-log](Log.FrameCosts.md)), are this plan's
problem and its yardstick: the same tool, `tools/bench-frames.lisp`, measures
each phase before and after.

## Problem

The dispatcher's loop serves every window from one thread: it polls GLFW's
events, ticks every object, and sleeps a millisecond
(`src/gui.lisp:run-gui-loop@94ab8a8`); Origin's dispatcher does the same
(`src/origin-gui.lisp:run-main-loop@94ab8a8`). A compositor's tick reads
every pane's output, flushes the panes into the grid, and draws a frame when
something changed, ending in the buffer swap
(`src/panes/compositor.lisp:gui-tick@94ab8a8`). The measurement found four
faults in this shape, on every driver (LEXTER-0034, Results):

- **A stream is drawn in no frame.** A terminal pane reads while bytes are
  waiting (`src/panes/vt-pane.lisp:pane-process-output@94ab8a8`), so a
  program that writes faster than Lexter parses, as `cat` of a large file
  does, holds the tick until it stops: 20 MB took 5 to 13 seconds, drawn in
  2 or 3 frames, while no key, resize, or other window was served.
- **The swap's wait holds the loop.** With the swap interval the driver
  chooses, which waits for vertical blank, each frame spends 13.3 ms of its
  16.7 in the swap, in the one loop that serves every window, reading no
  output; typing's latency is 15.6 ms, where with the interval at 0 it is
  2.3 ms. Several windows, each waiting in its own swap, would divide the
  refresh rate among them.
- **Frames are drawn that are never seen.** With the swap interval at 0,
  typing draws 300 to 330 frames a second, and full screens up to 209, on a
  display of 60 Hz.
- **Idle is not idle.** The loop wakes about 930 times a second whatever
  happens, 2% of a CPU on the NVIDIA driver and 30% on llvmpipe, to find, as
  a rule, nothing to do.

A telnet pane is a terminal pane, and reads the same way. A TN3270 pane
polls its client once a tick, in its method of `pane-process-output`
(`src/tn3270-pane/tn3270-pane.lisp@94ab8a8`).

## Goals

Each is measured with `tools/bench-frames.lisp` on the evaluation's
workloads, at the large size, on the NVIDIA driver with the desktop's
compositor on and off, and on llvmpipe, as the Log of the measurement
measured them.

1. **Streams are drawn as they arrive.** W4 and W5 draw frames at the
   display's refresh rate, or as near it as drawing allows, while their
   text scrolls, and parse at no less than 90% of the rates measured
   (1.54 MB/s for W4 and 2.81 MB/s for W5 at the large size).
2. **No frame is drawn that cannot be seen.** No workload draws more frames
   a second than the display refreshes.
3. **Typing is no slower, and the loop is not held.** W3's latency, at its
   median, is no more than the 15.6 ms measured with the driver's swap
   interval, and output is read while a frame waits for vertical blank.
4. **Idle is idle.** With the cursor at rest and nothing arriving, the
   dispatcher wakes no more often than a blinking clock needs: at most a few
   times a second, rather than 930; and a blinking cursor or blinking text
   wakes it twice a second.
5. **Both dispatchers, and several windows.** The goals hold under
   `run-gui-loop` and under Origin's dispatcher, and for two windows served
   by one loop.
6. **Nothing drawn changes.** Every fixture matches, on the GPU and the CPU
   renderer, as now.

## Settled Decisions

### LEXTER-DRAFT-frame-pacing-D1 — A pane reads output within a budget, not until none is waiting

**Status:** Accepted

**Context:** A terminal pane's `pane-process-output` loops while its
backend has bytes, so the tick's length is the output's, unbounded. A frame
can be drawn only between ticks' reading.

**Decision:** A pane reads and parses output until none is waiting or a
budget is spent, and leaves the rest for the next tick. The budget is given
by the compositor for each tick, as the time left until its next frame is
due (LEXTER-DRAFT-frame-pacing-D2), at least a minimum that keeps parsing
moving, and is checked after each read, so that a read of a buffer, 4 KB,
is the most it overruns. Bytes read count against the budget by the clock,
not by their number, since the same bytes cost more in a wider window (the
Log of the measurement, Streams). The panes of a workspace share the
budget, each in turn, so that one busy pane does not starve another.

**Alternatives:**
- A budget of bytes for each tick, as alacritty bounds what it parses under
  its terminal's lock. Not chosen as the measure: Lexter's rate of parsing
  varies by more than half with the window's width and the output's
  colours, so a number of bytes is a time only for one size.
- The read loop kept, and frames drawn from within it. Rejected: a frame
  needs the flush and the overlay list, which the tick does after reading;
  drawing from inside a pane's reading would turn the tick inside out.

### LEXTER-DRAFT-frame-pacing-D2 — A frame is drawn when it is due, at most once a refresh

**Status:** Accepted

**Context:** A compositor draws a frame at every tick that finds something
changed, as often as the loop runs: never while a stream holds the tick,
and hundreds of times a second when the swap does not wait.

**Decision:** Each compositor keeps the time of its last frame, and draws a
frame only when something changed and a frame is due: when a refresh
interval has passed since the last. Until then, its ticks read output
(LEXTER-DRAFT-frame-pacing-D1) and keep their changes; the frame then draws
them all. A change after an idle spell, such as a key's echo, finds a frame
already due, and is drawn at once. The refresh interval is the display's
(LEXTER-DRAFT-frame-pacing-O4).

**Alternatives:**
- Frames paced only by the swap's wait for vertical blank. Rejected: the
  wait holds the loop (LEXTER-DRAFT-frame-pacing-O1), and with the swap
  interval at 0, or where a driver does not wait, nothing paces them.
- A delay after each change before drawing, as kitty's `repaint_delay` and
  foot's `delayed-render-lower` give. Not chosen as the rule: a delay after
  each change adds to every echo's latency; due frames add nothing to the
  first change after an idle spell. A short delay may still serve a
  full-screen program's update that arrives in several writes
  (LEXTER-DRAFT-frame-pacing-O3).

### LEXTER-DRAFT-frame-pacing-D3 — The dispatchers wait for the earliest time an object needs a tick

**Status:** Accepted

**Context:** Both dispatchers sleep a millisecond between rounds, whatever
their objects need. A compositor knows when it next needs a tick: at once,
while output is waiting or a frame is due with changes; at its next blink
(LEXTER-D158, LEXTER-D94); or never, until something happens.

**Decision:** The GUI protocol gains a generic function,
`gui-next-deadline`, giving the time until an object next needs a tick:
zero for at once, a number of seconds, or none. Its default method gives
zero, so that an object that does not say keeps the loop running as now.
One function of `lexter/gui`, `wait-for-work`, waits with
`glfwWaitEventsTimeout` until the earliest deadline of the objects it is
given, or an event; `run-gui-loop` and Origin's dispatcher both call it in
place of their sleep. What wakes the wait when output arrives, or when
Origin sends its dispatcher a command, is
LEXTER-DRAFT-frame-pacing-O2 and LEXTER-DRAFT-frame-pacing-O5.

**Alternatives:**
- Each dispatcher computing its own wait. Rejected: the two would drift,
  and a third host would write it again.
- A longer fixed sleep. Rejected: it adds its length to every echo's
  latency, and still wakes for nothing.

### LEXTER-DRAFT-frame-pacing-D4 — Each phase is measured before and after, with the tool of the measurement

**Status:** Accepted

**Context:** The faults were found, and the goals are stated, in the
measurements of `tools/bench-frames.lisp`. The suite runs without a
display, and cannot see vertical blank, the swap, or idle wake-ups.

**Decision:** Each phase is measured with `tools/bench-frames.lisp` before
and after, at the large size, on the settings of the Log of the
measurement, and its Log records the change against the goals. The tool
gains what the goals need and it does not yet measure: the frames drawn
while a stream arrives, against the refresh rate (Goal 1), and a mode of
two windows in one loop (Goal 5). The pure parts, the budget's arithmetic,
the frame's due time, and the deadlines, are tested in the suite with a
clock the tests give.

**Alternatives:**
- The suite alone. Rejected: what the plan changes is timing on a display.

### LEXTER-DRAFT-frame-pacing-D5 — Pacing changes when frames are drawn, never what they draw

**Status:** Accepted

**Context:** The fixtures check what a frame draws, by its cell and pixel
checksums (LEXTER-D108, LEXTER-D112), and partial redraw is deferred
(LEXTER-0034, Synthesis).

**Decision:** Every frame is drawn whole, as now; the plan changes only
which ticks draw and how long a tick reads. Partial redraw stays deferred,
and the damage it would draw by stays recorded (LEXTER-D113, LEXTER-D145).

**Alternatives:**
- Partial redraw built with pacing, since both touch the frame's schedule.
  Rejected: the evaluation found it saves under a millisecond on the GPU
  Lexter is used with.

## The Tick, Paced

A compositor's tick, once the plan is built:

1. Read output, every pane in turn, within the budget: the time until the
   next frame is due, or a minimum (LEXTER-DRAFT-frame-pacing-D1).
2. Apply a pending resize.
3. If a frame is due and something changed (output, a resize, a blink, the
   overlay list), flush, build the overlay list, draw, and swap
   (LEXTER-DRAFT-frame-pacing-D2); the swap as LEXTER-DRAFT-frame-pacing-O1
   settles.
4. Report the next deadline (LEXTER-DRAFT-frame-pacing-D3): now, if output
   is still waiting or a changed frame is due; else the frame's due time if
   something changed; else the next blink; else none.

The dispatcher polls events, ticks every object, and waits until the
earliest deadline, or an event, or output arriving.

## Scope and Non-Goals

- **In scope:** the reading of output in terminal, telnet, and TN3270 panes;
  the frame's schedule in the compositor; the dispatchers' waiting, in
  `lexter/gui` and in Lexter's bridge to Origin; the swap interval; the
  benchmark tool's new measurements.
- **Not in scope:** partial redraw (LEXTER-0034, Synthesis); the speed of
  parsing itself, 1.5 to 4 MB a second, which a profile of the VT handler
  would take up as work of its own; DEC's synchronized updates, mode 2026,
  which tell a terminal when a program's update is whole, and which foot
  and alacritty honour: a later step, once frames are drawn mid-stream at
  all (LEXTER-DRAFT-frame-pacing-O3).

## Tensions and Risks

- **Throughput and frames.** Every frame drawn while a stream arrives costs
  the stream the frame's time: at the large size a full screen's flush is
  3.6 ms of the CPU's time. At 60 frames a second that is a fifth of the
  CPU; Goal 1 allows a tenth of the throughput. If the flush cannot share,
  the frame rate while streaming may have to fall below the refresh rate.
- **Partial updates seen.** A full-screen program that updates the screen in
  several writes may now be drawn between them, a frame of half an update;
  the stream today is drawn only when it stops. A budget that reads to the
  end of what is waiting, and a short delay for small writes, soften it;
  synchronized updates are the cure (Scope and Non-Goals).
- **Tearing.** Frames drawn with the swap interval at 0 tear where no
  desktop compositor presents them (LEXTER-DRAFT-frame-pacing-O1).
- **Threads.** A thread that parses output, or waits for it, meets state
  that only the main thread has touched: the screen model, read by the
  flush; and the VT handler's callback, which sets the window's title
  through GLFW (`src/panes/vt-pane.lisp:make-vt-pane-callback@94ab8a8`),
  which GLFW allows only on the main thread.
- **Origin.** Origin's dispatcher is Lexter's code, in its bridge, but its
  mailbox is Origin's; waking it may need a change in Origin's repository
  (LEXTER-DRAFT-frame-pacing-O5).

## Open Questions

### LEXTER-DRAFT-frame-pacing-O1 — How is the swap's wait kept out of the loop?

With the swap interval at 1, the swap waits for vertical blank, 13.3 ms of
each frame, holding the loop. Three ways, each measurable after Phase 1:

- **The swap interval at 0, frames timed by the refresh interval**
  (LEXTER-DRAFT-frame-pacing-D2). The swap never waits, and the loop reads
  output between frames. Simplest; frames tear where no desktop compositor
  presents them. kitty offers both, as `sync_to_monitor`; Lexter could make
  it a setting of the compositor's profile.
- **Output parsed in a thread of each pane's own,** as alacritty parses in
  its PTY thread, under a lock on the terminal, and the main thread draws at
  vertical blank. The stream is parsed during the swap's wait, without
  tearing; the screen model needs a lock, the flush takes it, and the title
  callback must be handed to the main thread.
- **The swap in a thread of its own,** with the context made current there.
  The loop is free; but every GL call of the window moves with it, and each
  window needs its own.

The first may suffice where a desktop compositor runs, which is the common
case; the second is the one that holds without one.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction,
from the measurements of Phase 1 and the gate
([LEXTER-DRAFT-frame-pacing-log](Log.FramePacing.md)): no parsing threads,
and no swap in a thread of its own. Paced frames already keep the swap's
wait out of the loop for one window, whatever the swap interval, and no
measured goal needs threads. Each window's swap interval follows a setting
of the profile, `sync-to-monitor`, `:auto` by default: 0 where a desktop
compositor runs, which presents frames whole, so that every window draws at
the refresh rate; and 1 where none runs, since frames at 0 tear there, at
the cost of several busy windows sharing the refresh. On X11 a compositor is
known by the owner of the selection `_NET_WM_CM_S0`. The setting may also
force the swap interval to 1 or to 0.

### LEXTER-DRAFT-frame-pacing-O2 — How does output arriving wake a waiting dispatcher?

GLFW's wait ends on a window's event, its timeout, or `glfwPostEmptyEvent`
from any thread; it cannot wait on a PTY's or a socket's descriptor. Ways:

- **A watcher thread for each backend,** waiting on its descriptor with
  `poll`, which posts an empty event when bytes arrive, and waits again
  only once the main thread has read them, so that it does not post for the
  same bytes twice. Portable across GLFW's platforms; one thread for each
  pane.
- **The dispatcher waiting on the descriptors itself,** with the X
  connection's descriptor among them, from `glfwGetX11Display`. One wait, no
  threads; tied to X11, and Wayland's would differ.
- **A short timeout,** a few milliseconds, as a fallback. Simple; wakes
  hundreds of times a second at idle, which Goal 4 rules out.

If LEXTER-DRAFT-frame-pacing-O1 is answered with parsing threads, the
parsing thread wakes the dispatcher itself, and this question goes with it.
It was not (LEXTER-DRAFT-frame-pacing-O1, Resolution), so the question
stands for Phase 2.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
one watcher thread for the whole image, not one for each backend, nor a
wait on descriptors for each platform, whose display connections and event
queues differ too much to wait on alike (X11's queue read ahead of its
descriptor, Wayland's protocol of reading, and Cocoa's run loop, which has
no descriptor). The thread waits with `poll` on every pane's descriptor,
and on a pipe of its own by which the set of descriptors changes; when one
is readable it posts GLFW an empty event, and watches that descriptor no
more until the main thread has read it and asks for it again. It touches no
state of Lexter's but its set of descriptors, and GLFW keeps its own waiting
on every platform.

### LEXTER-DRAFT-frame-pacing-O3 — How large is the budget, and is a small write drawn at once?

The budget runs to the next frame's due time
(LEXTER-DRAFT-frame-pacing-D1), with a minimum: how small may it be, and
does a tick that is already late read at all? And does a small write, such
as an echo, wait for anything? kitty processes less than a kilobyte
pending at once, at most once a delay; foot delays a frame by up to half a
millisecond while output keeps arriving, at most 8.3 ms by its defaults,
to avoid drawing half an update.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
the budget runs until the next frame is due, and is at least 2 ms, so that a
tick already late still reads; when less than a kilobyte is waiting, as an
echo, it is read at once, without delay; and no delay of the frame, as
foot's, is made in Phase 1, until W6 has been measured for half-drawn
updates.

### LEXTER-DRAFT-frame-pacing-O4 — Which refresh interval does a compositor keep?

The display's refresh rate comes from the monitor's video mode, which GLFW
gives for a monitor, not for a window; a window may span two monitors of
different rates, and a virtual X server reports 0 (the Log of the
measurement, LEXTER-DRAFT-frame-costs-log-D19). A setting of the profile
may also want to cap it, for a device of little power.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
the refresh rate of the primary monitor's video mode; 60 Hz where it
reports none, as a virtual X server does; and a setting of the profile,
`frame-rate`, that may lower it but never raise it.

### LEXTER-DRAFT-frame-pacing-O5 — How does Origin's dispatcher wake for a command?

Origin's dispatcher drains a mailbox of commands, such as starting a
terminal, at each round (`src/origin-gui.lisp:run-main-loop@94ab8a8`). A
dispatcher that waits must be woken when a command is sent: by the mailbox
posting an empty event, which is Origin's code, or by Lexter's bridge
wrapping what it sends. ORIGIN's repository would decide the first.

**Resolution:** 2026-11-28 — accepted, recorded at the steward's direction:
Origin's mailbox wakes the dispatcher, posting GLFW an empty event when a
command is sent; the change is made in Origin's code, by its steward.

## Prior Art

- **Alacritty** reads and parses the PTY in a thread of its own, taking the
  terminal's lock for at most 65,535 bytes at a time so that the renderer is
  not held, and tells the main thread to redraw with a wakeup event
  (*Alacritty source*).
- **kitty** repaints at most once every 10 ms by default, processes the
  program's output after a delay of 3 ms, except less than a kilobyte
  pending, which it takes at once, and offers drawing synchronized to the
  monitor or not (*kitty.conf*).
- **foot** delays a frame while a program keeps writing, by a lower bound
  for each write and an upper bound in all, both under 16 ms, to avoid
  drawing half an update, and honours synchronized updates, which make the
  delay unneeded (*foot.ini(5)*).
- **GLFW** waits for events with a timeout, and is woken from any thread by
  an empty event (*GLFW input guide*).

## Roadmap

1. **Phase 0: the baseline and the tool.** The tool measures the frames
   drawn while a stream arrives, and two windows in one loop
   (LEXTER-DRAFT-frame-pacing-D4); the baseline is measured at the
   revision the plan starts from, where the Log of the measurement's runs do
   not already give it. A Log records the phase.
2. **Phase 1: budgets and due frames,** in the one thread
   (LEXTER-DRAFT-frame-pacing-D1, LEXTER-DRAFT-frame-pacing-D2), for
   terminal, telnet, and TN3270 panes, with the swap interval at 0 and at
   the driver's, both measured; LEXTER-DRAFT-frame-pacing-O3 and
   LEXTER-DRAFT-frame-pacing-O4 settled first. A Log records the phase.
3. **Gate.** LEXTER-DRAFT-frame-pacing-O1 settled from Phase 1's
   measurements.
4. **Phase 2: idle waiting** (LEXTER-DRAFT-frame-pacing-D3), in both
   dispatchers, with LEXTER-DRAFT-frame-pacing-O2 and
   LEXTER-DRAFT-frame-pacing-O5 settled, the second with Origin's steward.
   A Log records the phase.
5. **Phase 3: the swap,** as LEXTER-DRAFT-frame-pacing-O1 is answered: the
   setting `sync-to-monitor`, the swap interval chosen by whether a desktop
   compositor runs. A Log records the phase, with the goals measured in
   full.

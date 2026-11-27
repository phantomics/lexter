---
id:            LEXTER-0036
title:         "Compositor Repairs: Development Log"
genre:         Log
scope:         component
project:       Lexter
component:     panes
language:      en
status:        Implemented
authors:
  - Andrew Sengul
approved-by:   Andrew Sengul
reviewed:      2026-11-27
provenance:
  assistant:   opencode
  session:     "Repairs of two faults the frame-cost measurement found: the compositor never collected, and a resize lost (2026-11-27)"
relates-to:
  - LEXTER-DRAFT-frame-costs-log
  - LEXTER-0034
  - LEXTER-0005
decisions:
  - LEXTER-D230
  - LEXTER-D231
---

# Compositor Repairs: Development Log

This document chronicles the repair of two faults of the compositor that
the frame-cost measurement found
([LEXTER-0034](Eval.FrameCosts.md), and its Log,
[LEXTER-DRAFT-frame-costs-log](Log.FrameCosts.md)): a compositor that is
never collected, and a resize that is lost. The third fault the measurement
found, a stream read whole in one tick, is left to a plan of its own, on
frame pacing and idle waiting.

## Problem

**The compositor never collected.** Each compositor's `gui-initialize`
defined its window's seven GLFW callbacks as closures over the compositor
(`src/panes/compositor.lisp:gui-initialize@b87b314`). They are alien
callbacks, which SBCL keeps for the life of the image, in
`sb-alien::*alien-callback-trampolines*`, and with them everything they
close over: so no compositor made in an image was ever collected, nor its
atlas, its grid, its workspaces, and its panes, about 21 MB for each
terminal of Unifont. The benchmark tool, making a terminal for each run,
exhausted SBCL's heap after 26 runs (LEXTER-DRAFT-frame-costs-log-D17); a
program that opens and closes terminals, as the Origin integration may,
grows the same way. The callbacks' closures were also the reason the Log of
the GUI lifecycle ([LEXTER-0005](Log.GUILifecycle.md), Outstanding Work)
left a registry of windows to be built.

**The resize lost.** The framebuffer's callback scheduled a resize when the
cells a new size holds differed from the cells the compositor had, not from
those of a resize already pending. A window resized twice before a tick,
shrunk and then restored, scheduled the shrinking, then found the restored
size equal to the size the compositor still had, and scheduled nothing: the
compositor took the shrunk size, in a window of the restored one. xfwm4
does this to a window that, with its title bar, does not fit the screen,
when the window is then restored without the title bar; the benchmark tool
found a window of 1920 by 1200 pixels holding 240 by 73 cells, not 75
(LEXTER-DRAFT-frame-costs-log-D10).

## Design Decisions

### LEXTER-D230 — The GLFW callbacks are defined once, and find their compositor by its window

**Status:** Implemented

**Context:** A GLFW callback must be a foreign function, which SBCL keeps
for the life of the image. Defined in `gui-initialize`, a callback is made
again for each compositor, closing over it. The callbacks receive the
window an event is for, which the closures ignored.

**Decision:** The seven callbacks, of keys, characters, mouse buttons, the
pointer's position, scrolling, the framebuffer's size, and the focus, are
defined once, by top-level forms, and find the compositor of the window
they are given in a table, `*window-compositors*`, keyed by the address of
the window's GLFW handle. `gui-initialize` registers its compositor under
its window and gives the window the callbacks; `gui-destroy` removes it
before destroying the window. An event for a window no compositor holds is
dropped. The framebuffer's callback sets the viewport only when its
compositor has a renderer.

**Alternatives:**
- GLFW's user pointer of each window, `glfwSetWindowUserPointer`, holding
  the compositor. Not chosen: a Lisp object, which the collector moves,
  cannot be the pointer itself, so the pointer would hold a key into a table
  of Lexter's own all the same.
- The closures kept, and the compositor emptied when it is destroyed, as
  the benchmark tool did to measure. Rejected: each compositor's shell, and
  its callbacks, would still be kept, and every holder of a reference to a
  pane would have to be found.

### LEXTER-D231 — A framebuffer's size is compared with the size the compositor will have

**Status:** Implemented

**Context:** A resize is applied at the compositor's next tick, so between
two ticks the size the compositor has is not the size it will have.

**Decision:** The callback's decision is a function of its own,
`note-framebuffer-size`, which needs no GL: it compares the cells a new
framebuffer holds with those of the resize pending, or, when none is, with
those the compositor has (`compositor-target-size`), and schedules a resize
when they differ. A resize applied to the size the compositor already has,
as when a window is shrunk and restored, only clears the resize pending,
so that the panes' backends are not told of a size they have.

**Alternatives:**
- Every framebuffer size scheduled, without comparing. Not chosen: a
  window resized within a cell would resize the grid and tell every pane's
  backend at each tick it moved.

## Implementation

- **`src/panes/compositor.lisp`:** the table of windows,
  `src/panes/compositor.lisp:register-compositor-window@94ab8a8`,
  `src/panes/compositor.lisp:unregister-compositor-window@94ab8a8`, and
  `src/panes/compositor.lisp:window-compositor@94ab8a8`; the callbacks
  `compositor-key-callback`, `compositor-char-callback`,
  `compositor-mouse-button-callback`, `compositor-cursor-pos-callback`,
  `compositor-scroll-callback`, `compositor-framebuffer-size-callback`, and
  `compositor-focus-callback`, defined by top-level forms of
  `src/panes/compositor.lisp@94ab8a8` and given to a window by
  `src/panes/compositor.lisp:%set-compositor-callbacks@94ab8a8`;
  `src/panes/compositor.lisp:gui-initialize@94ab8a8` registers its
  compositor and `src/panes/compositor.lisp:gui-destroy@94ab8a8` removes it;
  and `src/panes/compositor.lisp:compositor-target-size@94ab8a8` and
  `src/panes/compositor.lisp:note-framebuffer-size@94ab8a8`, with
  `src/panes/compositor.lisp:handle-compositor-resize@94ab8a8` doing nothing
  but clearing a resize to the size the compositor has. Loading the panes
  now reports one style warning where it reported three: the closures'
  declarations of the window they ignored are gone.
- **`tools/bench-frames.lisp`:** the tool's workarounds removed, the
  emptying of each run's compositor and the resize scheduled again by the
  placing of its window (LEXTER-DRAFT-frame-costs-log-D10,
  LEXTER-DRAFT-frame-costs-log-D17); each run still begins with a full
  collection.

### Tests

New suite `compositor`, in `tests/test-compositor.lisp`, 5 tests, with no GL
and no display: compositors without windows are registered under handles
made up for the test, and the callbacks called as GLFW calls them, through
their foreign pointers.
- a character typed in each of two windows reaching the focused pane of its
  own window's compositor alone;
- a compositor removed from the table no longer found, nor given events;
- every GLFW callback of the compositor defined by a top-level form;
- a window shrunk and restored before a tick ending at its restored size, in
  the compositor, its grid, and its pane;
- a window resized taking the cells it holds whole.

### Faults injected

- The old comparison, with the size the compositor has: the test of the
  window shrunk and restored fails.
- Every window's events given to the compositor last registered, as one
  closure for all would: the test of the compositor removed from the table
  fails.

## Verification

- **The suite.** `(lexter-tests:run-all-tests :skip-slow t)` runs 1080
  checks: 1074 pass and 6 fail. The failures are the reproduction tests of
  LEXTER-O25 and LEXTER-O34, as before.
- **The heap.** On the NVIDIA driver, with the benchmark tool's emptying of
  compositors removed, the heap after a full collection stays at 59 MB over
  four runs of W3 and two of W6, where before each run kept about 21 MB.
- **The resize on the display.** A window of 200 by 75 cells, 1600 by 1200
  pixels, which xfwm4 first fits to the screen with its title bar, ended at
  200 by 75 cells. With the old comparison put back it did too: the window
  manager's timing did not give both sizes between two ticks, so the display
  does not reproduce the fault on demand, and the test of the suite is its
  reproduction.
- **The fixtures.** `tools/check-fixtures.lisp` matches every fixture on the
  NVIDIA driver and on the pinned llvmpipe.
- **The other test systems.** `lexter/mouse-tests` passes, 32 checks;
  `lexter/origin-tests` gives its same 23 passes and 28 failures.

## Files

Table: Files added or changed by the repairs.

| File | Action | Description |
|---|---|---|
| `src/panes/compositor.lisp` | Modified | The table of windows, the callbacks defined once, and the framebuffer's size compared with the size pending |
| `tests/test-compositor.lisp` | **New** | Events routed by window, and resizes |
| `tests/helpers.lisp` | Modified | The suite `compositor` |
| `lexter.asd` | Modified | The new test file |
| `tools/bench-frames.lisp` | Modified | The workarounds removed |

## Outstanding Work

- **Code references** to the code the repairs add, pinned to the commit that
  holds them. Done: they are pinned to `94ab8a8`.
- **The Log of the GUI lifecycle,** LEXTER-0005, lists the registry of
  windows as outstanding; this repair builds it.

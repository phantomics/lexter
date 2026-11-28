;;;; tests/test-pacing.lisp — Frame pacing: output read within a budget, the
;;;; panes in turn, and frames drawn when they are due
;;;; (LEXTER-DRAFT-frame-pacing).
;;;;
;;;; Pure: panes with scripted backends, compositors without windows, and
;;;; times given by the tests; no GL, no display. The frames' timing on a
;;;; display, and its effect on throughput and latency, are measured by
;;;; tools/bench-frames.lisp (LEXTER-DRAFT-frame-pacing-D4).

(in-package #:lexter-tests)
(in-suite pacing)

(defun output-results (pane &rest keys)
  "The two values of PANE-PROCESS-OUTPUT on PANE with KEYS, as a list."
  (multiple-value-list (apply #'lexter/panes:pane-process-output pane keys)))

;;; ------------------------------------------------------------
;;; A pane's reading  (LEXTER-DRAFT-frame-pacing-D1)
;;; ------------------------------------------------------------

(def-test a-pane-reads-all-that-is-waiting-without-a-limit ()
  "A terminal pane given no limit reads until no output is waiting, and says
that none may be."
  (let ((pane (make-scripted-pane :reads 3)))
    (is (equal '(t nil) (output-results pane)))
    (is (= 9 (lexter/panes:pane-bytes-processed pane)))))

(def-test a-pane-reads-no-more-than-the-reads-it-is-given ()
  "LEXTER-DRAFT-frame-pacing-D1: a terminal pane given a number of reads makes
no more, and says that more output may be waiting."
  (let ((pane (make-scripted-pane :reads 3)))
    (is (equal '(t t) (output-results pane :reads 1)))
    (is (= 3 (lexter/panes:pane-bytes-processed pane)))
    (is (equal '(t t) (output-results pane :reads 1)))
    (is (equal '(t nil) (output-results pane :reads 2)))
    (is (= 9 (lexter/panes:pane-bytes-processed pane)))))

(def-test a-pane-past-its-deadline-still-reads-once ()
  "LEXTER-DRAFT-frame-pacing-D1: a terminal pane whose deadline has passed
reads once, so that output always moves, and says more may be waiting."
  (let ((pane (make-scripted-pane :reads 3)))
    (is (equal '(t t) (output-results pane :deadline 0)))
    (is (= 3 (lexter/panes:pane-bytes-processed pane)))))

(def-test a-pane-with-nothing-waiting-reads-nothing ()
  "A terminal pane with no output waiting processes none, and says none may
be waiting, whatever its limits."
  (let ((pane (make-scripted-pane :reads 0)))
    (is (equal '(nil nil) (output-results pane :reads 1 :deadline 0)))))

;;; ------------------------------------------------------------
;;; The compositor's reading
;;; ------------------------------------------------------------

(defun journaled-compositor (reads-a reads-b)
  "A compositor, not initialized, of one workspace holding two scripted
panes, A and B, giving READS-A and READS-B reads, and the journal of their
reads, a cons whose car lists the panes read, the latest first."
  (let* ((journal (list '()))
         (a (make-scripted-pane :reads reads-a :name :a :journal journal))
         (b (make-scripted-pane :reads reads-b :name :b :journal journal)))
    (values (make-test-compositor a b) journal)))

(def-test panes-share-the-budget-a-read-each-in-turn ()
  "LEXTER-DRAFT-frame-pacing-D1: the compositor reads its panes in turn, a
read of each, until none has more waiting, so that a busy pane does not hold
the others back."
  (multiple-value-bind (comp journal) (journaled-compositor 3 2)
    (is-true (lexter/panes::%read-output comp most-positive-fixnum))
    (is (equal '(:a :b :a :b :a) (reverse (car journal))))))

(def-test a-compositor-past-its-deadline-reads-each-pane-once ()
  "LEXTER-DRAFT-frame-pacing-D1: a compositor whose deadline has passed reads
each pane once, a round, and leaves the rest for its next tick."
  (multiple-value-bind (comp journal) (journaled-compositor 3 2)
    (lexter/panes::%read-output comp 0)
    (is (equal '(:a :b) (reverse (car journal))))
    (lexter/panes::%read-output comp 0)
    (is (equal '(:a :b :a :b) (reverse (car journal))))))

(def-test the-compositor-says-whether-output-is-still-waiting ()
  "A compositor that stops reading at its deadline with output still waiting
says so; one that reads all that is waiting says none is."
  (let ((comp (journaled-compositor 3 2)))
    (is (equal '(t t) (multiple-value-list (lexter/panes::%read-output comp 0))))
    (is (equal '(t nil) (multiple-value-list
                         (lexter/panes::%read-output comp most-positive-fixnum))))))

(def-test a-tick-reads-for-a-frame-interval-at-most ()
  "A tick reads for a frame interval at most, though its next frame is due
later, so that one window's stream does not hold the loop from the others."
  (let ((comp (make-test-compositor))
        (interval (round 1000000000 60)))
    (setf (lexter/panes::compositor-last-frame comp) 1000000000
          (lexter/panes::compositor-last-frame-cost comp) 10000000
          (lexter/panes::compositor-output-waiting comp) t)
    (is (= (+ 1000000000 interval)
           (lexter/panes::compositor-read-deadline comp 1000000000)))))

(def-test frames-are-spaced-by-their-cost-while-output-waits ()
  "While output is still waiting, a compositor's next frame is due no sooner
than the last frame's drawing time divided by the drawing share, a tenth by
default, so that a stream keeps nine tenths of its rate of parsing; a frame
cheaper than that, or no output waiting, leaves the refresh interval."
  (let ((comp (make-test-compositor))
        (interval (round 1000000000 60)))
    (setf (lexter/panes::compositor-last-frame comp) 1000000000
          (lexter/panes::compositor-last-frame-cost comp) 4500000
          (lexter/panes::compositor-output-waiting comp) t)
    (is (= (+ 1000000000 45000000) (lexter/panes::compositor-next-frame-ns comp)))
    (setf (lexter/panes:compositor-drawing-share comp) 1/2)
    (is (= (+ 1000000000 interval) (lexter/panes::compositor-next-frame-ns comp)))
    (setf (lexter/panes:compositor-drawing-share comp) 1/10
          (lexter/panes::compositor-output-waiting comp) nil)
    (is (= (+ 1000000000 interval) (lexter/panes::compositor-next-frame-ns comp)))))

(def-test a-tick-reads-until-the-next-frame-and-two-milliseconds-at-least ()
  "LEXTER-DRAFT-frame-pacing-O3: a tick reads output until the compositor's
next frame is due, and for 2 ms at least, so that a tick already late still
reads."
  (let ((comp (make-test-compositor))
        (interval (round 1000000000 60)))
    (setf (lexter/panes::compositor-last-frame comp) 1000000000)
    (is (= (+ 1000000000 interval)
           (lexter/panes::compositor-read-deadline comp 1000000000)))
    (is (= (+ 1020000000 2000000)
           (lexter/panes::compositor-read-deadline comp 1020000000)))))

;;; ------------------------------------------------------------
;;; Due frames  (LEXTER-DRAFT-frame-pacing-D2, LEXTER-DRAFT-frame-pacing-O4)
;;; ------------------------------------------------------------

(def-test the-frame-interval-is-the-display-s-or-a-lower-setting ()
  "LEXTER-DRAFT-frame-pacing-O4: frames are paced by the display's refresh
rate, 60 a second where it reports none; a frame-rate setting may lower the
rate but never raise it."
  (is (= (round 1000000000 144) (lexter/panes::frame-interval-ns 144 nil)))
  (is (= (round 1000000000 60) (lexter/panes::frame-interval-ns 0 nil)))
  (is (= (round 1000000000 30) (lexter/panes::frame-interval-ns 144 30)))
  (is (= (round 1000000000 60) (lexter/panes::frame-interval-ns 60 120))))

(def-test a-mode-s-refresh-rate-is-its-pixel-clock-over-its-pixels ()
  "LEXTER-0039: a video mode's refresh rate is its pixel clock over its total
pixels, not rounded to a whole number as GLFW gives it, so that a display at
59.95 Hz paces frames 16.68 ms apart, not 16.67; a double-scanned mode draws
each line twice, and an interlaced one half its lines a field; a mode with no
totals has no rate."
  (let ((rate (lexter/gui:mode-refresh-rate 154000000 2080 1235)))
    (is (< (abs (- rate 59.95017)) 1d-5))
    (is (= 16680519 (lexter/panes::frame-interval-ns rate nil))))
  (is (= 30 (lexter/gui:mode-refresh-rate 6000000 1000 100 #x20)))
  (is (= 120 (lexter/gui:mode-refresh-rate 6000000 1000 100 #x10)))
  (is (= 0 (lexter/gui:mode-refresh-rate 6000000 0 100))))

(def-test a-compositor-s-frame-rate-setting-paces-its-frames ()
  "LEXTER-DRAFT-frame-pacing-O4: the frame-rate setting of a compositor's
profile paces its frames."
  (let ((comp (make-test-compositor)))
    (setf (lexter/panes::compositor-monitor-refresh comp) 60
          (lexter/panes:compositor-frame-rate comp) 20)
    (is (= 50000000 (lexter/panes::compositor-frame-interval-ns comp)))))

(def-test a-frame-is-due-a-refresh-interval-after-the-last ()
  "LEXTER-DRAFT-frame-pacing-D2: a compositor's first frame is due at once,
and each later one a refresh interval after the last."
  (let ((comp (make-test-compositor))
        (interval (round 1000000000 60)))
    (is-true (lexter/panes::compositor-frame-due-p comp 0))
    (lexter/panes::%note-frame-drawn comp 1000000000)
    (is-false (lexter/panes::compositor-frame-due-p comp (+ 1000000000 (1- interval))))
    (is-true (lexter/panes::compositor-frame-due-p comp (+ 1000000000 interval)))))

(def-test a-change-before-a-frame-is-due-is-kept-until-one-is-drawn ()
  "LEXTER-DRAFT-frame-pacing-D2: a change found while no frame is due, as the
blink clock moving, is kept, and the next frame drawn shows it, and clears
it."
  (let ((comp (make-test-compositor)))
    (lexter/panes::%note-frame-drawn comp 1000000000)
    (lexter/panes::%note-frame-changes comp :changed t :clock-moved t)
    (lexter/panes::%note-frame-changes comp)
    (is-true (lexter/panes::compositor-frame-pending comp))
    (is-true (lexter/panes::compositor-clock-moved comp))
    (lexter/panes::%note-frame-drawn comp 1020000000)
    (is-false (lexter/panes::compositor-frame-pending comp))
    (is-false (lexter/panes::compositor-clock-moved comp))))

;;; ------------------------------------------------------------
;;; Vertical sync  (LEXTER-DRAFT-frame-pacing-O1)
;;; ------------------------------------------------------------

(def-test frames-wait-for-vertical-blank-where-no-compositor-presents-them ()
  "LEXTER-DRAFT-frame-pacing-O1: the setting sync-to-monitor gives a swap
interval of 1, waiting for vertical blank, when T; of 0 when NIL; and, when
:AUTO, 1 where no desktop compositor runs, since frames that do not wait
tear there, and 0 where one does."
  (is (= 1 (lexter/panes::swap-interval-for t nil)))
  (is (= 1 (lexter/panes::swap-interval-for t t)))
  (is (= 0 (lexter/panes::swap-interval-for nil nil)))
  (is (= 0 (lexter/panes::swap-interval-for nil t)))
  (is (= 1 (lexter/panes::swap-interval-for :auto nil)))
  (is (= 0 (lexter/panes::swap-interval-for :auto t))))

(def-test a-compositor-s-sync-setting-gives-its-swap-interval ()
  "LEXTER-DRAFT-frame-pacing-O1: a compositor's sync-to-monitor setting,
:AUTO by default, gives the swap interval it wants; :AUTO follows whether a
desktop compositor was found to run."
  (let ((comp (make-test-compositor)))
    (is (eq :auto (lexter/panes::%compositor-setting comp 'lexter/panes:sync-to-monitor)))
    (setf (lexter/panes::compositor-compositing comp) t
          (lexter/panes::compositor-compositing-checked comp) 1000000000)
    (is (= 0 (lexter/panes::compositor-wanted-swap-interval comp 1000000000)))
    (setf (lexter/panes:compositor-sync-to-monitor comp) t)
    (is (= 1 (lexter/panes::compositor-wanted-swap-interval comp 1000000000)))
    (setf (lexter/panes:compositor-sync-to-monitor comp) nil)
    (is (= 0 (lexter/panes::compositor-wanted-swap-interval comp 1000000000)))))

(def-test whether-a-compositor-runs-is-kept-for-two-seconds ()
  "LEXTER-DRAFT-frame-pacing-O1: whether a desktop compositor runs is asked
again only after two seconds, so that a frame does not ask the display
server, and a compositor switched on or off is followed within them."
  (let ((comp (make-test-compositor)))
    (setf (lexter/panes::compositor-compositing comp) nil
          (lexter/panes::compositor-compositing-checked comp) 1000000000)
    (is (= 1 (lexter/panes::compositor-wanted-swap-interval comp (+ 1000000000 1999999999))))
    (is (= 1000000000 (lexter/panes::compositor-compositing-checked comp)))))

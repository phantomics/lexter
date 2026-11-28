;;;; tests/test-waiting.lisp — Idle waiting: the descriptor watcher, the
;;;; time until a compositor next needs a tick, and the dispatcher's wait
;;;; (LEXTER-DRAFT-frame-pacing-D3, LEXTER-DRAFT-frame-pacing-O2).
;;;;
;;;; No GL and no display: the watcher's thread waits on pipes the tests
;;;; make, compositors have no windows, and times are given by the tests.
;;;; GLFW's wait itself, and the wake-ups a second it saves, are measured by
;;;; tools/bench-frames.lisp (LEXTER-DRAFT-frame-pacing-D4).

(in-package #:lexter-tests)
(in-suite pacing)

(defun watched-state (fd)
  "The descriptor watcher's state for FD, or NIL."
  (gethash fd lexter/gui::*watched*))

;;; ------------------------------------------------------------
;;; The set of descriptors  (LEXTER-DRAFT-frame-pacing-O2)
;;; ------------------------------------------------------------

(def-test a-descriptor-is-armed-once-until-it-fires ()
  "LEXTER-DRAFT-frame-pacing-O2: a descriptor watched is armed, and watching
it again while it is armed changes nothing; once it has fired, it can be
armed again."
  (with-clean-watcher ()
    (let ((fd (car (make-test-pipe))))
      (is-true (lexter/gui:watch-descriptor fd))
      (is-true (lexter/gui:descriptor-armed-p fd))
      (is-false (lexter/gui:watch-descriptor fd))
      (lexter/gui::%fired (list fd))
      (is-false (lexter/gui:descriptor-armed-p fd))
      (is-true (lexter/gui:watch-descriptor fd)))))

(def-test a-descriptor-unwatched-is-forgotten ()
  "LEXTER-DRAFT-frame-pacing-O2: a descriptor unwatched, as before it is
closed, is no longer known to the watcher."
  (with-clean-watcher ()
    (let ((fd (car (make-test-pipe))))
      (lexter/gui:watch-descriptor fd)
      (lexter/gui:unwatch-descriptor fd)
      (is-false (lexter/gui:descriptor-armed-p fd))
      (is (null (watched-state fd))))))

(def-test a-quiet-descriptor-waits-longer-each-time ()
  "LEXTER-DRAFT-frame-pacing-O2: a descriptor that fired and gave nothing is
watched again only after a delay, 1 ms the first time, doubling each time
after, and 1 s at most, so that a descriptor readable at its end cannot keep
the dispatcher from waiting."
  (is (= 1000000 (lexter/gui::next-quiet-delay 0)))
  (is (= 2000000 (lexter/gui::next-quiet-delay 1000000)))
  (is (= 1000000000 (lexter/gui::next-quiet-delay 800000000)))
  (is (= 1000000000 (lexter/gui::next-quiet-delay 1000000000))))

(def-test a-quiet-descriptor-is-watched-after-its-delay ()
  "LEXTER-DRAFT-frame-pacing-O2: a descriptor armed quietly after firing is
left out of the watcher's poll until its delay has passed, and the poll waits
no longer than until then; armed after it gave output, it is watched at once
and its delay starts again. A descriptor armed for the first time is watched
at once, quiet or not."
  (with-clean-watcher ()
    (let ((fd (car (make-test-pipe)))
          (other (car (make-test-pipe))))
      (lexter/gui:watch-descriptor other :quiet t :now 0)
      (lexter/gui:watch-descriptor fd :now 0)
      (lexter/gui::%fired (list fd))
      (lexter/gui:watch-descriptor fd :quiet t :now 1000000000)
      (multiple-value-bind (fds timeout) (lexter/gui::%watcher-snapshot 1000000000)
        (is (equal (list other) fds))
        (is (= 1 timeout)))
      (is (member fd (lexter/gui::%watcher-snapshot 1001000000)))
      (lexter/gui::%fired (list fd))
      (lexter/gui:watch-descriptor fd :quiet t :now 2000000000)
      (is (= 2000000 (lexter/gui::watched-delay (watched-state fd))))
      (lexter/gui::%fired (list fd))
      (lexter/gui:watch-descriptor fd :now 3000000000)
      (is (= 0 (lexter/gui::watched-delay (watched-state fd))))
      (is (member fd (lexter/gui::%watcher-snapshot 3000000000))))))

;;; ------------------------------------------------------------
;;; The watcher's thread  (LEXTER-DRAFT-frame-pacing-O2)
;;; ------------------------------------------------------------

(def-test the-watcher-wakes-once-for-a-readable-descriptor ()
  "LEXTER-DRAFT-frame-pacing-O2: the watcher calls its wake function when an
armed descriptor becomes readable, disarming it first; it does not call it
again for the same descriptor, though it stays readable, until the
descriptor is armed again."
  (with-clean-watcher ()
    (let ((pipe (make-test-pipe))
          (woken (sb-thread:make-semaphore)))
      (lexter/gui:watch-descriptor (car pipe))
      (lexter/gui:start-descriptor-watcher (lambda () (sb-thread:signal-semaphore woken)))
      (write-test-byte pipe)
      (is-true (sb-thread:wait-on-semaphore woken :timeout 5))
      (is-false (lexter/gui:descriptor-armed-p (car pipe)))
      (is-false (sb-thread:wait-on-semaphore woken :timeout 0.2))
      (lexter/gui:watch-descriptor (car pipe))
      (is-true (sb-thread:wait-on-semaphore woken :timeout 5)))))

(def-test the-watcher-takes-a-descriptor-armed-while-it-waits ()
  "LEXTER-DRAFT-frame-pacing-O2: a descriptor armed while the watcher's poll
waits is watched, the watcher's own pipe waking its poll to take it."
  (with-clean-watcher ()
    (let ((pipe (make-test-pipe))
          (woken (sb-thread:make-semaphore)))
      (lexter/gui:start-descriptor-watcher (lambda () (sb-thread:signal-semaphore woken)))
      (lexter/gui:watch-descriptor (car pipe))
      (write-test-byte pipe)
      (is-true (sb-thread:wait-on-semaphore woken :timeout 5)))))

(def-test the-watcher-stops-when-its-last-dispatcher-does ()
  "LEXTER-DRAFT-frame-pacing-O2: the watcher's thread runs while any
dispatcher that started it has not stopped it, and ends when the last does;
descriptors armed stay armed."
  (with-clean-watcher ()
    (let ((fd (car (make-test-pipe))))
      (lexter/gui:watch-descriptor fd)
      (lexter/gui:start-descriptor-watcher (lambda ()))
      (lexter/gui:start-descriptor-watcher (lambda ()))
      (lexter/gui:stop-descriptor-watcher)
      (is-true (sb-thread:thread-alive-p lexter/gui::*watcher-thread*))
      (let ((thread lexter/gui::*watcher-thread*))
        (lexter/gui:stop-descriptor-watcher)
        (is-false (sb-thread:thread-alive-p thread)))
      (is (null lexter/gui::*watcher-thread*))
      (is-true (lexter/gui:descriptor-armed-p fd)))))

;;; ------------------------------------------------------------
;;; Panes and their descriptors  (LEXTER-DRAFT-frame-pacing-O2)
;;; ------------------------------------------------------------

(def-test a-pane-read-dry-has-its-descriptor-armed ()
  "LEXTER-DRAFT-frame-pacing-O2: once a compositor has read a pane until no
output is waiting, it arms the pane's descriptor, at once, since the pane
gave output; armed again after firing with nothing read since, it is armed
quietly."
  (with-clean-watcher ()
    (let* ((fd (car (make-test-pipe)))
           (pane (make-descriptor-pane fd :reads 2))
           (comp (make-test-compositor pane)))
      (lexter/panes::%read-output comp most-positive-fixnum)
      (lexter/panes::%arm-descriptors comp 0)
      (is-true (lexter/gui:descriptor-armed-p fd))
      (is (= 0 (lexter/gui::watched-not-before (watched-state fd))))
      (lexter/gui::%fired (list fd))
      (lexter/panes::%read-output comp most-positive-fixnum)
      (lexter/panes::%arm-descriptors comp 0)
      (is (= 1000000 (lexter/gui::watched-not-before (watched-state fd)))))))

(def-test a-pane-with-output-waiting-is-not-armed ()
  "LEXTER-DRAFT-frame-pacing-O2: a pane whose reading stopped at the
deadline with output still waiting has its descriptor left disarmed, since
the dispatcher does not wait while it does."
  (with-clean-watcher ()
    (let* ((fd (car (make-test-pipe)))
           (pane (make-descriptor-pane fd :reads 3))
           (comp (make-test-compositor pane)))
      (is (equal '(t t) (multiple-value-list (lexter/panes::%read-output comp 0))))
      (lexter/panes::%arm-descriptors comp 0)
      (is-false (lexter/gui:descriptor-armed-p fd)))))

(def-test a-dead-pane-is-not-armed ()
  "LEXTER-DRAFT-frame-pacing-O2: a pane whose backend has died has its
descriptor left disarmed, so that a descriptor at its end does not wake the
dispatcher."
  (with-clean-watcher ()
    (let* ((fd (car (make-test-pipe)))
           (pane (make-descriptor-pane fd :reads 0))
           (comp (make-test-compositor pane)))
      (setf (descriptor-pane-alive pane) nil)
      (lexter/panes::%read-output comp most-positive-fixnum)
      (lexter/panes::%arm-descriptors comp 0)
      (is-false (lexter/gui:descriptor-armed-p fd)))))

(def-test a-pane-destroyed-has-its-descriptor-forgotten ()
  "LEXTER-DRAFT-frame-pacing-O2: destroying a pane makes the watcher forget
its descriptor, before the backend closes it."
  (with-clean-watcher ()
    (let* ((fd (car (make-test-pipe)))
           (pane (make-descriptor-pane fd)))
      (lexter/gui:watch-descriptor fd)
      (lexter/panes:pane-destroy pane)
      (is (null (watched-state fd))))))

;;; ------------------------------------------------------------
;;; The time until a tick  (LEXTER-DRAFT-frame-pacing-D3)
;;; ------------------------------------------------------------

(def-test a-cursor-s-next-blink-is-at-its-next-interval ()
  "LEXTER-DRAFT-frame-pacing-D3, LEXTER-D147: a blinking cursor's phase next
changes at the next multiple of its interval after its pane's activity, or
when it comes to rest at the timeout, after which it no longer changes; a
timeout of 0 blinks for ever."
  (is (= 0.3 (lexter/overlays:cursor-phase-change-in 0.2 0.5 5)))
  (is (= 0.5 (lexter/overlays:cursor-phase-change-in 0 0.5 5)))
  (is (= 0.125 (lexter/overlays:cursor-phase-change-in 4.75 0.5 4.875)))
  (is (null (lexter/overlays:cursor-phase-change-in 5 0.5 5)))
  (is (= 0.5 (lexter/overlays:cursor-phase-change-in 100 0.5 0))))

(def-test the-dispatcher-waits-for-the-earliest-deadline ()
  "LEXTER-DRAFT-frame-pacing-D3: the dispatcher waits not at all when any
object needs a tick at once, else for the least deadline given, or until an
event when none gives one; never longer than a longest wait given."
  (is (eql 0 (lexter/gui:wait-seconds '(0.5 0 nil))))
  (is (= 0.25 (lexter/gui:wait-seconds '(0.5 nil 0.25))))
  (is (null (lexter/gui:wait-seconds '(nil nil))))
  (is (null (lexter/gui:wait-seconds '())))
  (is (= 0.5 (lexter/gui:wait-seconds '(nil) 0.5)))
  (is (= 0.25 (lexter/gui:wait-seconds '(0.25) 0.5))))

(defun ticked-compositor (&rest panes)
  "A compositor of PANES as its first tick, at 100 s by GLFW's clock, and a
frame at 1 s by the frame clock, leave it, with nothing waiting."
  (let ((comp (apply #'make-test-compositor panes)))
    (setf (lexter/panes::compositor-last-tick-time comp) 100d0
          (lexter/panes::compositor-last-frame comp) 1000000000)
    comp))

(def-test a-compositor-needs-a-tick-at-once-while-output-waits ()
  "LEXTER-DRAFT-frame-pacing-D3: a compositor needs a tick at once before its
first, while output is still waiting, and while a resize waits."
  (let ((comp (make-test-compositor)))
    (is (eql 0 (lexter/panes::compositor-next-deadline comp 1000000000 100d0))))
  (let ((comp (ticked-compositor)))
    (setf (lexter/panes::compositor-output-waiting comp) t)
    (is (eql 0 (lexter/panes::compositor-next-deadline comp 1000000000 100d0))))
  (let ((comp (ticked-compositor)))
    (setf (lexter/panes::compositor-resize-pending comp) t)
    (is (eql 0 (lexter/panes::compositor-next-deadline comp 1000000000 100d0)))))

(def-test a-compositor-with-a-change-needs-a-tick-when-its-frame-is-due ()
  "LEXTER-DRAFT-frame-pacing-D3: a compositor with a change kept, or an event
come since its overlay list was built, needs a tick when its next frame is
due, a refresh interval after its last."
  (dolist (slot '(lexter/panes::frame-pending lexter/panes::input-pending))
    (let ((comp (ticked-compositor)))
      (setf (slot-value comp slot) t)
      (is (< (abs (- (/ (- 16666667 5000000) 1d9)
                     (lexter/panes::compositor-next-deadline comp 1005000000 100.005d0)))
             1d-9)))))

(def-test an-idle-compositor-needs-a-tick-when-a-clock-turns ()
  "LEXTER-DRAFT-frame-pacing-D3: a compositor with nothing waiting needs a
tick when its blink clock next turns (LEXTER-D94), or sooner when a cursor
of its active workspace next changes its phase (LEXTER-D147); never later
than the blink clock, so that it wakes no more than twice a second."
  (let* ((pane (make-scripted-pane))
         (comp (ticked-compositor pane)))
    (is (< (abs (- 0.4 (lexter/panes::compositor-next-deadline comp 1000000000 100.1d0))) 1d-6))
    (setf (gethash pane (lexter/panes::compositor-cursor-activity comp)) 99.9d0)
    (is (< (abs (- 0.3 (lexter/panes::compositor-next-deadline comp 1000000000 100.1d0))) 1d-6))
    (setf (gethash pane (lexter/panes::compositor-cursor-activity comp)) 50d0)
    (is (< (abs (- 0.4 (lexter/panes::compositor-next-deadline comp 1000000000 100.1d0))) 1d-6))))

(def-test an-event-marks-its-compositor-for-a-frame ()
  "LEXTER-DRAFT-frame-pacing-D3: an event for a window marks its compositor,
since it may change the overlay list, which is built only when a frame is
due, so that the compositor needs a tick then."
  (let ((comp (ticked-compositor))
        (window (cffi:make-pointer #x1000)))
    (lexter/panes::register-compositor-window comp window)
    (unwind-protect
         (progn
           (is (eq comp (lexter/panes::%event-compositor window)))
           (is-true (lexter/panes::compositor-input-pending comp)))
      (lexter/panes::unregister-compositor-window window))))

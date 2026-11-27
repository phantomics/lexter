;;;; tests/test-compositor.lisp — Compositors and their windows: events reach
;;;; the compositor of their window, and resizes reach the size the window
;;;; ends with.
;;;;
;;;; Pure: compositors without windows, registered under handles made up for
;;;; the test, and GLFW's callbacks called as GLFW calls them, through their
;;;; foreign pointers; no GL, no display. The callbacks were closures made by
;;;; each compositor's GUI-INITIALIZE, which SBCL kept with their compositor
;;;; for the life of the image (LEXTER-DRAFT-frame-costs-log-D17), and the
;;;; framebuffer's callback compared a new size with the size the compositor
;;;; had rather than one pending (LEXTER-DRAFT-frame-costs-log-D10).

(in-package #:lexter-tests)
(in-suite compositor)

(defclass recording-pane (lexter/panes:vt-pane)
  ((written :initform '() :accessor recording-pane-written
            :documentation "The bytes written to the backend, the latest first."))
  (:documentation "A terminal pane whose backend keeps what is written to it."))

(defmethod lexter/panes:vt-pane-backend-alive-p ((pane recording-pane)) t)
(defmethod lexter/panes:vt-pane-read-bytes ((pane recording-pane) buffer)
  (declare (ignore buffer))
  0)
(defmethod lexter/panes:vt-pane-write-bytes ((pane recording-pane) buffer &key end)
  (push (subseq buffer 0 end) (recording-pane-written pane)))
(defmethod lexter/panes:vt-pane-write-string ((pane recording-pane) string)
  (push (octets string) (recording-pane-written pane)))
(defmethod lexter/panes:vt-pane-backend-destroy ((pane recording-pane)) nil)
(defmethod lexter/panes:vt-pane-backend-resize ((pane recording-pane) cols rows)
  (declare (ignore cols rows)))

(defun test-window (address)
  "A window handle made up for a test, at ADDRESS."
  (cffi:make-pointer address))

(defmacro with-registered-window ((comp address) &body body)
  "Run BODY with COMP registered as the compositor of the window at ADDRESS,
and unregister it afterwards."
  `(progn
     (lexter/panes::register-compositor-window ,comp (test-window ,address))
     (unwind-protect (progn ,@body)
       (lexter/panes::unregister-compositor-window (test-window ,address)))))

(defun type-character (address char)
  "Call the compositor's character callback as GLFW does, for the window at
ADDRESS."
  (cffi:foreign-funcall-pointer (cffi:callback lexter/panes::compositor-char-callback) ()
                                :pointer (test-window address)
                                :unsigned-int (char-code char) :void))

(defun resize-framebuffer (address width height)
  "Call the compositor's framebuffer-size callback as GLFW does, for the
window at ADDRESS."
  (cffi:foreign-funcall-pointer (cffi:callback lexter/panes::compositor-framebuffer-size-callback) ()
                                :pointer (test-window address)
                                :int width :int height :void))

(def-test a-window-s-events-reach-its-own-compositor ()
  "LEXTER-DRAFT-frame-costs-log-D17: the callbacks every window shares find
the compositor of the window an event is for, so that a character typed in
one window reaches the focused pane of its compositor alone."
  (let* ((first (make-instance 'recording-pane :width 5 :height 2))
         (second (make-instance 'recording-pane :width 5 :height 2))
         (first-comp (make-test-compositor first))
         (second-comp (make-test-compositor second)))
    (with-registered-window (first-comp #x1000)
      (with-registered-window (second-comp #x2000)
        (type-character #x2000 #\a)
        (type-character #x1000 #\b)
        (is (equalp (list (octets "b")) (recording-pane-written first)))
        (is (equalp (list (octets "a")) (recording-pane-written second)))))))

(def-test an-unregistered-window-s-events-reach-no-compositor ()
  "LEXTER-DRAFT-frame-costs-log-D17: a compositor that has left the table of
windows, as GUI-DESTROY makes it leave, is no longer found from its window,
nor given its events, so that nothing keeps it."
  (let* ((pane (make-instance 'recording-pane :width 5 :height 2))
         (comp (make-test-compositor pane)))
    (with-registered-window (comp #x3000)
      (is (eq comp (lexter/panes::window-compositor (test-window #x3000)))))
    (is (null (lexter/panes::window-compositor (test-window #x3000))))
    (finishes (type-character #x3000 #\a))
    (is (null (recording-pane-written pane)))))

(def-test glfw-callbacks-are-defined-once-at-top-level ()
  "LEXTER-DRAFT-frame-costs-log-D17: the compositor's GLFW callbacks are
defined by top-level forms, once for the image, never in a function that
each compositor calls: SBCL keeps every alien callback it makes, with what
it closes over."
  (with-open-file (in (source-path "src/panes/compositor.lisp"))
    (let ((indented (loop :for line := (read-line in nil)
                          :while line
                          :for at := (search "(glfw:def-" line)
                          :when (and at (plusp at)) :collect (string-trim " " line))))
      (is (null indented) "Callbacks defined within forms: ~{~a~^; ~}" indented))))

(defun windowless-cell-size ()
  "The cell width and height of *TERMINAL*'s compositor."
  (let ((comp (lexter/unix-term:unix-terminal-compositor *terminal*)))
    (values (lexter/panes:compositor-cell-w comp) (lexter/panes:compositor-cell-h comp))))

(defun apply-pending-resize (comp)
  "Apply COMP's pending resize, as its next tick does."
  (when (lexter/panes::compositor-resize-pending comp)
    (lexter/panes::handle-compositor-resize comp)))

(def-test a-window-shrunk-and-restored-before-a-tick-keeps-its-size ()
  "LEXTER-DRAFT-frame-costs-log-D10: a window shrunk, then restored before the
compositor's next tick applies the shrinking, as a window manager does to a
window it first fits to the screen, ends at its restored size: the second
size is compared with the resize pending, not with the size the compositor
had."
  (with-clean-windowless-terminal (:cols 10 :rows 3)
    (let ((comp (lexter/unix-term:unix-terminal-compositor *terminal*)))
      (multiple-value-bind (cell-w cell-h) (windowless-cell-size)
        (with-registered-window (comp #x4000)
          (resize-framebuffer #x4000 (* 10 cell-w) (* 2 cell-h))
          (resize-framebuffer #x4000 (* 10 cell-w) (* 3 cell-h))
          (apply-pending-resize comp)
          (is (= 3 (lexter/panes:compositor-rows comp)))
          (is (= 3 (lexter/grid:display-grid-rows (lexter/panes:compositor-display comp))))
          (is (= 3 (lexter/panes:pane-height (lexter/unix-term:unix-terminal-pane *terminal*)))))))))

(def-test a-window-resized-takes-the-cells-it-holds ()
  "A framebuffer resized gives its compositor, at the next tick, the cells it
holds whole: a partial cell is not counted."
  (with-clean-windowless-terminal (:cols 10 :rows 3)
    (let ((comp (lexter/unix-term:unix-terminal-compositor *terminal*)))
      (multiple-value-bind (cell-w cell-h) (windowless-cell-size)
        (with-registered-window (comp #x5000)
          (resize-framebuffer #x5000 (+ (* 7 cell-w) (1- cell-w)) (* 2 cell-h))
          (apply-pending-resize comp)
          (is (= 7 (lexter/panes:compositor-cols comp)))
          (is (= 2 (lexter/panes:compositor-rows comp)))
          (is (= 2 (lexter/grid:display-grid-rows (lexter/panes:compositor-display comp)))))))))

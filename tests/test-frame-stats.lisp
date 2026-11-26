;;;; tests/test-frame-stats.lisp — Frame statistics: the ring of ticks, their
;;;; stages, and the damage partial redraw would redraw (LEXTER-0034).
;;;;
;;;; Pure: statistics, grids, and overlay lists in memory, and terminal panes
;;;; whose backend is a byte vector; no GL. The GPU's timer queries and the
;;;; compositor's tick need a context, and are exercised by the benchmark
;;;; tool, tools/bench-frames.lisp.

(in-package #:lexter-tests)
(in-suite frame-stats)

(defvar *stats* nil "The frame statistics WITH-CLEAN-FRAME-STATS makes.")

(defmacro with-clean-frame-stats ((&key (capacity 8) (cols 6) (rows 4)) &body body)
  "Run BODY with *STATS* bound to fresh frame statistics holding CAPACITY
ticks, and *ATLAS*, *GRID*, and *OVERLAYS* to a fresh atlas, a display grid
of COLS by ROWS in it, and an empty overlay list."
  `(with-clean-overlays (:cols ,cols :rows ,rows)
     (let ((*stats* (lexter/frame-stats:make-frame-stats :capacity ,capacity)))
       ,@body)))

(defun tick (&key (bytes 0) stages drawn)
  "Record one tick in *STATS*: BYTES of output, each of STAGES marked in
turn, drawn when DRAWN. Returns the tick's number."
  (let ((number (lexter/frame-stats:begin-tick *stats*)))
    (lexter/frame-stats:note-output-bytes *stats* bytes)
    (dolist (stage stages)
      (lexter/frame-stats:mark-stage *stats* stage))
    (lexter/frame-stats:end-tick *stats* :drawn drawn)
    number))

(defun predict (&rest keys &key clock-moved overlays everything)
  "Predict, in a tick of *STATS*, the damage of a frame of *GRID*, and return
the rows uploaded and the rows predicted."
  (declare (ignore clock-moved overlays everything))
  (lexter/frame-stats:begin-tick *stats*)
  (multiple-value-prog1
      (apply #'lexter/frame-stats:predict-damage *stats* *grid* :cell-height *test-cell-height*
             keys)
    (lexter/frame-stats:end-tick *stats* :drawn t)))

(defun least-bytes-consed (thunk &key (tries 3))
  "The least bytes allocated by a call of THUNK, over TRIES calls, each after
a full collection. The count is of every thread, so the least is taken, as a
thread of the runtime's own may allocate during a call."
  (loop :repeat tries
        :minimize (progn
                    (sb-ext:gc :full t)
                    (let ((before (sb-ext:get-bytes-consed)))
                      (funcall thunk)
                      (- (sb-ext:get-bytes-consed) before)))))

;;; ------------------------------------------------------------
;;; The ring of ticks
;;; ------------------------------------------------------------

(def-test a-tick-holds-the-time-of-each-stage-marked ()
  "A tick holds, for each stage marked in it, the time since the mark before,
and for each stage not marked, none; the stages' times together are no more
than the tick's."
  (with-clean-frame-stats ()
    (tick :stages '(:output :flush :swap) :drawn t)
    (let ((stages (mapcar (lambda (stage) (lexter/frame-stats:tick-value *stats* stage 0))
                          lexter/frame-stats:*stages*)))
      (is (= 0 (lexter/frame-stats:tick-value *stats* :records 0)))
      (is (= 0 (lexter/frame-stats:tick-value *stats* :draws 0)))
      (is (every (lambda (ns) (>= ns 0)) stages))
      (is (<= (reduce #'+ stages) (lexter/frame-stats:tick-value *stats* :total 0)))
      (is (= 1 (lexter/frame-stats:tick-value *stats* :drawn 0))))))

(def-test the-ring-holds-the-last-ticks-and-the-totals-every-tick ()
  "Statistics of capacity 3 given five ticks hold the last three, oldest
first, and count every tick, every frame, and every byte of output in their
totals."
  (with-clean-frame-stats (:capacity 3)
    (loop :for bytes :from 1 :to 5
          :do (tick :bytes bytes :drawn (oddp bytes)))
    (is (equalp #(3 4 5) (lexter/frame-stats:samples *stats* :bytes)))
    (is (equalp #(3 5) (lexter/frame-stats:samples *stats* :bytes :drawn-only t)))
    (is (equalp #(2 3 4) (lexter/frame-stats:samples *stats* :tick)))
    (is (= 5 (lexter/frame-stats:frame-stats-ticks *stats*)))
    (is (= 3 (lexter/frame-stats:frame-stats-frames *stats*)))
    (is (= 15 (lexter/frame-stats:frame-stats-byte-totals *stats*)))))

(def-test a-stage-total-counts-every-tick-the-ring-has-dropped ()
  "A stage's total counts its time in every tick, those the ring no longer
holds among them."
  (with-clean-frame-stats (:capacity 1)
    (dotimes (i 3)
      (tick :stages '(:output)))
    (is (>= (lexter/frame-stats:stage-total *stats* :output)
            (lexter/frame-stats:tick-value *stats* :output 0)))
    (is (>= (lexter/frame-stats:stage-total *stats* :total)
            (lexter/frame-stats:stage-total *stats* :output)))))

(def-test reset-forgets-the-ticks-and-the-totals ()
  "Statistics reset hold no ticks and no totals, as at the start of a run."
  (with-clean-frame-stats ()
    (tick :bytes 7 :stages '(:output) :drawn t)
    (lexter/frame-stats:reset-frame-stats *stats*)
    (is (= 0 (lexter/frame-stats:held-ticks *stats*)))
    (is (= 0 (lexter/frame-stats:frame-stats-frames *stats*)))
    (is (= 0 (lexter/frame-stats:frame-stats-byte-totals *stats*)))
    (is (= 0 (lexter/frame-stats:stage-total *stats* :output)))))

(def-test recording-a-tick-allocates-nothing ()
  "LEXTER-0034: recording a tick, its stages, its bytes, and its end
allocates nothing, so that statistics that are on do not make the garbage
they would measure. A hundred thousand ticks allocate less than a byte each,
no more than the region-wise count of allocation can blur."
  (with-clean-frame-stats (:capacity 64)
    (flet ((ticks (n)
             (dotimes (i n)
               (lexter/frame-stats:begin-tick *stats*)
               (lexter/frame-stats:note-output-bytes *stats* 10)
               (lexter/frame-stats:mark-stage *stats* :output)
               (lexter/frame-stats:mark-stage *stats* :flush)
               (lexter/frame-stats:mark-stage *stats* :draws)
               (lexter/frame-stats:mark-stage *stats* :swap)
               (lexter/frame-stats:end-tick *stats* :drawn t))))
      (ticks 100)
      (is (< (least-bytes-consed (lambda () (ticks 100000))) 65536)))))

(def-test gpu-times-are-kept-for-a-tick-the-ring-holds ()
  "The GPU's times recorded for a tick the ring holds are kept with it; those
for a tick it has dropped are ignored. A tick not yet measured reads -1, and
its samples leave it out."
  (with-clean-frame-stats (:capacity 2)
    (let ((first (tick :drawn t)))
      (tick :drawn t)
      (tick :drawn t)
      (lexter/frame-stats:record-gpu-times *stats* (lexter/frame-stats:current-tick *stats*)
                                           200 20 0)
      ;; The first tick's slot now holds the third tick
      (lexter/frame-stats:record-gpu-times *stats* first 100 10 0)
      (is (= -1 (lexter/frame-stats:tick-value *stats* :gpu-grid 0)))
      (is (= 200 (lexter/frame-stats:tick-value *stats* :gpu-grid 1)))
      (is (equalp #(200) (lexter/frame-stats:samples *stats* :gpu-grid)))
      (is (equalp #(20) (lexter/frame-stats:samples *stats* :gpu-overlays))))))

(def-test a-summary-gives-the-mean-median-95th-percentile-and-maximum ()
  "A summary of numbers gives their count, mean, median, 95th percentile by
the nearest rank, and maximum; of no numbers, the count alone."
  (is (equal '(:count 5 :mean 3d0 :median 3d0 :p95 5 :max 5)
             (lexter/frame-stats:summarize #(5 1 3 2 4))))
  (is (equal '(:count 4 :mean 2.5d0 :median 2.5d0 :p95 4 :max 4)
             (lexter/frame-stats:summarize '(4 3 2 1))))
  (is (= 95 (getf (lexter/frame-stats:summarize (loop :for i :from 1 :to 100 :collect i)) :p95)))
  (is (equal '(:count 0 :mean nil :median nil :p95 nil :max nil)
             (lexter/frame-stats:summarize #()))))

;;; ------------------------------------------------------------
;;; Predicted damage  (LEXTER-D113)
;;; ------------------------------------------------------------

(def-test a-grid-first-taken-is-uploaded-and-damaged-whole ()
  "LEXTER-D113: a grid the prediction has not taken, as the first frame or a
grid replaced, is uploaded whole and damaged whole; taken again unchanged,
nothing is."
  (with-clean-frame-stats ()
    (is (equal '(4 4) (multiple-value-list (predict))))
    (is (equal '(0 0) (multiple-value-list (predict))))
    (setf *grid* (lexter/grid:make-display-grid :cols 6 :rows 4 :atlas *atlas*))
    (is (equal '(4 4) (multiple-value-list (predict))))))

(def-test a-dirty-row-is-uploaded-and-damaged ()
  "LEXTER-D113: a row whose change stamp is newer than the one the prediction
took is dirty: uploaded, and damaged."
  (with-clean-frame-stats ()
    (predict)
    (lexter/grid:touch-row *grid* 2)
    (is (equal '(1 1) (multiple-value-list (predict))))
    (is (equalp #(4 1) (lexter/frame-stats:samples *stats* :uploaded)))
    (is (equalp #(4 1) (lexter/frame-stats:samples *stats* :predicted)))
    (is (equalp #(4 4) (lexter/frame-stats:samples *stats* :rows)))))

(def-test the-uploads-predicted-are-the-renderer-s ()
  "The rows the prediction counts as uploaded are those the renderer's own
decision uploads (LEXTER/GRID:PLAN-RECORD-UPLOADS), frame after frame."
  (with-clean-frame-stats (:rows 12)
    (let ((renderer (lexter/grid:make-record-upload-state))
          (random (sb-ext:seed-random-state 34)))
      (dotimes (frame 20)
        (dotimes (i (random 4 random))
          (lexter/grid:touch-row *grid* (random 12 random)))
        (let ((uploads (lexter/grid:plan-record-uploads *grid* renderer)))
          (is (= (reduce #'+ uploads :key #'second) (predict))))))))

(def-test a-blinking-row-is-damaged-when-its-clock-moves ()
  "LEXTER-D113: a row whose clock mask has the blink bit is damaged when the
blink phase moves, though it is not uploaded, and not damaged while the
phase stands."
  (with-clean-frame-stats ()
    (predict)
    (setf (aref (lexter/grid:display-grid-clock-masks *grid*) 1) lexter/grid:+clock-blink+)
    (is (equal '(0 1) (multiple-value-list (predict :clock-moved t))))
    (is (equal '(0 0) (multiple-value-list (predict))))))

(def-test a-moved-cursor-damages-its-old-row-and-its-new ()
  "LEXTER-D113, LEXTER-D145: an overlay instance first taken damages its row;
moved, it damages the row it left and the row it entered; the list unchanged
damages nothing."
  (with-clean-frame-stats ()
    (predict)
    (lexter/overlays:add-block-cursor *overlays* *grid* 0 0)
    (is (equal '(0 1) (multiple-value-list (predict :overlays *overlays*))))
    (lexter/overlays:clear-overlay-list *overlays*)
    (lexter/overlays:add-block-cursor *overlays* *grid* 0 3)
    (is (equal '(0 2) (multiple-value-list (predict :overlays *overlays*))))
    (is (equal '(0 0) (multiple-value-list (predict :overlays *overlays*))))))

(def-test a-palette-uploaded-damages-every-row ()
  "LEXTER-D113: a change to a store renderers read beside the records, as a
palette uploaded, damages every row, though none is uploaded."
  (with-clean-frame-stats ()
    (predict)
    (is (equal '(0 4) (multiple-value-list (predict :everything t))))))

(def-test predicting-a-steady-frame-allocates-nothing ()
  "LEXTER-0034: predicting the damage of a frame whose grid and overlay list
are those taken before, rows touched, allocates nothing: twenty thousand
frames allocate less than four bytes each, no more than the region-wise count
of allocation can blur."
  (with-clean-frame-stats (:rows 60 :cols 20)
    (lexter/overlays:add-block-cursor *overlays* *grid* 1 1)
    (predict :overlays *overlays*)
    (flet ((frames (n)
             (dotimes (i n)
               (lexter/grid:touch-row *grid* (mod i 60))
               (predict :overlays *overlays* :clock-moved t))))
      (frames 10)
      (is (< (least-bytes-consed (lambda () (frames 20000))) 65536)))))

;;; ------------------------------------------------------------
;;; Bytes of output
;;; ------------------------------------------------------------

(defclass scripted-pane (lexter/panes:vt-pane)
  ((output :initarg :output :accessor scripted-pane-output
           :documentation "The bytes the backend has yet to give, as a list of
            byte vectors, one for each read."))
  (:documentation "A terminal pane whose backend gives scripted reads."))

(defmethod lexter/panes:vt-pane-read-bytes ((pane scripted-pane) buffer)
  (let ((next (pop (scripted-pane-output pane))))
    (if next
        (progn (replace buffer next) (length next))
        0)))

(defmethod lexter/panes:vt-pane-backend-alive-p ((pane scripted-pane)) t)
(defmethod lexter/panes:vt-pane-backend-destroy ((pane scripted-pane)) nil)
(defmethod lexter/panes:vt-pane-backend-resize ((pane scripted-pane) cols rows)
  (declare (ignore cols rows)))
(defmethod lexter/panes:vt-pane-write-bytes ((pane scripted-pane) buffer &key end)
  (declare (ignore buffer end)))
(defmethod lexter/panes:vt-pane-write-string ((pane scripted-pane) string)
  (declare (ignore string)))
(defmethod lexter/panes:pane-initialize ((pane scripted-pane) atlas)
  (lexter/panes::vt-pane-init-screen pane atlas))

(def-test a-terminal-pane-counts-the-bytes-it-processes ()
  "LEXTER-0034: a terminal pane counts every byte of output it reads and
processes, over every read of every call, and its compositor sums its
panes'."
  (let* ((first (make-instance 'scripted-pane :width 5 :height 2
                                              :output (list (octets "abc") (octets "de"))))
         (second (make-instance 'scripted-pane :width 5 :height 2
                                               :output (list (octets "xyz"))))
         (comp (make-test-compositor first second)))
    (lexter/panes:pane-initialize first (make-test-atlas))
    (lexter/panes:pane-initialize second (make-test-atlas))
    (is (= 0 (lexter/panes:pane-bytes-processed first)))
    (lexter/panes:pane-process-output first)
    (lexter/panes:pane-process-output second)
    (is (= 5 (lexter/panes:pane-bytes-processed first)))
    (is (= 8 (lexter/panes::%compositor-bytes-processed comp)))))

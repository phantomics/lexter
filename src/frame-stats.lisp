(in-package #:lexter/frame-stats)

;;;; Frame statistics: where the time of a frame goes (LEXTER-0034).
;;;;
;;;; A compositor whose statistics are on records, for each tick, the
;;;; wall-clock time of each stage of the tick, whether a frame was drawn, the
;;;; bytes of output processed, the rows uploaded, and the rows partial redraw
;;;; would have redrawn; and, a few frames later, the GPU's time for the
;;;; grid's pass, the overlay pass, and the offscreen target's blit, which the
;;;; renderer's timer queries measure. Ticks are held in arrays made when the
;;;; statistics are, a ring of the last CAPACITY ticks, beside running totals
;;;; of every tick, so that recording a tick allocates nothing. A compositor
;;;; whose statistics are off holds none, and does no more work than before.
;;;;
;;;; The rows partial redraw would redraw are predicted as LEXTER-D113 defines
;;;; damage, without building partial redraw: every dirty row, whose change
;;;; stamp is newer than the one the statistics last took, as the renderer
;;;; decides its uploads (LEXTER/GRID:PLAN-RECORD-UPLOADS); every row whose
;;;; clock mask has the blink bit when the blink phase moved; every row the
;;;; overlay damage planner gives (LEXTER/OVERLAYS:PLAN-OVERLAY-DAMAGE); and
;;;; every row when a palette was uploaded. The statistics keep their own
;;;; stamps and their own copy of the overlay list, as each reader keeps what
;;;; it took, so that predicting disturbs no reader.

;;; --------------------------------------------------------------------------
;;; The clock
;;; --------------------------------------------------------------------------

(declaim (inline now-ns))
(defun now-ns ()
  "Nanoseconds by the monotonic clock, from an origin of its own. Allocates
   nothing."
  (multiple-value-bind (seconds nanoseconds) (sb-unix::clock-gettime 1)
    (the fixnum (+ (* seconds 1000000000) nanoseconds))))

;;; --------------------------------------------------------------------------
;;; Stages
;;; --------------------------------------------------------------------------

(defparameter *stages*
  '(:output :flush :palettes :overlays :swatches :records :draws
    :statistics :present :swap)
  "The stages of a tick, in the order the tick runs them:
   :OUTPUT      the blink clock and every pane's output read and parsed;
   :FLUSH       a pending resize, and the panes flushed into the composed grid;
   :PALETTES    the panes' palettes uploaded;
   :OVERLAYS    the overlay list built and compared with the one last drawn;
   :SWATCHES    the target bound and cleared, and the swatch store uploaded;
   :RECORDS     the rows of records uploaded;
   :DRAWS       the grid's and the overlay list's draws issued, and the list
                kept as drawn;
   :STATISTICS  the damage predicted, the statistics' own cost;
   :PRESENT     the offscreen target copied to the window, when it is on;
   :SWAP        the buffer swap.")

(defconstant +stage-count+ 10
  "The number of stages of a tick.")

(declaim (inline stage-index))
(defun stage-index (stage)
  "The index of STAGE among *STAGES*."
  (ecase stage
    (:output 0) (:flush 1) (:palettes 2) (:overlays 3) (:swatches 4)
    (:records 5) (:draws 6) (:statistics 7) (:present 8) (:swap 9)))

;;; --------------------------------------------------------------------------
;;; The statistics
;;; --------------------------------------------------------------------------

(deftype ns-array () '(simple-array (unsigned-byte 62) (*)))
(deftype count-array () '(simple-array fixnum (*)))

(defun %ns-array (n) (make-array n :element-type '(unsigned-byte 62) :initial-element 0))
(defun %count-array (n &optional (initial 0))
  (make-array n :element-type 'fixnum :initial-element initial))

(defstruct (frame-stats (:constructor %make-frame-stats))
  "A ring of the last CAPACITY ticks' measurements, and running totals of
   every tick since the statistics were made or reset."
  (capacity 1 :type (integer 1 100000000))
  ;; Ticks begun, and frames drawn, since the statistics were made or reset
  (ticks 0 :type fixnum)
  (frames 0 :type fixnum)
  ;; The tick in progress: its slot of the ring, the time it began, and the
  ;; time of its last mark
  (slot 0 :type fixnum)
  (tick-start 0 :type fixnum)
  (last-mark 0 :type fixnum)
  (in-tick nil :type boolean)
  ;; The time the statistics were made or reset
  (origin 0 :type fixnum)
  ;; For each slot: its tick's number and start, from the origin
  (tick-numbers (%count-array 1 -1) :type count-array)
  (starts (%ns-array 1) :type ns-array)
  ;; For each slot, the nanoseconds of each stage, +STAGE-COUNT+ to a slot,
  ;; and of the whole tick
  (stage-ns (%ns-array 1) :type ns-array)
  (total-ns (%ns-array 1) :type ns-array)
  ;; For each slot: 1 when a frame was drawn
  (drawn (make-array 1 :element-type 'bit :initial-element 0)
   :type simple-bit-vector)
  ;; For each slot: bytes of output processed, the grid's rows, the rows
  ;; uploaded, and the rows partial redraw would have redrawn
  (bytes (%count-array 1) :type count-array)
  (rows (%count-array 1) :type count-array)
  (uploaded (%count-array 1) :type count-array)
  (predicted (%count-array 1) :type count-array)
  ;; For each slot, the GPU's nanoseconds for the grid's pass, the overlay
  ;; pass, and the offscreen target's blit: -1 until measured, and 0 for a
  ;; pass not drawn
  (gpu-grid (%count-array 1 -1) :type count-array)
  (gpu-overlays (%count-array 1 -1) :type count-array)
  (gpu-blit (%count-array 1 -1) :type count-array)
  ;; Running totals of every tick: nanoseconds by stage and in all, and
  ;; bytes of output
  (stage-totals (%ns-array +stage-count+) :type ns-array)
  (total-totals 0 :type (unsigned-byte 62))
  (byte-totals 0 :type fixnum)
  ;; The prediction's own reading of the grid: the grid it last took, and
  ;; the stamp of each row then; a bit for each row damaged this frame; and
  ;; its own copy of the overlay list
  (taken-grid nil)
  (taken-stamps (make-array 0 :element-type '(unsigned-byte 64))
   :type (simple-array (unsigned-byte 64) (*)))
  (damaged (make-array 0 :element-type 'bit) :type simple-bit-vector)
  (overlay-state (make-overlay-damage-state) :type overlay-damage-state))

(defun make-frame-stats (&key (capacity 4096))
  "Statistics that hold the last CAPACITY ticks, and totals of every tick."
  (check-type capacity (integer 1 100000000))
  (let ((stats (%make-frame-stats :capacity capacity)))
    (setf (frame-stats-tick-numbers stats) (%count-array capacity -1)
          (frame-stats-starts stats) (%ns-array capacity)
          (frame-stats-stage-ns stats) (%ns-array (* capacity +stage-count+))
          (frame-stats-total-ns stats) (%ns-array capacity)
          (frame-stats-drawn stats) (make-array capacity :element-type 'bit :initial-element 0)
          (frame-stats-bytes stats) (%count-array capacity)
          (frame-stats-rows stats) (%count-array capacity)
          (frame-stats-uploaded stats) (%count-array capacity)
          (frame-stats-predicted stats) (%count-array capacity)
          (frame-stats-gpu-grid stats) (%count-array capacity -1)
          (frame-stats-gpu-overlays stats) (%count-array capacity -1)
          (frame-stats-gpu-blit stats) (%count-array capacity -1))
    (reset-frame-stats stats)))

(defun reset-frame-stats (stats)
  "Forget every tick STATS holds, and its totals, as at the start of a run;
   the prediction's reading of the grid is kept. Returns STATS."
  (setf (frame-stats-ticks stats) 0
        (frame-stats-frames stats) 0
        (frame-stats-in-tick stats) nil
        (frame-stats-origin stats) (now-ns)
        (frame-stats-total-totals stats) 0
        (frame-stats-byte-totals stats) 0)
  (fill (frame-stats-tick-numbers stats) -1)
  (fill (frame-stats-stage-totals stats) 0)
  stats)

;;; --------------------------------------------------------------------------
;;; Recording a tick
;;; --------------------------------------------------------------------------

(defun begin-tick (stats)
  "Begin a tick in STATS: take the next slot of the ring, clear it, and start
   the clock of its first stage. Returns the tick's number."
  (declare (type frame-stats stats))
  (let* ((tick (frame-stats-ticks stats))
         (slot (mod tick (frame-stats-capacity stats)))
         (now (now-ns))
         (base (* slot +stage-count+)))
    (setf (frame-stats-slot stats) slot
          (frame-stats-tick-start stats) now
          (frame-stats-last-mark stats) now
          (frame-stats-in-tick stats) t
          (aref (frame-stats-tick-numbers stats) slot) tick
          (aref (frame-stats-starts stats) slot) (max 0 (- now (frame-stats-origin stats)))
          (aref (frame-stats-total-ns stats) slot) 0
          (sbit (frame-stats-drawn stats) slot) 0
          (aref (frame-stats-bytes stats) slot) 0
          (aref (frame-stats-rows stats) slot) 0
          (aref (frame-stats-uploaded stats) slot) 0
          (aref (frame-stats-predicted stats) slot) 0
          (aref (frame-stats-gpu-grid stats) slot) -1
          (aref (frame-stats-gpu-overlays stats) slot) -1
          (aref (frame-stats-gpu-blit stats) slot) -1)
    (fill (frame-stats-stage-ns stats) 0 :start base :end (+ base +stage-count+))
    (setf (frame-stats-ticks stats) (1+ tick))
    tick))

(declaim (inline mark-stage))
(defun mark-stage (stats stage)
  "Add to STAGE of STATS's tick the time since its last mark, and mark now. A
   stage marked twice in a tick has both spans. Does nothing outside a tick."
  (declare (type frame-stats stats))
  (when (frame-stats-in-tick stats)
    (let* ((now (now-ns))
           (elapsed (max 0 (- now (frame-stats-last-mark stats))))
           (index (stage-index stage)))
      (incf (aref (frame-stats-stage-ns stats)
                  (+ (* (frame-stats-slot stats) +stage-count+) index))
            elapsed)
      (incf (aref (frame-stats-stage-totals stats) index) elapsed)
      (setf (frame-stats-last-mark stats) now)))
  stats)

(defun skip-stage (stats)
  "Mark now in STATS's tick without counting the time since the last mark in
   any stage, as for work outside the stages."
  (declare (type frame-stats stats))
  (when (frame-stats-in-tick stats)
    (setf (frame-stats-last-mark stats) (now-ns)))
  stats)

(defun note-output-bytes (stats bytes)
  "Count BYTES of output processed in STATS's tick."
  (declare (type frame-stats stats) (type fixnum bytes))
  (when (frame-stats-in-tick stats)
    (incf (aref (frame-stats-bytes stats) (frame-stats-slot stats)) bytes)
    (incf (frame-stats-byte-totals stats) bytes))
  stats)

(defun end-tick (stats &key drawn)
  "End STATS's tick, a frame drawn in it when DRAWN is true."
  (declare (type frame-stats stats))
  (when (frame-stats-in-tick stats)
    (let ((slot (frame-stats-slot stats))
          (elapsed (max 0 (- (now-ns) (frame-stats-tick-start stats)))))
      (setf (aref (frame-stats-total-ns stats) slot) elapsed
            (sbit (frame-stats-drawn stats) slot) (if drawn 1 0)
            (frame-stats-in-tick stats) nil)
      (incf (frame-stats-total-totals stats) elapsed)
      (when drawn
        (incf (frame-stats-frames stats)))))
  stats)

(defun current-tick (stats)
  "The number of STATS's tick in progress, or of its last tick."
  (1- (frame-stats-ticks stats)))

(defun record-gpu-times (stats tick grid overlays blit)
  "Record the GPU's nanoseconds for the passes of TICK: GRID for the grid's,
   OVERLAYS for the overlay list's, and BLIT for the offscreen target's, each
   0 for a pass not drawn. A tick the ring no longer holds is ignored."
  (declare (type frame-stats stats) (type fixnum tick grid overlays blit))
  (let ((slot (mod tick (frame-stats-capacity stats))))
    (when (= tick (aref (frame-stats-tick-numbers stats) slot))
      (setf (aref (frame-stats-gpu-grid stats) slot) grid
            (aref (frame-stats-gpu-overlays stats) slot) overlays
            (aref (frame-stats-gpu-blit stats) slot) blit)))
  stats)

;;; --------------------------------------------------------------------------
;;; Predicted damage (LEXTER-D113)
;;; --------------------------------------------------------------------------

(defun %take-grid (stats grid)
  "Make the prediction's reading of STATS fit GRID: when GRID is not the grid
   it last took, or its size has changed, every row is to be taken, as the
   renderer uploads a grid whole (LEXTER/GRID:PLAN-RECORD-UPLOADS). Returns
   true when every row is dirty."
  (let ((rows (display-grid-rows grid)))
    (unless (and (eq grid (frame-stats-taken-grid stats))
                 (= rows (length (frame-stats-taken-stamps stats))))
      (setf (frame-stats-taken-grid stats) grid
            (frame-stats-taken-stamps stats)
            (make-array rows :element-type '(unsigned-byte 64) :initial-element 0)
            (frame-stats-damaged stats) (make-array rows :element-type 'bit :initial-element 0))
      t)))

(defun %overlays-differ-p (stats overlays)
  "True when the instances of OVERLAYS differ from those the prediction of
   STATS last took."
  (let* ((taken (overlay-damage-state-instances (frame-stats-overlay-state stats)))
         (n (* (overlay-list-count overlays) +overlay-bytes+)))
    (not (and (= n (length taken))
              (not (mismatch taken (overlay-list-instances overlays) :end2 n))))))

(defun predict-damage (stats grid &key clock-moved overlays (cell-height 1) everything)
  "Predict, for the frame drawn in STATS's tick, the rows of GRID that partial
   redraw would redraw, and record them, with the rows uploaded: every dirty
   row, whose change stamp is newer than the one STATS last took, or every row
   when GRID is not the grid it took or its size has changed; every row whose
   clock mask has the blink bit when CLOCK-MOVED; every row the overlay list
   OVERLAYS damages (LEXTER/OVERLAYS:PLAN-OVERLAY-DAMAGE), its cells
   CELL-HEIGHT of the font's pixels high; and every row when EVERYTHING, as
   when a palette was uploaded (LEXTER-D113). Call after the frame's records
   are uploaded, which derives the clock masks. Allocates only when the grid
   or its size changed, or the overlay list did, which the damage planner
   compares by instance. Returns the rows uploaded and the rows predicted."
  (declare (type frame-stats stats))
  (let* ((rows (display-grid-rows grid))
         (whole (%take-grid stats grid))
         (stamps (display-grid-stamps grid))
         (taken (frame-stats-taken-stamps stats))
         (masks (display-grid-clock-masks grid))
         (damaged (frame-stats-damaged stats))
         (uploaded 0))
    (declare (type fixnum rows uploaded)
             (type (simple-array (unsigned-byte 64) (*)) stamps taken)
             (type (simple-array (unsigned-byte 8) (*)) masks)
             (type simple-bit-vector damaged))
    (fill damaged 0)
    (dotimes (row rows)
      (when (or whole (> (aref stamps row) (aref taken row)))
        (setf (aref taken row) (aref stamps row)
              (sbit damaged row) 1)
        (incf uploaded))
      (when (and clock-moved (logtest +clock-blink+ (aref masks row)))
        (setf (sbit damaged row) 1)))
    (when (and overlays (%overlays-differ-p stats overlays))
      (loop :for (first count) :in (plan-overlay-damage overlays (frame-stats-overlay-state stats)
                                                        rows cell-height)
            :do (fill damaged 1 :start first :end (+ first count))))
    (when everything
      (fill damaged 1))
    (let ((predicted (count 1 damaged))
          (slot (frame-stats-slot stats)))
      (when (frame-stats-in-tick stats)
        (setf (aref (frame-stats-rows stats) slot) rows
              (aref (frame-stats-uploaded stats) slot) uploaded
              (aref (frame-stats-predicted stats) slot) predicted))
      (values uploaded predicted))))

;;; --------------------------------------------------------------------------
;;; Reading the statistics
;;; --------------------------------------------------------------------------

(defun held-ticks (stats)
  "The number of ticks STATS holds: those since it was made or reset, at most
   its capacity."
  (min (frame-stats-ticks stats) (frame-stats-capacity stats)))

(defun %slot-of (stats index)
  "The slot of the INDEXth tick STATS holds, the oldest 0."
  (mod (+ (- (frame-stats-ticks stats) (held-ticks stats)) index)
       (frame-stats-capacity stats)))

(defun tick-value (stats key index)
  "The value of KEY for the INDEXth tick STATS holds, the oldest 0: a stage of
   *STAGES*, in nanoseconds; :TOTAL, the tick's nanoseconds; :START, its
   start in nanoseconds after the statistics were made or reset; :TICK, its
   number; :DRAWN, 1 when a frame was drawn; :BYTES, :ROWS, :UPLOADED, and
   :PREDICTED; or :GPU-GRID, :GPU-OVERLAYS, and :GPU-BLIT, in nanoseconds, -1
   when not measured."
  (let ((slot (%slot-of stats index)))
    (case key
      (:total (aref (frame-stats-total-ns stats) slot))
      (:start (aref (frame-stats-starts stats) slot))
      (:tick (aref (frame-stats-tick-numbers stats) slot))
      (:drawn (sbit (frame-stats-drawn stats) slot))
      (:bytes (aref (frame-stats-bytes stats) slot))
      (:rows (aref (frame-stats-rows stats) slot))
      (:uploaded (aref (frame-stats-uploaded stats) slot))
      (:predicted (aref (frame-stats-predicted stats) slot))
      (:gpu-grid (aref (frame-stats-gpu-grid stats) slot))
      (:gpu-overlays (aref (frame-stats-gpu-overlays stats) slot))
      (:gpu-blit (aref (frame-stats-gpu-blit stats) slot))
      (t (aref (frame-stats-stage-ns stats) (+ (* slot +stage-count+) (stage-index key)))))))

(defun samples (stats key &key drawn-only)
  "A vector of the values of KEY (TICK-VALUE) for the ticks STATS holds,
   oldest first: only those in which a frame was drawn when DRAWN-ONLY, and,
   for the GPU's keys, only those measured."
  (let ((gpu (member key '(:gpu-grid :gpu-overlays :gpu-blit))))
    (coerce (loop :for index :below (held-ticks stats)
                  :for value := (tick-value stats key index)
                  :when (and (or (not drawn-only) (= 1 (tick-value stats :drawn index)))
                             (or (not gpu) (>= value 0)))
                    :collect value)
            'vector)))

(defun stage-total (stats stage)
  "The nanoseconds of STAGE, or of whole ticks for :TOTAL, over every tick
   since STATS was made or reset."
  (if (eq stage :total)
      (frame-stats-total-totals stats)
      (aref (frame-stats-stage-totals stats) (stage-index stage))))

(defun summarize (values)
  "A plist summarizing the numbers VALUES: :COUNT; :MEAN and :MEDIAN, as
   double floats; :P95, the 95th percentile, by the nearest rank; and :MAX.
   The four are NIL for no values."
  (let* ((sorted (sort (copy-seq (coerce values 'vector)) #'<))
         (n (length sorted)))
    (if (zerop n)
        (list :count 0 :mean nil :median nil :p95 nil :max nil)
        (list :count n
              :mean (float (/ (reduce #'+ sorted) n) 1d0)
              :median (float (if (oddp n)
                                 (aref sorted (floor n 2))
                                 (/ (+ (aref sorted (1- (floor n 2))) (aref sorted (floor n 2))) 2))
                             1d0)
              :p95 (aref sorted (1- (ceiling (* 95 n) 100)))
              :max (aref sorted (1- n))))))

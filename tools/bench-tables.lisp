;;;; tools/bench-tables.lisp — Tables of the frame-cost measurements, from the
;;;; files tools/bench-frames.lisp appends its runs to with --out
;;;; (LEXTER-DRAFT-frame-costs-log).
;;;;
;;;; Run from the repository's root, needing no display:
;;;;
;;;;   sbcl --non-interactive --load tools/bench-tables.lisp FILE.sexp...
;;;;
;;;; prints, as Markdown tables with captions, for each driver, desktop
;;;; compositor, and swap interval found: the frames of every run, by stage;
;;;; the idle costs; the streams' throughput; and, for each driver and
;;;; desktop, the area, the scrolls, and the buffer ages. Times are
;;;; milliseconds; a median is given with its 95th percentile after a slash.

(defpackage #:lexter/bench-tables
  (:use #:cl)
  (:export #:read-results #:print-tables))

(in-package #:lexter/bench-tables)

(defun read-results (paths)
  "Every plist in the files PATHS, in order."
  (loop :for path :in paths
        :nconc (with-open-file (in path)
                 (with-standard-io-syntax
                   (let ((*read-eval* nil) (*package* (find-package :cl-user)))
                     (loop :for form := (read in nil :eof)
                           :until (eq form :eof)
                           :collect form))))))

(defun driver (result)
  (let ((renderer (getf result :renderer)))
    (cond ((search "llvmpipe" renderer) "llvmpipe")
          ((search "NVIDIA" renderer) "NVIDIA")
          (t renderer))))

(defun setting-key (result)
  (list (driver result) (getf result :desktop-compositor) (getf result :swap)))

(defun setting-name (key)
  (destructuring-bind (driver desktop swap) key
    (format nil "~a, desktop compositor ~(~a~), swap interval ~(~a~)" driver desktop
            (if (eq swap :driver) "the driver's" swap))))

(defun fmt (x &optional (digits 3))
  (cond ((null x) "—")
        ((integerp x) (format nil "~d" x))
        ((realp x) (format nil "~,vf" digits x))
        (t (princ-to-string x))))

(defun med (summary &optional (digits 3))
  "A summary's median and 95th percentile, as median/p95."
  (if (and summary (getf summary :median))
      (format nil "~a/~a" (fmt (getf summary :median) digits) (fmt (getf summary :p95) digits))
      "—"))

(defun stage (result stage)
  (cdr (assoc stage (getf result :stages))))

(defun gpu (result key)
  (cdr (assoc key (getf result :gpu))))

(defun table (caption header rows)
  "Print a Markdown table with CAPTION, HEADER, and ROWS of strings."
  (format t "~&~%Table: ~a~%~%" caption)
  (format t "| ~{~a~^ | ~} |~%" header)
  (format t "|~{~a~^|~}|~%" (mapcar (constantly "---") header))
  (dolist (row rows)
    (format t "| ~{~a~^ | ~} |~%" row)))

(defparameter *size-order* '(:small :medium :large :large-2x))
(defparameter *workload-order* '(:w1 :w2 :w3 :w4 :w5 :w6))

(defun run-order (a b)
  (let ((wa (position (getf a :workload) *workload-order*))
        (wb (position (getf b :workload) *workload-order*)))
    (if (/= wa wb)
        (< wa wb)
        (< (position (getf a :size) *size-order*) (position (getf b :size) *size-order*)))))

(defun group (results key)
  "RESULTS grouped by KEY, in the order the groups were first met."
  (let ((groups '()))
    (dolist (result results)
      (let ((entry (assoc (funcall key result) groups :test #'equal)))
        (if entry
            (push result (cdr entry))
            (push (list (funcall key result) result) groups))))
    (mapcar (lambda (entry) (cons (car entry) (reverse (cdr entry)))) (reverse groups))))

(defun frames-table (key runs)
  (table (format nil "Frames drawn, ~a: medians/95th percentiles, ms." (setting-name key))
         '("Workload" "Size" "Frames/s" "Frame" "Output" "Flush" "Uploads" "Draws" "Swap"
           "GPU grid" "Rows damaged" "Latency")
         (loop :for r :in (sort (copy-list runs) #'run-order)
               :collect (list (string-downcase (getf r :workload))
                              (string-downcase (getf r :size))
                              (fmt (getf r :frames-per-second) 1)
                              (med (getf r :frame))
                              (med (stage r :output))
                              (med (stage r :flush))
                              (med (list :median (+ (or (getf (stage r :swatches) :median) 0)
                                                    (or (getf (stage r :records) :median) 0))
                                         :p95 (+ (or (getf (stage r :swatches) :p95) 0)
                                                 (or (getf (stage r :records) :p95) 0))))
                              (med (stage r :draws))
                              (med (stage r :swap))
                              (med (gpu r :gpu-grid))
                              (format nil "~a of ~a" (fmt (getf (getf r :predicted) :mean) 1)
                                      (fmt (getf (getf r :grid-rows) :max)))
                              (med (getf r :latency))))))

(defun idle-table (runs)
  (table "Idle costs: W1 and W2 at the large size."
         '("Setting" "Workload" "Ticks/s" "Switches/s" "CPU" "Frames/s" "Tick mean, ms")
         (loop :for r :in runs
               :collect (list (setting-name (setting-key r))
                              (string-downcase (getf r :workload))
                              (fmt (getf r :ticks-per-second) 0)
                              (fmt (getf r :switches-per-second) 0)
                              (format nil "~,1f%" (* 100 (getf r :cpu-share)))
                              (fmt (getf r :frames-per-second) 2)
                              (fmt (cdr (assoc :total (getf r :stage-means))))))))

(defun stream-table (runs)
  (table "Streams: W4 and W5 cat 20 MB."
         '("Setting" "Workload" "Size" "MB/s" "Seconds" "Frames" "Ticks with output" "CPU")
         (loop :for r :in (sort (copy-list runs) #'run-order)
               :collect (list (setting-name (setting-key r))
                              (string-downcase (getf r :workload))
                              (string-downcase (getf r :size))
                              (fmt (getf r :mb-per-second) 2)
                              (format nil "~,1f~:[~; (limit)~]" (getf r :seconds) (getf r :limited))
                              (fmt (getf r :frames))
                              (fmt (getf (getf r :bytes-per-tick) :count))
                              (format nil "~,1f%" (* 100 (getf r :cpu-share)))))))

(defun area-table (key runs)
  (dolist (r (sort (copy-list runs) #'< :key (lambda (r) (position (getf r :size) *size-order*))))
    (table (format nil "The area, ~a, ~(~a~) (~{~d by ~d~} pixels): the grid through a scissor ~
                        of the top rows; medians, ms."
                   (first key) (getf r :size) (getf r :window))
           '("Rows" "GPU grid" "Wall to glFinish")
           (append
            (loop :for (k . m) :in (getf r :area)
                  :collect (list (fmt k) (fmt (getf (getf m :gpu-grid) :median))
                                 (fmt (getf (getf m :wall) :median))))
            (list (list "all, offscreen" (fmt (getf (getf (getf r :offscreen) :gpu-grid) :median))
                        (fmt (getf (getf (getf r :offscreen) :wall) :median)))
                  (list "all, offscreen, blit"
                        (format nil "blit ~a" (fmt (getf (getf (getf r :offscreen-blit) :gpu-blit) :median)))
                        (fmt (getf (getf (getf r :offscreen-blit) :wall) :median))))))))

(defun scroll-table (key runs)
  (table (format nil "Scrolls, ~a, desktop compositor ~(~a~): rows a frame, means." (first key) (second key))
         '("Workload" "Size" "Rate" "Frames" "Drawn by copying" "Damaged" "Rows")
         (loop :for r :in runs
               :collect (list (string-downcase (getf r :workload)) (string-downcase (getf r :size))
                              (let ((rate (getf r :rate)))
                                (if (numberp rate) (format nil "~d bytes" (round rate))
                                    (string-downcase rate)))
                              (fmt (getf r :frames))
                              (fmt (getf (getf r :drawn-by-scrolling) :mean) 2)
                              (fmt (getf (getf r :damaged) :mean) 2)
                              (fmt (getf r :rows))))))

(defun ages-table (runs)
  (table "Buffer ages: GLX_EXT_buffer_age after each swap, W3 at the large size."
         '("Setting" "Offered" "Ages (age: frames)")
         (loop :for r :in runs
               :collect (list (setting-name (setting-key r))
                              (if (getf r :offered) "yes" "no")
                              (format nil "~{~a~^, ~}"
                                      (loop :for (age . n) :in (getf r :ages)
                                            :collect (format nil "~d: ~d" age n)))))))

(defun goals-table (key runs)
  (table (format nil "The frame-pacing plan's measures, ~a: medians/95th percentiles, ms."
                 (setting-name key))
         '("Workload" "Size" "Frames/s" "While output arrived, frames/s" "Longest without a frame"
           "MB/s" "Latency" "Wake-ups/s" "CPU")
         (loop :for r :in (sort (copy-list runs) #'run-order)
               :collect (list (string-downcase (getf r :workload))
                              (string-downcase (getf r :size))
                              (fmt (getf r :frames-per-second) 1)
                              (fmt (getf r :output-frames-per-second) 1)
                              (fmt (getf r :output-longest-gap) 1)
                              (fmt (getf r :mb-per-second) 2)
                              (med (getf r :latency) 1)
                              (fmt (getf r :switches-per-second) 0)
                              (format nil "~,1f%" (* 100 (getf r :cpu-share)))))))

(defun pairs-table (pairs)
  (table "Pairs: two windows side by side, 100 by 75 cells each, in one loop; the
         typing window typed by a thread, 20 characters a second; ms."
         '("Setting" "Window" "Workload" "Frames/s" "While output arrived, frames/s"
           "Longest without a frame" "MB/s" "Latency, median/p95" "Latency, max")
         (loop :for p :in pairs
               :nconc (loop :for w :in (getf p :windows)
                            :collect (list (setting-name (list (driver p) (getf p :desktop-compositor)
                                                               (getf p :swap)))
                                           (string-downcase (getf w :pair-role))
                                           (string-downcase (getf w :workload))
                                           (fmt (getf w :frames-per-second) 1)
                                           (fmt (getf w :output-frames-per-second) 1)
                                           (fmt (getf w :output-longest-gap) 1)
                                           (fmt (getf w :mb-per-second) 2)
                                           (med (getf w :latency) 1)
                                           (fmt (getf (getf w :latency) :max) 1))))))

(defun print-tables (results)
  (let ((runs (remove-if (lambda (r) (getf r :mode)) results))
        (modes (remove-if-not (lambda (r) (getf r :mode)) results)))
    (loop :for (key . group) :in (group runs #'setting-key)
          :do (frames-table key group))
    (loop :for (key . group) :in (group (remove-if-not (lambda (r) (getf r :output-seconds)) runs)
                                        #'setting-key)
          :do (goals-table key group))
    (let ((pairs (remove-if-not (lambda (r) (eq (getf r :mode) :pair)) modes)))
      (when pairs (pairs-table pairs)))
    (idle-table (remove-if-not (lambda (r) (member (getf r :workload) '(:w1 :w2))) runs))
    (stream-table (remove-if-not (lambda (r) (member (getf r :workload) '(:w4 :w5))) runs))
    (loop :for (key . group) :in (group (remove-if-not (lambda (r) (eq (getf r :mode) :area)) modes)
                                        (lambda (r) (list (driver r) (getf r :desktop-compositor))))
          :do (area-table key group))
    (loop :for (key . group) :in (group (remove-if-not (lambda (r) (eq (getf r :mode) :scrolls)) modes)
                                        (lambda (r) (list (driver r) (getf r :desktop-compositor))))
          :do (scroll-table key group))
    (ages-table (remove-if-not (lambda (r) (eq (getf r :mode) :buffer-age)) modes))))

(let ((files (remove-if-not (lambda (arg) (uiop:string-suffix-p arg ".sexp"))
                            (rest sb-ext:*posix-argv*))))
  (when files
    (print-tables (read-results files))))

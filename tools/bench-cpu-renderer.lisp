;;;; tools/bench-cpu-renderer.lisp — Measure the CPU renderer's time and
;;;; allocation per frame (LEXTER-D196).
;;;;
;;;; Run from the repository's root; it needs no display:
;;;;
;;;;   sbcl --non-interactive --load tools/bench-cpu-renderer.lisp
;;;;
;;;; For each of the fixtures' two fonts, it fills a terminal with no window,
;;;; of 80 by 24 and of 200 by 60 cells, at pixel scales 1 and 2, with text in
;;;; eight colours on eight backgrounds and the cursor over it, and draws it
;;;; repeatedly, printing for each the milliseconds and bytes per frame of:
;;;;
;;;;   render-grid    the grid and its overlays alone, into one image;
;;;;   into an image  COMPOSITOR-RENDER-CPU into one image, palettes kept;
;;;;   fresh          COMPOSITOR-RENDER-CPU as by default, a fresh image and
;;;;                  palette store for each frame.
;;;;
;;;; and render-grid's nanoseconds per pixel of the font, which the procedure
;;;; of Drawing a Pixel runs for, whatever the scale. Times are of the wall
;;;; clock, the least of three runs; bytes are counted by allocation region,
;;;; so a few hundred bytes a frame is the count's blur.

(ql:quickload :lexter/test :silent t)

(defpackage #:lexter/bench-cpu-renderer
  (:use #:cl #:lexter/test #:lexter/unix-term))

(in-package #:lexter/bench-cpu-renderer)

(defparameter *fonts* '("../terminus-18n.pcf" "../unifont-17.0.04.pcf.gz")
  "The fonts measured: the fixtures' two.")

(defparameter *grids* '((80 24) (200 60))
  "The grids measured, as columns and rows.")

(defparameter *scales* '(1 2)
  "The pixel scales measured.")

(defparameter *frames* 20
  "The frames drawn in each run.")

(defun screen-bytes (cols rows)
  "Bytes that fill a screen of COLS by ROWS with printable characters in
eight colours on eight backgrounds, changing every seven columns, and leave
the cursor at row 5, column 5."
  (sb-ext:string-to-octets
   (with-output-to-string (out)
     (format out "~c[2J" #\Esc)
     (dotimes (row rows)
       (format out "~c[~d;1H" #\Esc (1+ row))
       (dotimes (col cols)
         (when (zerop (mod col 7))
           (format out "~c[~d;~dm" #\Esc (+ 30 (mod (+ row col) 8)) (+ 40 (mod (* row 3) 8))))
         (write-char (code-char (+ 33 (mod (+ (* row cols) col) 94))) out)))
     (format out "~c[0m~c[5;5H" #\Esc #\Esc))
   :external-format :utf-8))

(defun measure (thunk)
  "The least milliseconds per frame, over three runs of *FRAMES* calls of
THUNK, and the bytes allocated per frame in the last."
  (funcall thunk)
  (let ((best nil) (bytes 0))
    (dotimes (run 3)
      (sb-ext:gc :full t)
      (let ((consed (sb-ext:get-bytes-consed))
            (start (get-internal-real-time)))
        (dotimes (i *frames*)
          (funcall thunk))
        (let ((ms (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second *frames*)))
          (setf best (if best (min best ms) ms)
                bytes (/ (- (sb-ext:get-bytes-consed) consed) *frames*)))))
    (values best bytes)))

(defun font-name (font)
  (let ((name (file-namestring font)))
    (subseq name 0 (search ".pcf" name))))

(defun bench (font cols rows scale)
  (with-terminal-test-config (:font-path font :window nil :cols cols :rows rows
                              :pixel-scale scale :atlas-cols 256)
    (let* ((term *test-terminal*)
           (comp (unix-terminal-compositor term)))
      (replay-cells term (screen-bytes cols rows))
      (let* ((atlas (lexter/panes:compositor-atlas comp))
             (cell-w (lexter/atlas:atlas-cell-width atlas))
             (cell-h (lexter/atlas:atlas-cell-height atlas))
             (grid (lexter/panes:compositor-display comp))
             (store (lexter/panes:compositor-swatch-store comp))
             (palettes (lexter/panes:compositor-palette-store comp))
             (overlays (lexter/panes:compositor-overlays comp))
             (image (lexter/cpu-renderer:make-image (* cols cell-w scale) (* rows cell-h scale))))
        (format t "~&~15a ~3dx~2d  scale ~d" (font-name font) cols rows scale)
        (multiple-value-bind (ms bytes)
            (measure (lambda ()
                       (lexter/cpu-renderer:render-grid image grid atlas store palettes
                                                        :overlays overlays :scale scale)))
          (format t "  ~7,1f ms ~9:d B  ~5,1f ns/px" ms (round bytes)
                  (/ (* ms 1e6) (* cols rows cell-w cell-h))))
        (multiple-value-bind (ms bytes)
            (measure (lambda ()
                       (terminal-render-cpu term :image image :cache-palettes t)))
          (format t "  ~7,1f ms ~9:d B" ms (round bytes)))
        (multiple-value-bind (ms bytes)
            (measure (lambda () (terminal-render-cpu term)))
          (format t "  ~7,1f ms ~11:d B~%" ms (round bytes)))))))

(format t "~&~30a  ~34a ~21a ~a~%" "" "render-grid" "into an image" "fresh")
(dolist (font *fonts*)
  (dolist (grid *grids*)
    (dolist (scale *scales*)
      (bench font (first grid) (second grid) scale))))

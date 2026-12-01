;;;; tools/check-fixtures.lisp — Replay the fixtures in tests/fixtures/ and
;;;; check their cell checksums and, drawn by the CPU renderer, their pixel
;;;; checksums, on any machine; and, where there is a display, their pixels
;;;; drawn by the GPU as well, and the GPU's swatch and palette stores.
;;;;
;;;; Run from the repository's root. On the pinned driver, Mesa's llvmpipe
;;;; under a virtual X server:
;;;;
;;;;   xvfb-run -a -s "-screen 0 1024x768x24" \
;;;;     sbcl --non-interactive --load tools/check-fixtures.lisp
;;;;
;;;; In any setting, each font's atlas is first checked to give the CPU
;;;; renderer the same glyph pixels as the GPU's texture (LEXTER-D189), and
;;;; every fixture is replayed in a terminal with no window, its cell checksum
;;;; and the CPU renderer's pixel checksum each checked. Where there is a
;;;; display, every fixture is replayed again in a hidden window and drawn by
;;;; both renderers, whose images must be equal and match the literal
;;;; (LEXTER-D112); on a driver other than the pinned one, a difference is
;;;; reported as that driver's.
;;;;
;;;; When the renderers disagree, or an image misses its literal, the images
;;;; and the first cell in which they differ go to a function (LEXTER-D197):
;;;;
;;;;   sbcl --non-interactive --load tools/check-fixtures.lisp --write-pngs DIR
;;;;
;;;; writes the images to DIR as PNG files and prints the cell; or bind
;;;; CL-USER::*FIXTURE-DISAGREEMENT-FUNCTION*, before loading the tool, to a
;;;; function of (gpu cpu col row label). An image the tool has not got, and
;;;; the cell when the images do not differ, are NIL.
;;;;
;;;; The fixtures are .ptyb blobs (LEXTER-0010); the checksums are literals
;;;; here, kept apart from the blobs, two for each fixture in each font:
;;;;
;;;;   The cell checksum (LEXTER-D108), of the composed grid's records,
;;;;   normalised, and the palettes they draw in, computed in a terminal with
;;;;   no window. A change in it points to the parser, the handler, the model,
;;;;   the palettes, or composition.
;;;;
;;;;   The pixel checksum, of the frame drawn, taken on the pinned llvmpipe,
;;;;   which the CPU renderer reproduces. A change in it alone points to the
;;;;   atlas, the renderers, the shaders, or the uploads; renderers that
;;;;   disagree point to one of them. The windowed replay also checks that the
;;;;   grid it drew has the fixture's cell checksum.
;;;;
;;;; Step 7 of Phase 3 of the cell-model revision authored both on llvmpipe,
;;;; Mesa 20.3.5 with LLVM 11.0.1, under Xvfb (LEXTER-DRAFT-dense-cell-model).
;;;; The pixel checksums are those taken on an NVIDIA GL 4.6 driver through
;;;; Phase 2 and steps 1 to 6 of Phase 3, which llvmpipe reproduces, as its
;;;; shader is exact (LEXTER-D110). Step 3 of Phase 4 re-authored the cell
;;;; checksums (LEXTER-DRAFT-overlay-list-log): the cursor left the grid for
;;;; the overlay list, which the cell checksum now hashes after the records.
;;;; Every pixel checksum held, as the overlay's block cursor draws what the
;;;; interim cursor drew (LEXTER-D93). Phase 5 added the CPU renderer, which
;;;; reproduces every pixel checksum without re-authoring
;;;; (LEXTER-DRAFT-cpu-renderer-log). Each font replays the fixtures in
;;;; order and then in reverse, so that a checksum that depends on the fixture
;;;; before it is found, and after each windowed replay compares the GPU's
;;;; stores with their sources (LEXTER/TEST:CHECK-GPU-STORES).
;;;;
;;;; The fixtures:
;;;;
;;;;   colors   SGR 16-color, bold, 256-color and truecolor text, reverse
;;;;            video, cursor movement, and an erased line
;;;;   palette  OSC 4 palette changes, then text in the changed colors
;;;;   cjk      double-width ideographs among narrow text
;;;;   alt      the alternate screen entered and left
;;;;   many     2304 distinct swatches, more than one range holds
;;;;
;;;; Step 7 of Phase 4 added four fixtures of the overlay list's cursors
;;;; (LEXTER-DRAFT-overlay-list-log), written from byte streams, as the five
;;;; above were, with both checksums authored on the pinned llvmpipe:
;;;;
;;;;   underline      red text, the cursor moved back onto it, and DECSCUSR 4:
;;;;                  the underline cursor in the color of the text beneath
;;;;   bar-wide       ideographs, the cursor on the right half of one, and
;;;;                  DECSCUSR 6: the bar at the character's leading edge only
;;;;   block-wide     ideographs, the block cursor on the right half of one:
;;;;                  both halves copied with their slots exchanged
;;;;   reverse-blank  reversed invisible text, the cursor on it: a cell with no
;;;;                  glyphs, whose copy takes slot 0 as its background

(ql:quickload :lexter/test :silent t)

(defpackage #:lexter/fixtures
  (:use #:cl #:lexter/test #:lexter/unix-term))

(in-package #:lexter/fixtures)

(defparameter *pinned-renderer* "llvmpipe (LLVM 11.0.1, 256 bits)"
  "The GL renderer string of the driver the pixel checksums are authored on.")

(defparameter *pinned-version* "Mesa 20.3.5"
  "What the GL version string of the pinned driver contains.")

(defparameter *config* '(:cols 40 :rows 8 :pixel-scale 1 :atlas-cols 256)
  "The configuration every fixture is replayed in: a terminal of 40 columns by
8 rows at pixel scale 1, with an atlas of 256 columns, fixed so that glyph
positions do not depend on the GPU (LEXTER-D108).")

(defparameter *fonts*
  '(("../terminus-18n.pcf"
     ("colors" #xA1E195F145157711 #xF6B81E21B5962094)
     ("palette" #x2C84155ECE14D3F2 #x59BB514478D43E6C)
     ("cjk"     #x77B5F7C6ED7F1C95 #x26A2D3A202F76D9D)
     ("alt"     #x09B3B11DEA05F053 #x1E7393F293E8303D)
     ("many"    #xFAD8CE2CDAAF8C34 #xFF822E35378CA846)
     ("underline"     #x1B68AE04DCBC5425 #xEDA30205B6EE5BB5)
     ("bar-wide"      #x110FF106C83D13EE #x4CA42DFF7BDC1575)
     ("block-wide"    #x5D80CB444B6D77CA #xD6CA762563648BD5)
     ("reverse-blank" #x30B8E5FB7567FD92 #xCCB1AB2CCD066A25)
     ("truecolor"     #x8D776BF46AB62C2E #x15EADCAA3DA92B3E))
    ("../unifont-17.0.04.pcf.gz"
     ("colors"  #x1AE25EEFB5FE1BE9 #x1606A08F3D7D35BA)
     ("palette" #xBC7868D73F8EDBCC #x406471A041046D3D)
     ("cjk"     #x8FF5A6EA6DEE627C #xE04CD998C68F6774)
     ("alt"     #xDC1D92D5CDBBE171 #xF4D9A7010B64A71F)
     ("many"    #x784A1C7309E41A74 #xD790B48E4BBF36CD)
     ("underline"     #x369760CFCBED7436 #xE1ED8975461E9AAD)
     ("bar-wide"      #xDC80FFA08D53C4E5 #x4BEDD22FEE9E8A4F)
     ("block-wide"    #x07EC784686AE3974 #x1A22149114DDB6E7)
     ("reverse-blank" #x5E6432B0F058D971 #xFB3F7119721908A5)
     ("truecolor"     #x3825A8A3ED025C48 #x4B5EF16777BC8A2E))
    (("../terminus-font-4.49.1/ter-u32n.bdf" "../unifont-17.0.04.pcf.gz")
     ("colors"  #xA1E195F145157711 #x22EEC5951D692089)
     ("palette" #x2C84155ECE14D3F2 #xCB68DE7BC5CE63C0)
     ("cjk"     #x7A90D03FB68A1F80 #x8B5A23C06F665E39)
     ("alt"     #x09B3B11DEA05F053 #x2BEE5B77FECAEEBD)
     ("many"    #xFAD8CE2CDAAF8C34 #x90A76E7DBE9DB91D)
     ("underline"     #x1B68AE04DCBC5425 #xA1E7107EFAEBD2D5)
     ("bar-wide"      #x19687882D50584AA #x887B522C80A05D5F)
     ("block-wide"    #x72CAAB770568C383 #xB4230D323A02677F)
     ("reverse-blank" #x30B8E5FB7567FD92 #xA7E08C58D5F493CF)
     ("truecolor"     #x18DA9A92FF6453AF #xD4C9627FC1F29906)))
  "For each font, the path of its file, or a list of paths, a chain whose
fonts of smaller cells are enlarged to the first's (LEXTER-DRAFT-multi-scale-fonts-D1),
and, for each fixture, its name, its cell checksum, and its pixel checksum,
in the configuration *CONFIG*.")

(defun %load-font (path)
  (if (search ".bdf" path :test #'char-equal)
      (lexter/pcf:load-bdf path)
      (lexter/pcf:load-pcf path)))

(defun chain-fonts (spec)
  "The fonts of SPEC, a font's path or a list of them, loaded."
  (mapcar #'%load-font (if (listp spec) spec (list spec))))

(defun chain-name (spec)
  "SPEC's name for the report: its fonts' names, joined by a plus."
  (format nil "~{~a~^+~}" (mapcar #'pathname-name (if (listp spec) spec (list spec)))))

(defun fixture-path (name)
  (format nil "tests/fixtures/~a.ptyb" name))

(defun orders (fixtures)
  (list fixtures (reverse fixtures)))

(defun config-terminal ()
  "The cell's width and height in image pixels, at the configuration's scale,
of the terminal being replayed."
  (let ((cfg (terminal-config-plist *test-terminal*)))
    (values (* (getf cfg :cell-width) (getf cfg :pixel-scale))
            (* (getf cfg :cell-height) (getf cfg :pixel-scale)))))

;;; --------------------------------------------------------------------------
;;; Disagreements (LEXTER-D197)
;;; --------------------------------------------------------------------------
;;;
;;; When the two renderers draw a fixture differently, or an image misses its
;;; literal, a function is given the GPU's image, the CPU renderer's image,
;;; the column and row of the first cell in which they differ, and a label
;;; naming the font and the fixture. An image the tool has not got is NIL, as
;;; is the cell when the images do not differ. The function is the one bound
;;; to CL-USER::*FIXTURE-DISAGREEMENT-FUNCTION* before the tool is loaded, or
;;; the provided PNG-WRITER when the tool is run with --write-pngs DIR; the
;;; flag wins. Without either the tool only reports.

(defvar cl-user::*fixture-disagreement-function* nil
  "A function of (gpu cpu col row label) that the fixtures' tool calls when the
renderers disagree, or an image misses its literal (LEXTER-D197).")

(defun write-png (image path)
  "Write IMAGE, (height width 3) bytes, to PATH as a PNG file."
  (ql:quickload :zpng :silent t)
  (let* ((height (array-dimension image 0))
         (width (array-dimension image 1))
         (png (make-instance (find-symbol "PNG" "ZPNG") :width width :height height
                                                        :color-type :truecolor))
         (data (funcall (find-symbol "DATA-ARRAY" "ZPNG") png)))
    (dotimes (y height)
      (dotimes (x width)
        (dotimes (k 3)
          (setf (aref data y x k) (aref image y x k)))))
    (funcall (find-symbol "WRITE-PNG" "ZPNG") png path)
    path))

(defun png-writer (directory)
  "A function for disagreements that writes the images it is given to
DIRECTORY as LABEL-gpu.png and LABEL-cpu.png, and prints their paths and the
first cell in which they differ."
  (let ((directory (uiop:ensure-directory-pathname directory)))
    (ensure-directories-exist directory)
    (lambda (gpu cpu col row label)
      (loop :for (image which) :in (list (list gpu "gpu") (list cpu "cpu"))
            :when image
              :do (format t "~&Wrote ~a~%"
                          (write-png image (merge-pathnames (format nil "~a-~a.png" label which)
                                                            directory))))
      (if col
          (format t "~&~a: the images first differ in cell ~d,~d~%" label col row)
          (format t "~&~a: no second image to compare~%" label)))))

(defun disagreement-function ()
  (let ((flag (member "--write-pngs" sb-ext:*posix-argv* :test #'string=)))
    (cond ((second flag) (png-writer (second flag)))
          (t cl-user::*fixture-disagreement-function*))))

(defun disagree (format-control &rest arguments)
  "Hand the images to the disagreement function, if there is one, and signal
the error FORMAT-CONTROL and ARGUMENTS describe. ARGUMENTS begin with the GPU's
image, the CPU renderer's, the cell's column and row, and the label."
  (destructuring-bind (gpu cpu col row label &rest more) arguments
    (let ((function (disagreement-function)))
      (when function
        (funcall function gpu cpu col row label)))
    (apply #'error format-control label col row more)))

;;; --------------------------------------------------------------------------
;;; The checks
;;; --------------------------------------------------------------------------

(defun check-cells (font fixtures)
  "Replay FIXTURES with FONT in a terminal with no window, in order and then in
reverse, checking each cell checksum and, drawn by the CPU renderer, each
pixel checksum (LEXTER-D112)."
  (with-terminal-test-config (:fonts (chain-fonts font) :window nil
                              :cols (getf *config* :cols) :rows (getf *config* :rows)
                              :pixel-scale (getf *config* :pixel-scale)
                              :atlas-cols (getf *config* :atlas-cols))
    (dolist (order (orders fixtures))
      (loop :for (name cells pixels) :in order
            :for label := (format nil "~a-~a" (chain-name font) name)
            :do (test-cells (fixture-path name) cells)
                (let ((cpu (terminal-render-cpu *test-terminal*)))
                  (unless (= pixels (fnv1a-64 cpu))
                    (disagree "~a: the CPU renderer's pixel checksum is #x~*~*~16,'0X, ~
                               not #x~16,'0X."
                              nil cpu nil nil label (fnv1a-64 cpu) pixels)))
                (format t "~&~a ~8a cells  #x~16,'0X  pixels #x~16,'0X (CPU)~%"
                        (chain-name font) name cells pixels)))))

(defun pinned-p (renderer version)
  (and (string= renderer *pinned-renderer*) (search *pinned-version* version)))

(defun check-pixels (font fixtures)
  "Replay FIXTURES with FONT in a hidden window, in order and then in reverse,
drawing each on the GPU and with the CPU renderer: the two images must be
equal, and equal to the fixture's pixel checksum, and the grid drawn must have
its cell checksum (LEXTER-D112); the GPU's stores are checked too. On a driver
other than the pinned one, a difference is reported as that driver's."
  (with-terminal-test-config (:fonts (chain-fonts font)
                              :cols (getf *config* :cols) :rows (getf *config* :rows)
                              :pixel-scale (getf *config* :pixel-scale)
                              :atlas-cols (getf *config* :atlas-cols))
    (multiple-value-bind (renderer version) (renderer-description)
      (let ((pinned (pinned-p renderer version))
            (driver (format nil "~a, ~a" renderer version)))
        (format t "~&Renderer: ~a~:[ (not the pinned driver)~;~]~%" driver pinned)
        (multiple-value-bind (cell-w cell-h) (config-terminal)
          (dolist (order (orders fixtures))
            (loop :for (name cells pixels) :in order
                  :for label := (format nil "~a-~a" (chain-name font) name)
                  :do (let* ((gpu (replay-blob *test-terminal* (read-blob (fixture-path name))))
                             (drawn-cells (terminal-cell-checksum *test-terminal*))
                             (cpu (terminal-render-cpu *test-terminal*)))
                        (unless (= cells drawn-cells)
                          (error "~a: the grid drawn has the cell checksum #x~16,'0X, not ~
                                  #x~16,'0X." label drawn-cells cells))
                        (multiple-value-bind (x y) (first-difference gpu cpu)
                          (when x
                            (disagree "~a: in cell ~d,~d the GPU (~a~:[, not the pinned ~
                                       driver~;~]) and the CPU renderer first differ."
                                      gpu cpu (floor x cell-w) (floor y cell-h) label
                                      driver pinned)))
                        (unless (= pixels (fnv1a-64 gpu))
                          (disagree "~a: both renderers draw the pixel checksum ~
                                     #x~*~*~16,'0X, not #x~16,'0X."
                                    gpu cpu nil nil label (fnv1a-64 gpu) pixels)))
                      (format t "~&~a ~8a pixels #x~16,'0X (GPU and CPU)  ~d swatches match ~
                                 the GPU~%"
                              (chain-name font) name pixels (check-gpu-stores)))))))))

(defun check-glyphs (font)
  "Check that the packing of FONT's atlas, in the fixtures' column count, gives
the CPU renderer the ink the GPU's texture holds at every pixel
(LEXTER/TEST:CHECK-GLYPH-PIXELS, LEXTER-D189)."
  (let ((atlas (lexter/atlas:pack-atlas (chain-fonts font)
                                        :cols (getf *config* :atlas-cols))))
    (format t "~&~a glyph pixels: ~d agree with the texture~%"
            (chain-name font) (check-glyph-pixels atlas))))

(dolist (entry *fonts*)
  (check-glyphs (first entry)))

(dolist (entry *fonts*)
  (check-cells (first entry) (rest entry)))
(format t "~&All cell checksums, and the CPU renderer's pixel checksums, match.~%")

(let ((display (uiop:getenv "DISPLAY")))
  (if (and display (plusp (length display)))
      (progn
        (dolist (entry *fonts*)
          (check-pixels (first entry) (rest entry)))
        (format t "~&All pixel fixtures match, on the GPU and the CPU renderer.~%"))
      (format t "~&No display: the GPU's pixels not checked. Run under ~
                 xvfb-run for the pinned llvmpipe.~%")))

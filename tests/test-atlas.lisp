;;;; tests/test-atlas.lisp — Packing the glyph atlas, and its reserved positions.
;;;;
;;;; Pure: fonts are built in memory and atlases packed with PACK-ATLAS; no GL
;;;; context, no files. The packing tests hold now
;;;; (LEXTER-DRAFT-cell-model-revision-D22); the reserved positions are
;;;; LEXTER-O28's repair (LEXTER-D89), and fail until Phase 1 lands it.

(in-package #:lexter-tests)
(in-suite atlas)

(defun font-codepoints (font)
  "The codepoints FONT covers."
  (loop :for cp :being :the :hash-keys :of (lexter/pcf:bitmap-font-encoding font)
        :collect cp))

;;; ------------------------------------------------------------
;;; Packing without GL
;;; ------------------------------------------------------------

(def-test pack-atlas-needs-no-gl ()
  "An atlas is packed from a font chain with no GL context, and has no texture
until it is uploaded."
  (let ((atlas (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16)))
    (is (= 0 (lexter/atlas:atlas-texture-id atlas)))
    (is (= 16 (lexter/atlas:atlas-cols atlas)))))

(def-test pack-atlas-covers-every-codepoint ()
  "Every codepoint of the font chain has a glyph in the packed atlas."
  (let* ((font (make-test-font))
         (atlas (lexter/atlas:pack-atlas (list font) :cols 16)))
    (dolist (cp (font-codepoints font))
      (is-true (lexter/atlas:atlas-glyph-index atlas cp)
               "U+~4,'0X has no glyph" cp))))

(def-test pack-atlas-is-deterministic ()
  "Packing the same font chain with the same column count gives every codepoint
the same position, so positions do not depend on the machine."
  (let* ((font (make-test-font))
         (a (lexter/atlas:pack-atlas (list font) :cols 16))
         (b (lexter/atlas:pack-atlas (list font) :cols 16)))
    (dolist (cp (font-codepoints font))
      (is (eql (lexter/atlas:atlas-glyph-index a cp)
               (lexter/atlas:atlas-glyph-index b cp))))))

(def-test pack-atlas-first-font-wins ()
  "Where two fonts of the chain cover a codepoint, the atlas holds the first
font's glyph."
  (let* ((font-a (make-test-font :narrow '(#x41) :wide '()))
         (font-b (make-test-font :narrow '(#x41 #x42) :wide '()))
         (atlas (lexter/atlas:pack-atlas (list font-a font-b) :cols 16))
         (pixels (lexter/atlas::atlas-position-pixels atlas)))
    (is (eq (aref (lexter/pcf:bitmap-font-bitmaps font-a) 0)
            (gethash (glyph atlas #x41) pixels)))))

(def-test pack-atlas-keeps-wide-glyph-on-one-row ()
  "A double-width glyph takes two adjacent columns of one atlas row, moving to
the next row rather than straddling the edge."
  (let* ((cols 3)
         (atlas (lexter/atlas:pack-atlas
                 (list (make-test-font :narrow '(#x41 #x42) :wide '(#x4E00)))
                 :cols cols))
         (position (glyph atlas #x4E00)))
    (is-true (lexter/atlas:atlas-glyph-wide-p atlas position))
    (is (<= (mod position cols) (- cols 2)))))

(def-test pack-atlas-rejects-mixed-cell-sizes ()
  "LEXTER-DRAFT-multi-scale-fonts-D1: a font chain cannot be packed when a
font's cell is not the first font's divided by one integer on both axes: a
cell of another width, a cell enlarged by different integers across and
down, and a cell larger than the first font's."
  (signals error
    (lexter/atlas:pack-atlas (list (make-test-font)
                                   (make-test-font :cell-width 5))
                             :cols 16))
  (signals error
    (lexter/atlas:pack-atlas (list (make-test-font :cell-width 8 :cell-height 12)
                                   (make-test-font :cell-width 4 :cell-height 12))
                             :cols 16))
  (signals error
    (lexter/atlas:pack-atlas (list (make-test-font)
                                   (make-test-font :cell-width 8 :cell-height 12))
                             :cols 16)))

(defun scaled-test-pixels (codepoint width height scale)
  "The test glyph of CODEPOINT, WIDTH by HEIGHT, enlarged SCALE times by
repeating each pixel."
  (let ((small (%test-glyph-pixels codepoint width height))
        (big (make-array (* width height scale scale) :element-type '(unsigned-byte 8))))
    (dotimes (y (* height scale) big)
      (dotimes (x (* width scale))
        (setf (aref big (+ (* y width scale) x))
              (aref small (+ (* (floor y scale) width) (floor x scale))))))))

(def-test a-font-of-smaller-cells-is-enlarged-to-the-chain-s ()
  "LEXTER-DRAFT-multi-scale-fonts-D1: a font whose cell, doubled on both
axes, is the first font's joins the chain enlarged two times, each pixel
repeated, its narrow glyphs filling one cell and its wide ones two; the
first font's glyph is kept for a codepoint both cover."
  (let* ((primary (make-test-font :narrow '(#x41) :wide '() :cell-width 8 :cell-height 12))
         (fallback (make-test-font :narrow '(#x41 #x42) :wide '(#x4E00)))
         (atlas (lexter/atlas:pack-atlas (list primary fallback) :cols 16)))
    (is (= 8 (lexter/atlas:atlas-cell-width atlas)))
    (is (= 12 (lexter/atlas:atlas-cell-height atlas)))
    (is (equalp (%test-glyph-pixels #x41 8 12)
                (lexter/atlas:glyph-pixels atlas (glyph atlas #x41))))
    (is (equalp (scaled-test-pixels #x42 4 6 2)
                (lexter/atlas:glyph-pixels atlas (glyph atlas #x42))))
    (let ((position (glyph atlas #x4E00)))
      (is-true (lexter/atlas:atlas-glyph-wide-p atlas position))
      (multiple-value-bind (pixels stride) (lexter/atlas:glyph-pixels atlas position)
        (is (= 16 stride))
        (is (equalp (scaled-test-pixels #x4E00 8 6 2) pixels))))))

(def-test add-cursor-glyphs-to-packed-atlas-needs-no-gl ()
  "Cursor glyphs are added to an atlas that has only been packed without
uploading a texture."
  (let ((atlas (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16)))
    (finishes (lexter/atlas:add-cursor-glyphs atlas))
    (is (= 0 (lexter/atlas:atlas-texture-id atlas)))))

(def-test atlas-columns-fit-the-texture-limit ()
  "The column count chosen for a font chain keeps the atlas no wider than the
GPU's maximum texture size allows."
  (let* ((fonts (list (make-test-font)))
         (cols (lexter/atlas:atlas-columns-for fonts 64)))
    (is (<= 2 cols (floor 64 *test-cell-width*)))))

;;; ------------------------------------------------------------
;;; Reserved positions  (LEXTER-O28, LEXTER-D89)
;;; ------------------------------------------------------------

(def-test font-glyphs-begin-at-position-64 ()
  "LEXTER-O28: atlas positions 0-63 are reserved for the empty glyph and the
generated glyphs, so every glyph of a font is packed at position 64 or above."
  (let* ((font (make-test-font))
         (atlas (make-test-atlas :fonts (list font))))
    (dolist (cp (font-codepoints font))
      (is (<= 64 (glyph atlas cp))
          "U+~4,'0X is packed at position ~d" cp (glyph atlas cp)))))

(def-test generated-glyphs-are-named-beyond-unicode ()
  "LEXTER-O28: the cursor glyphs take positions 1-4 and are named
0x110001-0x110004, beyond Unicode, so that no host can print one and no font
can displace one; nothing is keyed by the private-use codepoints."
  (let ((atlas (make-test-atlas)))
    (loop :for k :from 1 :to 4
          :do (is (eql k (lexter/atlas:atlas-glyph-index atlas (+ #x110000 k)))
                  "generated glyph ~d" k))
    (dolist (cp '(#xE000 #xE001 #xE002))
      (is (null (lexter/atlas:atlas-glyph-index atlas cp))
          "U+~4,'0X is keyed in the atlas" cp))))

;;; ------------------------------------------------------------
;;; Generated glyphs  (LEXTER-D89, LEXTER-DRAFT-cell-model-revision-D23)
;;; ------------------------------------------------------------

(def-test generated-glyphs-take-their-reserved-positions ()
  "The empty glyph, the four cursor glyphs, the replacement glyph, and the
\"no glyph\" glyph take positions 0 to 6; the empty glyph has no ink, and the
replacement glyph and the \"no glyph\" glyph differ from each other."
  (let* ((atlas (make-test-atlas))
         (pixels (lexter/atlas::atlas-position-pixels atlas)))
    (loop :for name :in (list lexter/atlas:+empty-glyph+ lexter/atlas:+cursor-block-glyph+
                              lexter/atlas:+cursor-underline-glyph+ lexter/atlas:+cursor-bar-glyph+
                              lexter/atlas:+cursor-outline-glyph+ lexter/atlas:+replacement-glyph+
                              lexter/atlas:+no-glyph-glyph+)
          :for position :from 0
          :do (is (eql position (lexter/atlas:atlas-glyph-index atlas name))))
    (is-true (every #'zerop (gethash 0 pixels)))
    (is-false (equalp (gethash 5 pixels) (gethash 6 pixels)))
    (is-true (some #'plusp (gethash 6 pixels)))))

(def-test the-single-underline-is-line-glyph-9 ()
  "The single underline is generated at atlas position 9, line style 0 with
the underline flag, named 0x110009 beyond Unicode: rows of ink just below the
baseline, across the whole cell, and nothing above it (LEXTER-D89)."
  (let* ((atlas (make-test-atlas))
         (pixels (atlas-pixels atlas 9))
         (width *test-cell-width*)
         (ascent (1- *test-cell-height*)))
    (is (= 9 (lexter/atlas:line-glyph-position 0 1)))
    (is (eql 9 (lexter/atlas:atlas-glyph-index atlas lexter/atlas:+underline-glyph+)))
    (is-true (every #'plusp (subseq pixels (* ascent width) (* (1+ ascent) width))))
    (is-true (every #'zerop (subseq pixels 0 (* ascent width))))))

;;; ------------------------------------------------------------
;;; Fitting glyphs to widths  (LEXTER-D117)
;;; ------------------------------------------------------------

(defun inked-pixels (width height inked)
  "A WIDTH-by-HEIGHT bitmap with ink at each (column . row) of INKED."
  (let ((pixels (make-array (* width height) :element-type '(unsigned-byte 8)
                                             :initial-element 0)))
    (loop :for (col . row) :in inked
          :do (setf (aref pixels (+ (* row width) col)) 255))
    pixels))

(defun make-font-of (glyphs &key (cell-width *test-cell-width*) (cell-height *test-cell-height*))
  "A font in memory of GLYPHS, each (codepoint pixels wide-p)."
  (let ((bitmaps (make-array (length glyphs)))
        (encoding (make-hash-table))
        (wide-glyphs (make-hash-table)))
    (loop :for (cp pixels wide-p) :in glyphs
          :for index :from 0
          :do (setf (aref bitmaps index) pixels
                    (gethash cp encoding) index)
              (when wide-p (setf (gethash index wide-glyphs) t)))
    (lexter/pcf::make-bitmap-font :cell-width cell-width :cell-height cell-height
                                  :ascent (1- cell-height) :glyph-count (length glyphs)
                                  :bitmaps bitmaps :encoding encoding
                                  :wide-glyphs wide-glyphs)))

(defun atlas-pixels (atlas position)
  "The pixels the atlas keeps at POSITION."
  (gethash position (lexter/atlas::atlas-position-pixels atlas)))

(def-test narrow-glyph-is-centred-in-a-wide-entry ()
  "A character of width 2 whose only glyph is narrow is drawn from a wide entry
holding the glyph centred, from column cell-width / 2."
  (let* ((w *test-cell-width*) (h *test-cell-height*)
         (atlas (lexter/atlas:pack-atlas
                 (list (make-font-of (list (list #x4E00 (inked-pixels w h '((0 . 0))) nil))))
                 :cols 16))
         (position (lexter/atlas:atlas-glyph-index atlas #x4E00 2)))
    (is-true (lexter/atlas:atlas-glyph-wide-p atlas position))
    (is (= 255 (aref (atlas-pixels atlas position) (floor w 2))))
    (is (= 1 (count 255 (atlas-pixels atlas position))))))

(def-test wide-glyph-with-narrow-ink-is-cropped-to-its-ink ()
  "A character of width 1 whose only glyph is wide, with ink that fits one
cell, is drawn from a narrow entry: the window of one cell centred on the ink."
  (let* ((w *test-cell-width*) (h *test-cell-height*)
         (glyph (inked-pixels (* 2 w) h '((3 . 1) (4 . 1))))
         (atlas (lexter/atlas:pack-atlas (list (make-font-of (list (list #x03B1 glyph t))))
                                         :cols 16))
         (position (lexter/atlas:atlas-glyph-index atlas #x03B1 1)))
    (is-false (lexter/atlas:atlas-glyph-wide-p atlas position))
    (is (equalp (inked-pixels w h '((1 . 1) (2 . 1))) (atlas-pixels atlas position)))))

(def-test wide-glyph-with-wide-ink-draws-the-replacement-glyph ()
  "A character of width 1 whose only glyph is wide, with ink wider than one
cell, is drawn as the replacement glyph, not as a fragment."
  (let* ((w *test-cell-width*) (h *test-cell-height*)
         (glyph (inked-pixels (* 2 w) h '((0 . 0) (7 . 0))))
         (atlas (lexter/atlas:pack-atlas (list (make-font-of (list (list #x03B1 glyph t))))
                                         :cols 16)))
    (is (= lexter/atlas:+replacement-glyph-position+
           (lexter/atlas:atlas-glyph-index atlas #x03B1 1)))))

(def-test chain-supplies-a-glyph-of-the-right-width ()
  "When the first font's glyph has the wrong width, the first font in the chain
whose glyph has the right width supplies it, unchanged."
  (let* ((w *test-cell-width*) (h *test-cell-height*)
         (narrow (inked-pixels w h '((0 . 0))))
         (atlas (lexter/atlas:pack-atlas
                 (list (make-font-of (list (list #x03B1 (inked-pixels (* 2 w) h '((0 . 0) (7 . 0))) t)))
                       (make-font-of (list (list #x03B1 narrow nil))))
                 :cols 16)))
    (is (eq narrow (atlas-pixels atlas (lexter/atlas:atlas-glyph-index atlas #x03B1 1))))))

(def-test natural-glyph-is-kept-for-writers-that-ask-no-width ()
  "Asked for no width, the atlas gives the glyph of the first font that covers
the character, at its natural width, as Lexter's own writers draw it."
  (let* ((w *test-cell-width*) (h *test-cell-height*)
         (atlas (lexter/atlas:pack-atlas
                 (list (make-font-of (list (list #x03B1 (inked-pixels (* 2 w) h '((3 . 1))) t))))
                 :cols 16)))
    (is-true (lexter/atlas:atlas-glyph-wide-p atlas (lexter/atlas:atlas-glyph-index atlas #x03B1)))
    (is-false (lexter/atlas:atlas-glyph-wide-p atlas (lexter/atlas:atlas-glyph-index atlas #x03B1 1)))))

(def-test fitting-follows-the-width-policy ()
  "An atlas packed for a policy that makes ambiguous characters wide fits a
narrow glyph of an ambiguous character to two columns."
  (let* ((w *test-cell-width*) (h *test-cell-height*)
         (atlas (lexter/atlas:pack-atlas
                 (list (make-font-of (list (list #x03B1 (inked-pixels w h '((0 . 0))) nil))))
                 :cols 16
                 :width-policy (lexter/width:make-width-policy :ambiguous-width 2))))
    (is-true (lexter/atlas:atlas-glyph-wide-p atlas (lexter/atlas:atlas-glyph-index atlas #x03B1 2)))))

(def-test the-outlined-block-has-halves-for-a-wide-character ()
  "The outlined block's halves take positions 7 and 8, named 0x110007 and
0x110008: the left half has the cell's top, bottom, and left edges and no
right edge, the right half its top, bottom, and right edges and no left edge,
so that side by side they draw one box around two cells
(LEXTER-DRAFT-cell-model-D20)."
  (let* ((atlas (make-test-atlas))
         (w *test-cell-width*)
         (h *test-cell-height*))
    (is (= 7 (lexter/atlas:atlas-glyph-index atlas lexter/atlas:+cursor-outline-left-glyph+)))
    (is (= 8 (lexter/atlas:atlas-glyph-index atlas lexter/atlas:+cursor-outline-right-glyph+)))
    (flet ((ink (position col row) (plusp (aref (atlas-pixels atlas position) (+ (* row w) col)))))
      (let ((middle (floor h 2)))
        (is-true (ink 7 0 middle))
        (is-false (ink 7 (1- w) middle))
        (is-true (ink 8 (1- w) middle))
        (is-false (ink 8 0 middle))
        (dolist (position '(7 8))
          (is-true (every (lambda (col) (and (ink position col 0) (ink position col (1- h))))
                          (loop :for c :below w :collect c))
                   "position ~d's top and bottom edges" position))))))

;;; ------------------------------------------------------------
;;; Glyph pixels without GL  (LEXTER-0030, LEXTER-D189)
;;; ------------------------------------------------------------

(def-test the-packing-gives-the-ink-the-texture-holds ()
  "LEXTER-D189: the CPU renderer reads each glyph's pixels from the packing by
its atlas position, and at every pixel of every cell of the texture the GPU
samples, glyph or empty, and in atlases of several column counts, it finds
the same ink."
  (dolist (cols '(16 3 2))
    (let ((atlas (make-test-atlas :cols cols)))
      (is (= (* (lexter/atlas:atlas-cols atlas) (lexter/atlas:atlas-rows atlas)
                *test-cell-width* *test-cell-height*)
             (lexter/test:check-glyph-pixels atlas))
          "an atlas of ~d columns" cols))))

(def-test the-right-half-of-a-wide-glyph-is-read-one-cell-along ()
  "The right half of a double-width character names the position after its
glyph's (LEXTER-D126); the packing keeps the glyph at its first position, two
cells wide, so the position after reads the same pixels from one cell along."
  (let* ((atlas (make-test-atlas))
         (position (glyph atlas #x4E00)))
    (multiple-value-bind (left left-stride left-offset) (lexter/atlas:glyph-pixels atlas position)
      (multiple-value-bind (right right-stride right-offset)
          (lexter/atlas:glyph-pixels atlas (1+ position))
        (is (eq left right))
        (is (= (* 2 *test-cell-width*) left-stride right-stride))
        (is (equal (list 0 *test-cell-width*) (list left-offset right-offset)))))))

(def-test a-position-with-no-glyph-has-no-ink ()
  "An atlas position that holds no glyph, as reserved position 63 holds none,
has no ink at any pixel."
  (let ((atlas (make-test-atlas)))
    (multiple-value-bind (pixels stride offset) (lexter/atlas:glyph-pixels atlas 63)
      (is (null pixels))
      (is (zerop (lexter/atlas:glyph-ink pixels stride offset 0 0))))))

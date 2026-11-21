;;;; tests/test-overlays.lisp — The overlay list, without GL.
;;;;
;;;; Pure: overlay lists, grids, and atlases in memory. They cover the overlay
;;;; instance of LEXTER-D93, a record followed by its placement, the list that
;;;; holds instances in drawing order, and the cursors made from the cells
;;;; beneath them: the block cursor's exchanged copy and the cursor glyphs.

(in-package #:lexter-tests)
(in-suite overlays)

(defparameter *cursor-g* 103 "The atlas position of the letter g in these instances.")

(defun instance-octets (&rest bytes)
  "A 48-byte overlay instance holding BYTES, then zeros."
  (let ((v (make-array lexter/manifests:+overlay-bytes+ :element-type '(unsigned-byte 8)
                                                         :initial-element 0)))
    (replace v bytes)
    v))

(defun instance-at (index &optional (list *overlays*))
  "The 48 bytes of overlay instance INDEX of LIST."
  (let ((start (* index lexter/manifests:+overlay-bytes+)))
    (subseq (lexter/overlays:overlay-list-instances list)
            start (+ start lexter/manifests:+overlay-bytes+))))

(defun instance-record (index &optional (list *overlays*))
  "The record of overlay instance INDEX of LIST, as a plist of its fields."
  (lexter/manifests:read-plain-record
   (lexter/manifests:overlay-record (lexter/overlays:overlay-list-instances list) index) 0))

(defun instance-placement (index &optional (list *overlays*))
  "The placement of overlay instance INDEX of LIST, as a plist."
  (lexter/manifests:read-overlay-placement (lexter/overlays:overlay-list-instances list) index))

(def-test a-block-cursor-over-the-underlined-g ()
  "The architecture's worked record of a block cursor over the underlined g,
byte for byte: the cell's record with its background slot and its topmost
layer's ink slot exchanged, 1 and 0, placed at the cell's column and row, in
cells, drawing its background (LEXTER-D93)."
  (with-clean-overlays ()
    (lexter/grid:write-text-record *grid* 3 1 :glyph *cursor-g* :swatch #x1234
                                              :palette-slot 7 :underline-glyph 9)
    (is (equal '(0) (lexter/overlays:add-block-cursor *overlays* *grid* 3 1)))
    (is (equalp (instance-octets 0 #x0A 0 0  #x34 #x12 7 1  *cursor-g* 0 0 0  9 0 0 0
                                 0 0 0 0  0 0 0 0  0 0 0 0  0 0 0 0
                                 3 0 1 0  2 0 0 0)
                (instance-at 0)))))

(def-test a-block-cursor-over-an-empty-cell-shows-the-other-background ()
  "A block cursor over a cell with no layers takes slot 1 as its background
when the cell's is slot 0, and slot 0 otherwise, so that it shows on a
reversed blank cell too (LEXTER-D93)."
  (with-clean-overlays ()
    (lexter/grid:write-text-record *grid* 0 0 :swatch 5)
    (lexter/grid:write-text-record *grid* 1 0 :swatch 5 :background-slot 1)
    (lexter/overlays:add-block-cursor *overlays* *grid* 0 0)
    (lexter/overlays:add-block-cursor *overlays* *grid* 1 0)
    (is (= 1 (getf (instance-record 0) :background-slot)))
    (is (= 0 (getf (instance-record 1) :background-slot)))))

(def-test a-block-cursor-keeps-the-cell-s-other-layers-and-its-blink ()
  "A block cursor exchanges only the topmost layer's ink slot, so a red SGR 58
underline beneath the text keeps its colour, and the copy keeps the cell's
blink flag, so the text under the cursor blinks with its neighbours
(LEXTER-D93)."
  (with-clean-overlays ()
    (lexter/manifests:write-plain-record (lexter/grid:display-grid-records *grid*)
                                         (lexter/grid:cell-index *grid* 2 0)
      :glyph-count 2 :blink 1 :swatch 4
      :g0 (:glyph 9 :ink-slot 2) :g1 (:glyph *cursor-g* :ink-slot 1))
    (lexter/overlays:add-block-cursor *overlays* *grid* 2 0)
    (let ((record (instance-record 0)))
      (is (= 1 (getf record :blink)))
      (is (= 1 (getf record :background-slot)))
      (is (= 2 (getf (getf record :g0) :ink-slot)))
      (is (= 0 (getf (getf record :g1) :ink-slot))))))

(def-test a-cursor-covers-both-halves-of-a-wide-character ()
  "A cursor on either half of a double-width character is an instance for
each half, at its own column, each a copy of its half, so the pair still
matches under the cursor (LEXTER-D93, LEXTER-D126)."
  (with-clean-overlays ()
    (lexter/surface:put-char *grid* 1 0 (code-char #x4E00))
    (dolist (col '(1 2))
      (lexter/overlays:clear-overlay-list *overlays*)
      (is (equal '(0 1) (lexter/overlays:add-block-cursor *overlays* *grid* col 0)))
      (is (equal '(1 0) (list (getf (instance-placement 0) :x) (getf (instance-placement 0) :y))))
      (is (= 2 (getf (instance-placement 1) :x)))
      (is (= 0 (getf (instance-record 0) :right-half)))
      (is (= 1 (getf (instance-record 1) :right-half))))))

(def-test a-glyph-cursor-draws-no-background ()
  "An underline cursor is an instance of a plain cell whose one layer is the
underline cursor glyph, at atlas position 2, drawing no background so the
cell beneath shows, in the palette slot of the cell beneath (LEXTER-D93,
LEXTER-D89)."
  (with-clean-overlays ()
    (lexter/grid:write-text-record *grid* 4 1 :glyph *cursor-g* :palette-slot 3)
    (let ((glyph (lexter/overlays:cursor-glyph *atlas* :underline)))
      (is (= 2 glyph))
      (lexter/overlays:add-glyph-cursor *overlays* *grid* 4 1 glyph :swatch 6 :ink-slot 1)
      (let ((record (instance-record 0)))
        (is (= 1 (getf record :glyph-count)))
        (is (= glyph (getf (getf record :g0) :glyph)))
        (is (= 6 (getf record :swatch)))
        (is (= 3 (getf record :palette-slot))))
      (is (= 0 (getf (instance-placement 0) :draws-background))))
    (is (equal '(1 3 4) (mapcar (lambda (style) (lexter/overlays:cursor-glyph *atlas* style))
                                '(:block :bar :hollow))))))

(def-test an-instance-placed-in-pixels-keeps-its-signed-position ()
  "An instance may be placed in the font's pixels, at a signed position, so it
can sit partly beyond the grid's edge (LEXTER-D93, LEXTER-D146); a position
beyond 16 bits is refused."
  (with-clean-overlays ()
    (let ((records (lexter/manifests:make-record-array 1)))
      (lexter/overlays:add-record-overlay *overlays* records 0 -5 37 :unit :pixels)
      (is (equal '(:x -5 :y 37 :unit :pixels :draws-background 0) (instance-placement 0)))
      (signals error (lexter/overlays:add-record-overlay *overlays* records 0 40000 0)))))

(def-test the-list-grows-and-clears ()
  "An overlay list grows as instances are added, keeping those it holds in
order, and once cleared starts again from an instance of zeros, so nothing of
an earlier frame's instances is left in a new one."
  (with-clean-overlays ()
    (lexter/grid:write-text-record *grid* 0 0 :glyph *cursor-g* :swatch 9)
    (dotimes (i 20)
      (lexter/overlays:add-block-cursor *overlays* *grid* 0 0))
    (is (= 20 (lexter/overlays:overlay-list-count *overlays*)))
    (is (equalp (instance-at 0) (instance-at 19)))
    (lexter/overlays:clear-overlay-list *overlays*)
    (is (= 0 (lexter/overlays:overlay-list-count *overlays*)))
    (lexter/overlays:add-record-overlay *overlays* (lexter/manifests:make-record-array 1) 0 0 0)
    (is (equalp (instance-octets) (instance-at 0)))))

(def-test an-instance-reports-the-invariants-it-breaks ()
  "An overlay instance breaks the invariants of its record, as a record in the
grid would, and those of its placement, whose reserved bits and words are
zero (LEXTER-D93, LEXTER-D130)."
  (with-clean-overlays ()
    (let ((records (lexter/manifests:make-record-array 1)))
      (lexter/overlays:add-record-overlay *overlays* records 0 0 0)
      (let ((instances (lexter/overlays:overlay-list-instances *overlays*)))
        (is (null (lexter/manifests:overlay-invariant-violations instances 0)))
        (setf (aref instances 41) 1)
        (is (equal '(:placement-reserved)
                   (lexter/manifests:overlay-invariant-violations instances 0)))
        (setf (aref instances 41) 0
              (aref instances 1) 7)
        (is (member :glyph-count (lexter/manifests:overlay-invariant-violations instances 0)))))))

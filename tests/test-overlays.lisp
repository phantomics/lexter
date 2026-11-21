;;;; tests/test-overlays.lisp — The overlay list, without GL.
;;;;
;;;; Pure: overlay lists, grids, and atlases in memory. They cover the overlay
;;;; instance of LEXTER-D93, a record followed by its placement, the list that
;;;; holds instances in drawing order, and the cursors made from the cells
;;;; beneath them: the block cursor's exchanged copy and the cursor glyphs.

(in-package #:lexter-tests)
(in-suite overlays)

(defparameter *cursor-g* 103 "The atlas position of the letter g in these instances.")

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
    (let ((glyph (lexter/overlays:cursor-glyph :underline)))
      (is (= 2 glyph))
      (lexter/overlays:add-glyph-cursor *overlays* *grid* 4 1 glyph :swatch 6 :ink-slot 1)
      (let ((record (instance-record 0)))
        (is (= 1 (getf record :glyph-count)))
        (is (= glyph (getf (getf record :g0) :glyph)))
        (is (= 6 (getf record :swatch)))
        (is (= 3 (getf record :palette-slot))))
      (is (= 0 (getf (instance-placement 0) :draws-background))))
    (is (equal '(1 3 4) (mapcar #'lexter/overlays:cursor-glyph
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

;;; ------------------------------------------------------------
;;; Cursors from screens  (LEXTER-D93, LEXTER-D144)
;;; ------------------------------------------------------------

(defun screen-cursor (&key (focused t) (blink-on t) (list (lexter/overlays:make-overlay-list)))
  "Flush *SCREEN*'s dirty rows into *GRID*, as a frame does, and add its cursor
to LIST, which is returned."
  (lexter/model:flush-to-display *screen* *grid* :atlas *atlas*)
  (lexter/model:add-screen-cursor *screen* *grid* list :focused focused :blink-on blink-on)
  list)

(defun cursor-glyphs (list)
  "The glyph of each instance of LIST, in order."
  (loop :for i :below (lexter/overlays:overlay-list-count list)
        :collect (getf (getf (instance-record i list) :g0) :glyph)))

(def-test the-screen-s-cursor-is-a-copy-of-its-cell-over-the-grid ()
  "A screen's block cursor is an overlay instance copying its cell, the
background slot and the topmost layer's ink slot exchanged past an underline
mask; the grid's record is left as the text built it (LEXTER-D93,
LEXTER-D105)."
  (with-clean-terminal ()
    (feed (csi "4m") "A")
    (lexter/model:set-cursor-position *screen* 0 0)
    (let ((list (screen-cursor)))
      (is (= 1 (lexter/overlays:overlay-list-count list)))
      (is (= 1 (getf (instance-record 0 list) :background-slot)))
      (is (= 0 (getf (getf (instance-record 0 list) :g0) :ink-slot)))
      (is (= 2 (getf (instance-record 0 list) :glyph-count)))
      (is (= 1 (getf (instance-placement 0 list) :draws-background)))
      (is (= 0 (getf (grid-record *grid* 0 0) :background-slot))))))

(def-test the-cursor-s-row-is-not-built-again-at-each-frame ()
  "The cursor no longer rebuilds its row at every flush: once its row is
built, flushing again with nothing written leaves the row's change stamp as
it was, so that nothing is uploaded for a resting cursor (LEXTER-D113)."
  (with-clean-terminal ()
    (feed "AB")
    (screen-cursor)
    (let ((stamp (lexter/grid:row-stamp *grid* 0)))
      (screen-cursor)
      (screen-cursor)
      (is (= stamp (lexter/grid:row-stamp *grid* 0))))))

(def-test no-cursor-is-drawn-hidden-scrolled-back-or-in-its-off-phase ()
  "No cursor instance is made while the cursor is hidden by DECTCEM, while
its blink phase is off for a blinking cursor, or while the view is scrolled
back into the history; a steady cursor ignores the blink phase."
  (with-clean-terminal (:rows 2)
    (lexter/model:set-cursor-visible *screen* nil)
    (is (= 0 (lexter/overlays:overlay-list-count (screen-cursor))))
    (lexter/model:set-cursor-visible *screen* t)
    (is (= 1 (lexter/overlays:overlay-list-count (screen-cursor :blink-on nil))))
    (lexter/model:set-cursor-blink *screen* t)
    (is (= 0 (lexter/overlays:overlay-list-count (screen-cursor :blink-on nil))))
    (is (= 1 (lexter/overlays:overlay-list-count (screen-cursor :blink-on t))))
    (feed (format nil "a~c~cb~c~cc~c~c" #\Return #\Newline #\Return #\Newline #\Return #\Newline))
    (lexter/model:set-scrollback-viewport *screen* 1)
    (is (= 0 (lexter/overlays:overlay-list-count (screen-cursor))))))

(def-test a-cursor-without-focus-is-the-hollow-block-and-never-blinks ()
  "LEXTER-D144: a pane without focus draws the outlined block, drawing no
background, whatever its style, and in either blink phase."
  (with-clean-terminal ()
    (lexter/model:set-cursor-style *screen* :bar)
    (lexter/model:set-cursor-blink *screen* t)
    (let ((list (screen-cursor :focused nil :blink-on nil)))
      (is (equal '(4) (cursor-glyphs list)))
      (is (= 0 (getf (instance-placement 0 list) :draws-background))))))

(def-test each-style-covers-a-wide-character-as-it-should ()
  "Over a double-width character the underline is drawn in both cells, the
bar in the left cell alone at the character's leading edge, and the hollow
block as its two halves, generated glyphs 7 and 8, one box around both cells
(LEXTER-D93, LEXTER-DRAFT-cell-model-D20)."
  (with-clean-terminal ()
    (write-wide 2 0)
    (lexter/model:set-cursor-position *screen* 3 0)
    (flet ((style-glyphs (style &rest keys)
             (lexter/model:set-cursor-style *screen* style)
             (let ((list (apply #'screen-cursor keys)))
               (list (cursor-glyphs list)
                     (loop :for i :below (lexter/overlays:overlay-list-count list)
                           :collect (getf (instance-placement i list) :x))))))
      (is (equal '((2 2) (2 3)) (style-glyphs :underline)))
      (is (equal '((3) (2)) (style-glyphs :bar)))
      (is (equal '((7 8) (2 3)) (style-glyphs :block :focused nil))))))

(def-test a-glyph-cursor-takes-the-colour-of-the-text-beneath ()
  "LEXTER-O86: a glyph cursor is drawn in the cell's own swatch and its
topmost layer's ink slot, so reverse video gives it the text's colour there,
slot 0; over an empty cell it takes slot 1, the foreground."
  (with-clean-terminal ()
    (lexter/model:set-cursor-style *screen* :underline)
    (feed (csi "31m") "A" (csi "7m") "B")
    (screen-cursor)
    (flet ((cursor-at (col)
             (lexter/model:set-cursor-position *screen* col 0)
             (let ((record (instance-record 0 (screen-cursor))))
               (list (getf record :swatch) (getf (getf record :g0) :ink-slot)))))
      (is (equal (list (grid-swatch *grid* 0 0) 1) (cursor-at 0)))
      (is (equal (list (grid-swatch *grid* 1 0) 0) (cursor-at 1)))
      (is (= 1 (second (cursor-at 5)))))))

;;; ------------------------------------------------------------
;;; The compositor's list  (LEXTER-DRAFT-overlay-list-log-D1)
;;; ------------------------------------------------------------

(defmacro with-clean-two-pane-compositor ((left right) &body body)
  "Run BODY with LEFT and RIGHT bound to two terminal panes, side by side,
without PTYs, in a compositor without a window, RIGHT focused; release them
afterwards."
  `(let* ((,left (make-instance 'lexter/panes:uterm-pane :col 0 :width 6 :height 2))
          (,right (make-instance 'lexter/panes:uterm-pane :col 6 :width 6 :height 2))
          (ws (make-instance 'lexter/panes:workspace :panes (list ,left ,right)))
          (comp (lexter/panes:make-paned-compositor :workspaces (list ws)
                                                    :fonts (list (make-test-font))
                                                    :cols 12 :rows 2 :atlas-cols 16
                                                    :headless t)))
     (declare (ignorable ,left ,right))
     (unwind-protect
          (progn
            (lexter/panes:compositor-initialize-windowless comp)
            (setf (lexter/panes:workspace-focus-index ws) 1)
            (flet ((compose ()
                     (lexter/panes:compositor-compose comp)
                     (lexter/panes:compositor-overlays comp)))
              ,@body))
       (lexter/unix-term:gui-destroy comp))))

(def-test the-focused-pane-s-cursor-is-drawn-last ()
  "The compositor builds one list from its panes at each frame: the other
panes first, in workspace order, with the hollow block, then the focused
pane's cursor last, so that it is drawn over any neighbour
(LEXTER-DRAFT-overlay-list-log-D1, LEXTER-D144)."
  (with-clean-two-pane-compositor (left right)
    (let ((list (compose)))
      (is (= 2 (lexter/overlays:overlay-list-count list)))
      (is (equal '(0 6) (list (getf (instance-placement 0 list) :x)
                              (getf (instance-placement 1 list) :x))))
      (is (= 4 (getf (getf (instance-record 0 list) :g0) :glyph)))
      (is (= 1 (getf (instance-placement 1 list) :draws-background))))))

(def-test a-window-without-focus-shows-every-cursor-hollow ()
  "LEXTER-D144: the focused pane has the focus only while its window does; in
a window that has lost it, every pane's cursor is the hollow block."
  (with-clean-two-pane-compositor (left right)
    (setf (lexter/panes:compositor-window-focused comp) nil)
    (is (equal '(4 4) (cursor-glyphs (compose))))))

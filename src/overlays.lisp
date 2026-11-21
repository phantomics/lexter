(in-package #:lexter/overlays)

;;;; The overlay list (LEXTER-D105, LEXTER-D93).
;;;;
;;;; What moves or lasts a moment, such as cursors and highlights, is drawn
;;;; from a list of overlay instances over the composed grid, in list order,
;;;; and never written into the grid (LEXTER-D115). An instance is a record
;;;; followed by its placement, 48 bytes, held in an overlay array
;;;; (src/manifests.lisp). The compositor builds one list at each frame, from
;;;; the instances each pane reports, in the panes' order, then chrome's, with
;;;; the focused pane's cursor last (LEXTER-O84).
;;;;
;;;; The functions below make instances without GL: the block cursor's copy
;;;; of the cell beneath it, and the instances of cursor glyphs, one for each
;;;; cell a character covers.

;;; --------------------------------------------------------------------------
;;; The list
;;; --------------------------------------------------------------------------

(defstruct (overlay-list (:constructor %make-overlay-list))
  "Overlay instances in drawing order: the first COUNT instances of an overlay
   array, which grows as instances are added."
  (instances (make-overlay-array 8) :type overlay-array)
  (count 0 :type fixnum))

(defun make-overlay-list (&key (capacity 8))
  "An empty overlay list with room for CAPACITY instances before it grows."
  (%make-overlay-list :instances (make-overlay-array (max 1 capacity))))

(defun clear-overlay-list (list)
  "Empty LIST, keeping its array for the instances added next. Returns LIST."
  (setf (overlay-list-count list) 0)
  list)

(defun %reserve-overlay (list)
  "The index of a new instance at the end of LIST, of zeros, growing its array
   when it is full."
  (let* ((index (overlay-list-count list))
         (instances (overlay-list-instances list)))
    (when (= index (overlay-array-count instances))
      (let ((grown (make-overlay-array (* 2 (max 1 index)))))
        (replace grown instances)
        (setf (overlay-list-instances list) grown
              instances grown)))
    (fill instances 0 :start (* index +overlay-bytes+) :end (* (1+ index) +overlay-bytes+))
    (setf (overlay-list-count list) (1+ index))
    index))

(defun %check-position (x y)
  (check-type x (signed-byte 16))
  (check-type y (signed-byte 16)))

(defun add-record-overlay (list records index x y &key (unit :cells) draws-background)
  "Add to LIST an instance of record INDEX of RECORDS, placed at X, Y in UNIT,
   :CELLS or :PIXELS, the font's pixels (LEXTER-D146), drawing its background
   when DRAWS-BACKGROUND is true. Returns the instance's index."
  (%check-position x y)
  (let ((overlay (%reserve-overlay list)))
    (copy-record-to-overlay records index (overlay-list-instances list) overlay)
    (write-overlay-placement (overlay-list-instances list) overlay
                             :x x :y y :unit unit
                             :draws-background (if draws-background 1 0))
    overlay))

;;; --------------------------------------------------------------------------
;;; Cursors
;;; --------------------------------------------------------------------------

(defun cursor-cells (grid col row)
  "The columns of ROW of GRID that a cursor at COL covers: both halves of a
   double-width character, whichever half COL is, and otherwise COL alone
   (LEXTER-D93)."
  (cond ((and (continuation-p grid col row) (plusp col))
         (list (1- col) col))
        ((and (wide-left-p grid col row) (< (1+ col) (display-grid-cols grid)))
         (list col (1+ col)))
        (t (list col))))

(defun exchange-for-cursor (records index)
  "Make record INDEX of RECORDS the block cursor's copy of itself
   (LEXTER-D93): its background slot exchanged with its topmost layer's ink
   slot; or, with no layer, its background slot made 1 if it was 0, and 0
   otherwise. Its other fields, the blink flag among them, are kept."
  (let ((top (and (eq (record-format records index) :plain)
                  (record-topmost-layer records index)))
        (background (read-record-common records index :background-slot)))
    (if top
        (let ((ink (record-ink-slot records index top)))
          (setf (record-ink-slot records index top) background)
          (patch-record-common records index :background-slot ink))
        (patch-record-common records index :background-slot (if (zerop background) 1 0)))
    index))

(defun add-block-cursor (list grid col row)
  "Add to LIST the block cursor over the cell at COL, ROW of GRID: for each
   cell the character there covers, an instance that draws its background,
   whose record is the cell's, exchanged as EXCHANGE-FOR-CURSOR has it
   (LEXTER-D93). Returns the instances' indices."
  (let ((copy (make-record-array 1))
        (records (display-grid-records grid)))
    (loop :for c :in (cursor-cells grid col row)
          :do (copy-records records (cell-index grid c row) copy 0 1)
              (exchange-for-cursor copy 0)
          :collect (add-record-overlay list copy 0 c row :draws-background t))))

(defun cursor-glyph (atlas style)
  "The atlas position of the cursor glyph of STYLE, :BLOCK, :UNDERLINE, :BAR,
   or :HOLLOW, the outlined block, in ATLAS (LEXTER-D89)."
  (atlas-glyph-index atlas (ecase style
                             (:block +cursor-block-glyph+)
                             (:underline +cursor-underline-glyph+)
                             (:bar +cursor-bar-glyph+)
                             (:hollow +cursor-outline-glyph+))))

(defun add-glyph-cursor (list grid col row glyph &key (swatch 0) (ink-slot 1) palette-slot)
  "Add to LIST a cursor drawn as GLYPH, an atlas position, over the cell at
   COL, ROW of GRID: for each cell the character there covers, an instance of
   a plain cell whose one layer is GLYPH in INK-SLOT of SWATCH, drawing no
   background, so that the cell beneath shows (LEXTER-D93). PALETTE-SLOT is
   the cell's own unless it is given, so that SWATCH is read in the palette
   the cell is drawn in. Returns the instances' indices."
  (let ((copy (make-record-array 1))
        (slot (or palette-slot
                  (read-record-common (display-grid-records grid) (cell-index grid col row)
                                      :palette-slot))))
    (write-plain-record copy 0
      :glyph-count 1 :swatch swatch :palette-slot slot
      :g0 (:glyph glyph :ink-slot ink-slot))
    (loop :for c :in (cursor-cells grid col row)
          :collect (add-record-overlay list copy 0 c row))))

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
  (let ((top (record-topmost-layer records index))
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

(defun cursor-glyph (style)
  "The atlas position of the cursor glyph of STYLE, :BLOCK, :UNDERLINE, :BAR,
   :HOLLOW, the outlined block, or :HOLLOW-LEFT and :HOLLOW-RIGHT, its halves
   over a double-width character. Generated glyph K lies at position K in
   every atlas (LEXTER-D89, LEXTER-DRAFT-cell-model-D20), so no atlas is
   needed to find it."
  (- (ecase style
       (:block +cursor-block-glyph+)
       (:underline +cursor-underline-glyph+)
       (:bar +cursor-bar-glyph+)
       (:hollow +cursor-outline-glyph+)
       (:hollow-left +cursor-outline-left-glyph+)
       (:hollow-right +cursor-outline-right-glyph+))
     +generated-glyph-base+))

(defun add-glyph-cursor (list grid col row glyph &key (swatch 0) (ink-slot 1) palette-slot
                                                     colors (cells (cursor-cells grid col row)))
  "Add to LIST a cursor drawn as GLYPH, an atlas position, over the cell at
   COL, ROW of GRID: for each cell the character there covers, an instance of
   a plain cell whose one layer is GLYPH in INK-SLOT of SWATCH, drawing no
   background, so that the cell beneath shows (LEXTER-D93). PALETTE-SLOT is
   the cell's own unless it is given, so that SWATCH is read in the palette
   the cell is drawn in. With COLORS, a list of four colors #xRRGGBB, the
   instance is of the inline-color format, its slots those colors, as an
   inline-color cell beneath it has them (LEXTER-D82). CELLS, the columns of
   ROW to draw it in, are those the character covers unless they are given.
   Returns the instances' indices."
  (let ((copy (make-record-array 1))
        (slot (or palette-slot
                  (read-record-common (display-grid-records grid) (cell-index grid col row)
                                      :palette-slot))))
    (if colors
        (flet ((c (i shift) (ldb (byte 8 shift) (nth i colors))))
          (write-inline-record copy 0
            :glyph-count 1 :palette-slot slot
            :g0 (:glyph glyph :ink-slot ink-slot)
            :c0 (:red (c 0 16) :green (c 0 8) :blue (c 0 0))
            :c1 (:red (c 1 16) :green (c 1 8) :blue (c 1 0))
            :c2 (:red (c 2 16) :green (c 2 8) :blue (c 2 0))
            :c3 (:red (c 3 16) :green (c 3 8) :blue (c 3 0))))
        (write-plain-record copy 0
          :glyph-count 1 :swatch swatch :palette-slot slot
          :g0 (:glyph glyph :ink-slot ink-slot)))
    (loop :for c :in cells
          :collect (add-record-overlay list copy 0 c row))))

(defun cursor-color (grid col row)
  "The swatch, ink slot, and palette slot a glyph cursor at COL, ROW of GRID
   is drawn in: those of the text beneath it, the topmost layer's ink slot in
   the cell's own swatch, or slot 1, the foreground, in a cell with no layer
   (LEXTER-O86); and, when that cell is of the inline-color format, a fourth
   value, its slots' colors as a list (LEXTER-D82). The cell is the left
   half of a double-width character."
  (let* ((records (display-grid-records grid))
         (index (cell-index grid (first (cursor-cells grid col row)) row))
         (top (record-topmost-layer records index)))
    (multiple-value-bind (swatch palette-slot)
        (read-record-common records index :swatch :palette-slot)
      (values swatch (if top (record-ink-slot records index top) 1) palette-slot
              (and (eq (record-format records index) :inline-colors)
                   (multiple-value-list (inline-colors-of records index)))))))

(defun tile-cell-p (grid col row)
  "True when the cell at COL, ROW of GRID draws a tile: a record of the tile
   format with a bottom or a top tile (LEXTER-D91), or one any of whose
   layers is a tile glyph of GRID's atlas (LEXTER-DRAFT-glyph-tiles-D6)."
  (let* ((atlas (display-grid-atlas grid))
         (records (display-grid-records grid))
         (index (cell-index grid col row)))
    (or (and (eq (record-format records index) :tiles)
             (multiple-value-bind (bottom top)
                 (read-tile-record* records index (:bottom :tile) (:top :tile))
               (or (plusp bottom) (plusp top))))
        (let ((top (and atlas (record-topmost-layer records index))))
          (and top
               (loop :for i :from 0 :to top
                     :thereis (atlas-tile-glyph-p atlas (record-glyph records index i))))))))

(defun add-cursor (list grid col row style)
  "Add to LIST the cursor of STYLE over the cell at COL, ROW of GRID
   (LEXTER-D93):
   - :BLOCK, the block cursor's exchanged copy of each cell the character
     covers, or over a tile's cell the outlined block, so that no tile's
     colors are exchanged (LEXTER-O45, LEXTER-DRAFT-glyph-tiles-D6);
   - :UNDERLINE, the underline glyph in each cell it covers;
   - :BAR, the bar glyph in its first cell alone, at the character's leading
     edge;
   - :HOLLOW, the outlined block, or over a double-width character its two
     halves, one box around both cells (LEXTER-DRAFT-cell-model-D20).
   Glyph cursors take the color of the text beneath them (CURSOR-COLOR) and
   draw no background. Returns the instances' indices."
  (when (and (eq style :block)
             (some (lambda (c) (tile-cell-p grid c row)) (cursor-cells grid col row)))
    (setf style :hollow))
  (if (eq style :block)
      (add-block-cursor list grid col row)
      (let ((cells (cursor-cells grid col row)))
        (multiple-value-bind (swatch ink-slot palette-slot colors) (cursor-color grid col row)
          (flet ((glyph-at (c glyph-style)
                   (first (add-glyph-cursor list grid c row (cursor-glyph glyph-style)
                                            :swatch swatch :ink-slot ink-slot
                                            :palette-slot palette-slot :colors colors
                                            :cells (list c)))))
            (ecase style
              (:underline (mapcar (lambda (c) (glyph-at c :underline)) cells))
              (:bar (list (glyph-at (first cells) :bar)))
              (:hollow (if (rest cells)
                           (list (glyph-at (first cells) :hollow-left)
                                 (glyph-at (second cells) :hollow-right))
                           (list (glyph-at (first cells) :hollow))))))))))

;;; --------------------------------------------------------------------------
;;; Highlights (LEXTER-D142, LEXTER-O88)
;;; --------------------------------------------------------------------------

(defun highlight-columns (grid start-col start-row end-col end-row row left right)
  "The first and last columns of ROW of GRID that a run of cells from
   START-COL, START-ROW to END-COL, END-ROW covers, wrapping between the
   columns LEFT and RIGHT, or NIL when it covers none of ROW. A double-width
   character half inside the run is taken whole."
  (when (<= start-row row end-row)
    (let ((from (max left (if (= row start-row) start-col left)))
          (to (min right (if (= row end-row) end-col right))))
      (when (<= from to)
        (when (and (plusp from) (continuation-p grid from row))
          (decf from))
        (when (and (< (1+ to) (display-grid-cols grid)) (wide-left-p grid to row))
          (incf to))
        (values from to)))))

(defun add-highlight (list grid start-col start-row end-col end-row
                      &key (swatch 0) (palette-slot 0) (left 0)
                           (right (1- (display-grid-cols grid))))
  "Add to LIST a highlight over the run of cells of GRID from START-COL,
   START-ROW to END-COL, END-ROW, in either order, wrapping from RIGHT to
   LEFT at each row's end: a double-width character half inside it is taken
   whole (LEXTER-D142). Each cell is two instances: a fill in the background,
   slot 0, of SWATCH in PALETTE-SLOT, drawing its background, then a copy of
   the cell drawing its glyphs alone, so that the text keeps its own colors
   over the fill (LEXTER-O88); a cell with no glyphs is the fill alone.
   Returns the instances' indices."
  (when (or (> start-row end-row) (and (= start-row end-row) (> start-col end-col)))
    (rotatef start-col end-col)
    (rotatef start-row end-row))
  (let ((fill (make-record-array 1))
        (copy (make-record-array 1))
        (records (display-grid-records grid))
        (indices '()))
    (write-plain-record fill 0 :swatch swatch :palette-slot palette-slot)
    (loop :for row :from (max 0 start-row) :to end-row
          :do (multiple-value-bind (from to)
                  (highlight-columns grid start-col start-row end-col end-row row left right)
                (when from
                  (loop :for col :from from :to to
                        :for index := (cell-index grid col row)
                        :do (push (add-record-overlay list fill 0 col row :draws-background t)
                                  indices)
                            (when (record-topmost-layer records index)
                              (copy-records records index copy 0 1)
                              (push (add-record-overlay list copy 0 col row) indices))))))
    (nreverse indices)))

;;; --------------------------------------------------------------------------
;;; Temporary blinking (LEXTER-D147, LEXTER-D148)
;;; --------------------------------------------------------------------------

(defun cursor-phase-on-p (since interval timeout)
  "True when a blinking cursor is shown, SINCE seconds after its pane's last
   activity: once TIMEOUT seconds have passed it rests, shown; before then it
   is shown in the even intervals of INTERVAL seconds, the first of them
   beginning at the activity, so that activity faster than INTERVAL keeps it
   shown (LEXTER-D147). A TIMEOUT of 0 blinks for ever. The phase is the
   cursor's own, apart from blinking text's steady clock (LEXTER-D148)."
  (cond ((minusp since) t)
        ((and (plusp timeout) (>= since timeout)) t)
        (t (evenp (floor since interval)))))

(defun cursor-phase-change-in (since interval timeout)
  "The seconds until a blinking cursor's phase next changes, SINCE seconds
   after its pane's last activity, by CURSOR-PHASE-ON-P's rule; NIL when it
   has come to rest. The time it rests at is counted as a change, though the
   cursor may be shown already (LEXTER-DRAFT-frame-pacing-D3)."
  (cond ((minusp since) (- since))
        ((and (plusp timeout) (>= since timeout)) nil)
        (t (let ((next (* interval (1+ (floor since interval)))))
             (- (if (plusp timeout) (min next timeout) next) since)))))

;;; --------------------------------------------------------------------------
;;; Damage (LEXTER-D145)
;;; --------------------------------------------------------------------------
;;;
;;; A reader that redraws only what changed, as partial redraw will, keeps the
;;; overlay list it last took, and compares the list it takes now with it. An
;;; instance in one and not the other, byte for byte, has been added, moved,
;;; removed, or changed, and damages the rows beneath it; an instance in both
;;; damages nothing, wherever it stands in the list, since the list is built
;;; afresh at each frame and its instances have no identity but their bytes.
;;; Each reader keeps its own copy, as each keeps the stamps it took
;;; (LEXTER-D113).

(defstruct (overlay-damage-state (:constructor make-overlay-damage-state ()))
  "What a reader last took of an overlay list: a copy of its instances."
  (instances (make-overlay-array 0) :type overlay-array))

(defun %instance-key (instances index)
  (subseq instances (* index +overlay-bytes+) (* (1+ index) +overlay-bytes+)))

(defun %instance-rows (key rows cell-height)
  "The first and last of ROWS rows of a grid of cells CELL-HEIGHT pixels high
   that the instance whose bytes are KEY covers, or NIL when it covers none."
  (let ((instances (make-overlay-array 1)))
    (replace instances key)
    (destructuring-bind (&key (y 0) (unit :cells) &allow-other-keys)
        (read-overlay-placement instances 0)
      (multiple-value-bind (top bottom)
          (if (eq unit :cells)
              (values y y)
              (values (floor y cell-height) (floor (+ y cell-height -1) cell-height)))
        (let ((first (max 0 top))
              (last (min (1- rows) bottom)))
          (when (<= first last)
            (values first last)))))))

(defun plan-overlay-damage (list state rows cell-height)
  "The rows of a grid of ROWS rows, its cells CELL-HEIGHT pixels high, that
   the overlay list LIST damages for a reader that last took what STATE
   holds, as a list of spans (first-row count): the rows beneath every
   instance in one list and not the other, byte for byte, counting repeats,
   so that an instance added, moved, removed, or changed damages the rows
   under its old and new places, and one merely standing elsewhere in the
   list damages none (LEXTER-D145). An instance placed in pixels damages
   every row it overlaps, and rows beyond the grid are not counted. STATE is
   updated to hold LIST as taken."
  (let* ((old (overlay-damage-state-instances state))
         (count (overlay-list-count list))
         (new (overlay-list-instances list))
         (unmatched (make-hash-table :test 'equalp))
         (damaged (make-array rows :element-type 'bit :initial-element 0)))
    ;; Each old instance, counted; each new one cancels one of its equals
    (dotimes (i (overlay-array-count old))
      (incf (gethash (%instance-key old i) unmatched 0)))
    (flet ((damage (key)
             (multiple-value-bind (first last) (%instance-rows key rows cell-height)
               (when first
                 (fill damaged 1 :start first :end (1+ last))))))
      (dotimes (i count)
        (let ((key (%instance-key new i)))
          (if (plusp (gethash key unmatched 0))
              (decf (gethash key unmatched))
              (damage key))))
      (maphash (lambda (key n) (when (plusp n) (damage key))) unmatched))
    (setf (overlay-damage-state-instances state)
          (subseq new 0 (* count +overlay-bytes+)))
    (let ((spans '()) (start nil))
      (dotimes (row rows)
        (cond ((and (= 1 (bit damaged row)) (null start)) (setf start row))
              ((and (= 0 (bit damaged row)) start)
               (push (list start (- row start)) spans)
               (setf start nil))))
      (when start (push (list start (- rows start)) spans))
      (nreverse spans))))

;;;; tests/test-tiles.lisp — Tiles drawn as one-bit glyphs.
;;;;
;;;; Pure: tile sets built in memory and packed with a test font into an atlas
;;;; without GL, written through the API, and drawn by the CPU renderer. They
;;;; cover the tile sets of LEXTER-DRAFT-glyph-tiles: their fitting to the
;;;; atlas's cells by an integer scale and slicing (LEXTER-O51), their glyphs
;;;; named beyond Unicode in a run of positions after the fonts', the layer of
;;;; each color, the stand-ins their cells hold as text, the outlined cursor
;;;; over them (LEXTER-O45), and the reading of tile sheets.

(in-package #:lexter-tests)
(in-suite tiles)

(defun tile-from-rows (&rest rows)
  "A tile's pixels from ROWS, strings of the digits 0-3, one a pixel."
  (map '(vector (unsigned-byte 8)) #'digit-char-p (apply #'concatenate 'string rows)))

(defparameter *test-tile-rows*
  '(("0123" "1230" "2301")
    ("1100" "1100" "1100")
    ("0000" "0000" "0000"))
  "The test tiles, 4 by 3 pixels: tile 0 of all four values, tile 1 of one
color in its left half, and tile 2 blank. In the test font's cells of 4 by 6
they are enlarged two times, to two cells across and one down.")

(defun make-test-tile-set (&rest keys)
  "A tile set of *TEST-TILE-ROWS*, its tiles standing in as # and ., the third
by default, made with KEYS as MAKE-TILE-SET takes them."
  (apply #'lexter/atlas:make-tile-set
         (mapcar (lambda (rows) (apply #'tile-from-rows rows)) *test-tile-rows*)
         (append keys (list :width 4 :height 3 :stand-ins "#."))))

(defvar *tile-set* nil "The tile set WITH-CLEAN-TILES packs.")

(defmacro with-clean-tiles ((&key (cols 6) (rows 2)) &body body)
  "Run BODY with *TILE-SET* bound to a fresh test tile set, *ATLAS* to an
atlas of the test font and the tile set packed after it, *GRID* to a display
grid of COLS by ROWS in it, *STORE* to a fresh swatch store, *SWATCH* to a
swatch of palette colors 1, 2, 3, and 4, *PALETTES* to a palette store of two
slots, and *OVERLAYS* to an empty overlay list."
  `(let* ((*tile-set* (make-test-tile-set))
          (*atlas* (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16
                                            :tile-sets (list *tile-set*)))
          (*grid* (lexter/grid:make-display-grid :cols ,cols :rows ,rows :atlas *atlas*))
          (*store* (lexter/swatches:make-swatch-store))
          (*swatch* (lexter/swatches:intern-swatch
                     (lexter/swatches:swatch-store-display-table *store*) 1 2 3 4))
          (*palettes* (lexter/cpu-renderer:make-palette-store :slots 2))
          (*overlays* (lexter/overlays:make-overlay-list)))
     ,@body))

(defun tile-cell-layers (col row)
  "The layers of the record at COL, ROW of *GRID*, each its glyph and ink slot."
  (let ((record (grid-record *grid* col row)))
    (loop :for key :in '(:g0 :g1 :g2 :g3 :g4 :g5)
          :repeat (getf record :glyph-count)
          :collect (list (getf (getf record key) :glyph) (getf (getf record key) :ink-slot)))))

;;; ------------------------------------------------------------
;;; Fitting
;;; ------------------------------------------------------------

(def-test a-tile-set-takes-the-smallest-scale-that-makes-whole-cells ()
  "LEXTER-O51, LEXTER-DRAFT-glyph-tiles-D2: a tile set given no scale is
enlarged by the smallest integer that makes its tile a whole number of cells
on both axes, and a scale given is kept when it does so: tiles of 4 by 3 in
cells of 4 by 6 take scale 2, two cells across and one down, or, at scale 4,
four across and two down."
  (is (equal '(2 2 1) (multiple-value-list (lexter/atlas:tile-set-fit (make-test-tile-set) 4 6))))
  (is (equal '(4 4 2) (multiple-value-list
                       (lexter/atlas:tile-set-fit (make-test-tile-set :scale 4) 4 6))))
  (is (equal '(1 2 1) (multiple-value-list (lexter/atlas:tile-set-fit (make-test-tile-set) 2 3)))))

(def-test a-tile-set-that-no-whole-scale-fits-is-refused ()
  "LEXTER-O51, LEXTER-DRAFT-glyph-tiles-D2: a tile set is refused when the
scale given leaves a fraction of a cell, or when no scale up to
+MAX-TILE-SCALE+ makes its tile whole cells; packing an atlas with it fails
too."
  (signals error (lexter/atlas:tile-set-fit (make-test-tile-set :scale 3) 4 6))
  (signals error (lexter/atlas:tile-set-fit (make-test-tile-set) 5 7))
  (signals error (lexter/atlas:pack-atlas (list (make-test-font :cell-width 5 :cell-height 7))
                                          :cols 16 :tile-sets (list (make-test-tile-set)))))

(def-test a-tile-set-rejects-tiles-it-cannot-hold ()
  "LEXTER-DRAFT-glyph-tiles: a tile set refuses a tile whose pixels are not
its width by its height, or that has a value beyond 0-3."
  (signals error (lexter/atlas:make-tile-set (list (tile-from-rows "012")) :width 4 :height 1))
  (signals error (lexter/atlas:make-tile-set (list (vector 0 1 2 4)) :width 4 :height 1)))

(def-test a-tile-s-stand-in-is-given-by-a-sequence-or-an-alist ()
  "LEXTER-DRAFT-glyph-tiles-D5: a tile set's stand-ins are given as a
sequence, the Nth tile's Nth, or as an alist of tile numbers and characters;
a tile neither names stands in as a space."
  (let ((by-sequence (make-test-tile-set))
        (by-alist (lexter/atlas:make-tile-set
                   (mapcar (lambda (rows) (apply #'tile-from-rows rows)) *test-tile-rows*)
                   :width 4 :height 3 :stand-ins '((2 . #\~) (0 . #x40)))))
    (is (equal '(#x23 #x2E #x20) (loop :for i :below 3 :collect (lexter/atlas:tile-stand-in by-sequence i))))
    (is (equal '(#x40 #x20 #x7E) (loop :for i :below 3 :collect (lexter/atlas:tile-stand-in by-alist i))))))

;;; ------------------------------------------------------------
;;; Packing
;;; ------------------------------------------------------------

(def-test tile-glyphs-follow-the-fonts-glyphs-named-beyond-unicode ()
  "LEXTER-DRAFT-glyph-tiles-D1: a tile set's glyphs are packed after the
fonts' glyphs, in a run of positions of their own, one for each color of each
cell of each tile that has ink there, named from +TILE-NAME-BASE+ upward; the
fonts' glyphs keep the positions they have in an atlas packed without tiles."
  (with-clean-tiles ()
    (let ((plain (make-test-atlas :cursor-glyphs nil)))
      (is (= 7 (- (lexter/atlas:atlas-tile-end *atlas*) (lexter/atlas:atlas-tile-start *atlas*))))
      (dolist (codepoint '(#x41 #x42 #x20 #x4E00))
        (is (= (glyph plain codepoint) (glyph *atlas* codepoint)))
        (is (< (glyph *atlas* codepoint) (lexter/atlas:atlas-tile-start *atlas*))))
      (loop :for k :below 7
            :do (is (= (+ (lexter/atlas:atlas-tile-start *atlas*) k)
                       (glyph *atlas* (+ lexter/atlas:+tile-name-base+ k)))))
      (is (= 0 (lexter/atlas:atlas-tile-start (make-test-atlas)))))))

(def-test each-color-of-a-tile-cell-is-a-glyph-of-its-enlarged-pixels ()
  "LEXTER-DRAFT-glyph-tiles-D3, LEXTER-O51: a tile is enlarged by its scale,
each pixel repeated, and sliced into cells, and each cell's glyph of a color
is inked where the enlarged tile has that value; a cell in which a color has
no ink has no glyph of it."
  (with-clean-tiles ()
    (let* ((layout (lexter/atlas:atlas-tile-layout *atlas* *tile-set*))
           (cells (aref (lexter/atlas:tile-layout-cells layout) 0)))
      (is (equal '(1 2 3) (mapcar #'cdr (aref cells 0))))
      (is (equal '(1 2 3) (mapcar #'cdr (aref cells 1))))
      (loop :for (position . value) :in (aref cells 1)
            :do (is (equalp (map '(vector (unsigned-byte 8))
                                 (lambda (v) (if (= v value) 255 0))
                                 (tile-from-rows "2233" "2233" "3300" "3300" "0011" "0011"))
                            (lexter/atlas:glyph-pixels *atlas* position))
                    "~a" (list value (lexter/atlas:glyph-pixels *atlas* position))))
      (is (equal '(1) (mapcar #'cdr (aref (aref (lexter/atlas:tile-layout-cells layout) 1) 0))))
      (is (null (aref (aref (lexter/atlas:tile-layout-cells layout) 1) 1)))
      (is (every #'null (aref (lexter/atlas:tile-layout-cells layout) 2))))))

;;; ------------------------------------------------------------
;;; Writing tiles
;;; ------------------------------------------------------------

(def-test a-tile-is-written-as-a-layer-for-each-color-in-its-slot ()
  "LEXTER-DRAFT-glyph-tiles-D3: PUT-TILE writes each cell a tile takes as a
layer for each color with ink there, in the ink slot of its value, over the
background slot of the swatch, and returns the cells it takes across and
down."
  (with-clean-tiles ()
    (is (equal '(2 1) (multiple-value-list
                       (lexter/surface:put-tile *grid* 1 0 *tile-set* 0 :swatch *swatch*))))
    (let ((cells (aref (lexter/atlas:tile-layout-cells
                        (lexter/atlas:atlas-tile-layout *atlas* *tile-set*))
                       0)))
      (is (equal (mapcar (lambda (g) (list (car g) (cdr g))) (aref cells 0)) (tile-cell-layers 1 0)))
      (is (equal (mapcar (lambda (g) (list (car g) (cdr g))) (aref cells 1)) (tile-cell-layers 2 0))))
    (is (= *swatch* (getf (grid-record *grid* 1 0) :swatch)))
    (is (= 0 (getf (grid-record *grid* 1 0) :background-slot)))
    (is (null (tile-cell-layers 0 0)))))

(def-test a-tile-is-drawn-in-the-slots-of-its-values ()
  "LEXTER-DRAFT-glyph-tiles-D3: the CPU renderer draws a tile written through
the API with each pixel of the enlarged tile in the slot of its value, and
the value 0 in the background slot."
  (with-clean-tiles (:cols 2 :rows 1)
    (lexter/surface:put-tile *grid* 0 0 *tile-set* 0 :swatch *swatch*)
    (let ((image (render)))
      (loop :for y :below 6
            :for row := (nth (floor y 2) (first *test-tile-rows*))
            :for wanted := (loop :for c :across row :for v := (digit-char-p c)
                                 :append (list v v))
            :do (is (equal wanted (append (cell-columns image 0 0 y) (cell-columns image 1 0 y)))
                    "pixel row ~d" y)))))

(def-test a-tile-s-cells-hold-its-stand-in-as-text ()
  "LEXTER-DRAFT-glyph-tiles-D5: every cell of a tile written on a surface
holds the tile's stand-in as its text, a cell without ink as well, and a tile
with no stand-in reads back as spaces."
  (let* ((set (make-test-tile-set))
         (atlas (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16 :tile-sets (list set)))
         (surface (lexter/grid:make-surface :cols 6 :rows 1 :atlas atlas)))
    (lexter/surface:put-tile surface 0 0 set 0)
    (lexter/surface:put-tile surface 2 0 set 1)
    (lexter/surface:put-tile surface 4 0 set 2)
    (is (equal "##..  " (lexter/surface:surface-string surface 0)))
    (is (= #x20 (lexter/surface:surface-char surface 5 0)))))

(def-test a-character-over-a-tile-is-its-top-left-cell-s-last-layer ()
  "LEXTER-DRAFT-glyph-tiles-D4: a character given to PUT-TILE is drawn over
the tile in the top-left cell, narrow, as its last layer, in the ink slot
asked for, and is that cell's text; the tile's other cells keep its stand-in."
  (let* ((set (make-test-tile-set))
         (atlas (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16 :tile-sets (list set)))
         (surface (lexter/grid:make-surface :cols 4 :rows 1 :atlas atlas)))
    (lexter/surface:put-tile surface 0 0 set 1 :char #\A :char-ink-slot 2)
    (let ((*grid* surface))
      (is (equal (list (glyph atlas #x41) 2) (car (last (tile-cell-layers 0 0)))))
      (is (= 2 (length (tile-cell-layers 0 0))))
      (is (null (tile-cell-layers 1 0))))
    (is (equal "A." (lexter/surface:surface-string surface 0 :end 2)))))

(def-test a-tile-in-inline-colors-holds-three-glyph-words ()
  "LEXTER-DRAFT-glyph-tiles-D3: a tile written with four colors is of the
inline-color format, its three colors' layers in its three glyph words, and
a character over a tile of three colors, a fourth word, is refused."
  (with-clean-tiles ()
    (let ((colors '(#x000000 #xFF0000 #x00FF00 #x0000FF)))
      (lexter/surface:put-tile *grid* 0 0 *tile-set* 0 :colors colors)
      (is (eq :inline-colors (grid-cell-format *grid* 0 0)))
      (is (equal colors (multiple-value-list
                         (lexter/manifests:inline-colors-of (lexter/grid:display-grid-records *grid*)
                                                            0))))
      (signals error (lexter/surface:put-tile *grid* 2 0 *tile-set* 0 :colors colors :char #\A)))))

(def-test a-tile-is-written-only-as-far-as-the-grid-reaches ()
  "LEXTER-DRAFT-glyph-tiles: a tile that reaches past the grid's edge is
written in the cells inside it, and the call returns the cells the whole tile
takes."
  (with-clean-tiles (:cols 3 :rows 1)
    (is (equal '(2 1) (multiple-value-list (lexter/surface:put-tile *grid* 2 0 *tile-set* 0))))
    (is (= 3 (length (tile-cell-layers 2 0))))))

(def-test a-tile-set-not-packed-in-the-atlas-cannot-be-written ()
  "LEXTER-DRAFT-glyph-tiles-D1: writing a tile of a set that the target's
atlas was not packed with signals an error."
  (with-clean-tiles ()
    (signals error (lexter/surface:put-tile *grid* 0 0 (make-test-tile-set) 0))))

;;; ------------------------------------------------------------
;;; The cursor
;;; ------------------------------------------------------------

(def-test the-block-cursor-over-a-tile-is-the-outlined-block ()
  "LEXTER-O45, LEXTER-DRAFT-glyph-tiles-D6: a cell any of whose layers is a
tile glyph is a tile's cell, and the block cursor over it is the outlined
block, in the color of its topmost layer, so that no tile's colors are
exchanged; over text, and over a tile's cell with no ink, it is still the
cell's exchanged copy."
  (with-clean-tiles ()
    (lexter/surface:put-tile *grid* 0 0 *tile-set* 0 :swatch *swatch*)
    (lexter/surface:put-tile *grid* 2 0 *tile-set* 1 :swatch *swatch*)
    (lexter/surface:put-char *grid* 4 0 #\A :swatch *swatch*)
    (is-true (lexter/overlays:tile-cell-p *grid* 0 0))
    (is-true (lexter/overlays:tile-cell-p *grid* 1 0))
    (is-false (lexter/overlays:tile-cell-p *grid* 3 0))
    (is-false (lexter/overlays:tile-cell-p *grid* 4 0))
    (lexter/overlays:add-cursor *overlays* *grid* 1 0 :block)
    (is (equal (list (lexter/overlays:cursor-glyph :hollow) 3)
               (let ((g0 (getf (instance-record 0) :g0)))
                 (list (getf g0 :glyph) (getf g0 :ink-slot)))))
    (lexter/overlays:add-cursor *overlays* *grid* 4 0 :block)
    (is (= (glyph *atlas* #x41) (getf (getf (instance-record 1) :g0) :glyph)))
    (is (= 1 (getf (instance-placement 1) :draws-background)))))

;;; ------------------------------------------------------------
;;; Tile sheets
;;; ------------------------------------------------------------

(defun sheet-image (rows colors &key alpha)
  "An image as pngload gives one, rows by columns of three channels, or four
with ALPHA: each pixel the color COLORS gives the character of ROWS, a list
of strings, at it, #xRRGGBB, or with ALPHA NIL for a transparent pixel."
  (let* ((h (length rows))
         (w (length (first rows)))
         (image (make-array (list h w (if alpha 4 3)) :element-type '(unsigned-byte 8)
                                                      :initial-element 0)))
    (loop :for row :in rows
          :for y :from 0
          :do (loop :for c :across row
                    :for x :from 0
                    :for color := (cdr (assoc c colors))
                    :do (when color
                          (setf (aref image y x 0) (ldb (byte 8 16) color)
                                (aref image y x 1) (ldb (byte 8 8) color)
                                (aref image y x 2) (ldb (byte 8 0) color))
                          (when alpha (setf (aref image y x 3) 255)))))
    image))

(def-test a-sheet-s-colors-become-values-darkest-first ()
  "LEXTER-DRAFT-glyph-tiles-D7: a sheet is read tile by tile, row by row,
spacing between its tiles passed over; in each tile, a pixel of the key
color, by default the sheet's first pixel's, is 0, and its other colors take
the values 1-3, darkest first, as the tile's colors."
  (let ((image (sheet-image '("..x.WxW."
                              ".RxR.x..")
                            '((#\. . #x202020) (#\x . #xFF00FF) (#\W . #xFFFFFF) (#\R . #x800000)))))
    (multiple-value-bind (tiles colors)
        (lexter/tile-sheets:sheet-tiles image :tile-width 2 :tile-height 2 :spacing 1 :count 3)
      (is (= 3 (length tiles)))
      (is (equalp (tile-from-rows "00" "01") (first tiles)))
      (is (equal '(#x800000) (first colors)))
      (is (equalp (tile-from-rows "02" "10") (second tiles)))
      (is (equal '(#x800000 #xFFFFFF) (second colors)))
      (is (equalp (tile-from-rows "10" "00") (third tiles)))
      (is (equal '(#xFFFFFF) (third colors))))))

(def-test a-transparent-pixel-of-a-sheet-is-value-0 ()
  "LEXTER-DRAFT-glyph-tiles-D7: in a sheet with alpha, a transparent pixel
is 0 and no key color applies; a tile of more than three colors besides is
refused."
  (multiple-value-bind (tiles colors)
      (lexter/tile-sheets:sheet-tiles
       (sheet-image '("A." ".B") '((#\A . #x000000) (#\B . #xFFFFFF)) :alpha t)
       :tile-width 2 :tile-height 2)
    (is (equalp (tile-from-rows "10" "02") (first tiles)))
    (is (equal '(#x000000 #xFFFFFF) (first colors))))
  (signals error (lexter/tile-sheets:sheet-tiles
                  (sheet-image '("ABCD") '((#\A . 1) (#\B . 2) (#\C . 3) (#\D . 4)) :alpha t)
                  :tile-width 4 :tile-height 1)))

(def-test a-map-s-flipped-ids-become-tiles-of-their-own ()
  "LEXTER-DRAFT-glyph-tiles-D7: the tile set of a Tiled map holds a tile for
each id it uses, its flips applied as Tiled applies them, the diagonal first,
and ids of no tile, 0, are passed over."
  (let ((sheet (list (tile-from-rows "12" "30")))
        (ids (vector 1 0 (logior 1 (ash 1 31)) 1 (logior 1 (ash 1 30) (ash 1 29)))))
    (multiple-value-bind (set index)
        (lexter/tile-sheets:map-tile-set sheet '((#xAAAAAA)) ids 2 2)
      (is (= 3 (lexter/atlas:tile-set-count set)))
      (is (equal '(0 nil 1 0 2) (map 'list (lambda (id) (gethash id index)) ids)))
      (is (equalp (tile-from-rows "21" "03")
                  (lexter/tile-sheets:transform-tile (first sheet) 2 2 :flip-h t)))
      (is (equalp (tile-from-rows "20" "13")
                  (lexter/tile-sheets:transform-tile (first sheet) 2 2 :flip-v t :diagonal t)))
      (is (equal '(#xAAAAAA) (lexter/atlas:tile-colors set 2))))))

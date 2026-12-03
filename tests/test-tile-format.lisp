;;;; tests/test-tile-format.lisp — The tile format: records, tile sets, and drawing.
;;;;
;;;; Pure: tile sets of the tile format built in memory and packed with a test
;;;; font into an atlas without GL, bound to a tile palette, written through the
;;;; API, and drawn by the CPU renderer. They cover LEXTER-DRAFT-tile-format: the
;;;; record of LEXTER-D91, the tile texture, tile palettes and the swatches a
;;;; cell's tiles compose, the order in which tiles and glyphs are drawn, flips,
;;;; offsets, and transparency, the color cycles of LEXTER-D95, the cursor over
;;;; a tile cell (LEXTER-O45), text in tile fonts, and sheet files.

(in-package #:lexter-tests)
(in-suite tile-format)

(defun tile16 (&rest rows)
  "A tile's values from ROWS, strings of hexadecimal digits, one a pixel."
  (map '(vector (unsigned-byte 8)) (lambda (c) (digit-char-p c 16))
       (apply #'concatenate 'string rows)))

(defun test-colors (base)
  "Sixteen distinct colors, BASE plus 0-15."
  (loop :for k :below 16 :collect (+ base k)))

(defparameter *top-rows*
  '(("0123" "4567" "89ab" "cdef" "0000" "1111")
    ("8888" "8008" "8008" "8008" "8008" "8888"))
  "Tiles of the top set, one cell of 4 by 6: tile 0 of every value, and tile
1 a frame of 0 in a field of 8, its transparent value.")

(defvar *top-set* nil "The top set WITH-CLEAN-TILE-CELLS packs: transparent at 8, colors from #x100000.")
(defvar *bottom-set* nil "The bottom set WITH-CLEAN-TILE-CELLS packs: offset 2, colors from #x200000.")
(defvar *wide-set* nil "A set of one tile two cells wide, WITH-CLEAN-TILE-CELLS packs.")
(defvar *tile-palette* nil "The tile palette WITH-CLEAN-TILE-CELLS binds the sets to, in slot 1.")

(defmacro with-clean-tile-cells ((&key (cols 6) (rows 2)) &body body)
  "Run BODY with *TOP-SET*, *BOTTOM-SET*, and *WIDE-SET* bound to fresh tile
sets of the tile format, *ATLAS* to an atlas of the test font and the three,
*STORE* to a fresh swatch store, *TILE-PALETTE* to a tile palette in slot 1
that the sets are bound to, *SWATCH* to a swatch of palette entries 1-4 for
glyphs, *GRID* to a display grid of COLS by ROWS, and *PALETTES* to a palette
store of two slots, the tile palette in slot 1."
  `(let* ((*top-set* (lexter/atlas:make-tile-set
                      (mapcar (lambda (r) (apply #'tile16 r)) *top-rows*)
                      :kind :tiles :width 4 :height 6 :transparency 2
                      :palette (test-colors #x100000) :stand-ins "@#" :name "top"))
          (*bottom-set* (lexter/atlas:make-tile-set
                         (list (tile16 "0123" "4567" "0123" "4567" "0123" "4567"))
                         :kind :tiles :width 4 :height 6 :offset 2
                         :palette (test-colors #x200000) :stand-ins "." :name "bottom"))
          (*wide-set* (lexter/atlas:make-tile-set
                       (list (tile16 "11112222" "11112222" "11112222"
                                     "11112222" "11112222" "11112222"))
                       :kind :tiles :width 8 :height 6
                       :palette (test-colors #x300000) :name "wide"))
          (*atlas* (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16
                                            :tile-sets (list *top-set* *bottom-set* *wide-set*)))
          (*store* (lexter/swatches:make-swatch-store))
          (*tile-palette* (lexter/surface:bind-tile-sets
                           (list *top-set* *bottom-set* *wide-set*)
                           (lexter/swatches:swatch-store-display-table *store*) 1))
          (*swatch* (lexter/swatches:intern-swatch
                     (lexter/swatches:swatch-store-display-table *store*) 1 2 3 4))
          (*grid* (lexter/grid:make-display-grid :cols ,cols :rows ,rows :atlas *atlas*))
          (*palettes* (lexter/cpu-renderer:make-palette-store :slots 2)))
     (lexter/cpu-renderer:set-palette-store-slot
      *palettes* 1 (lexter/surface:tile-palette-bytes *tile-palette*))
     ,@body))

(defun tile-record (col row)
  "The tile record at COL, ROW of *GRID*, read in full as a plist."
  (lexter/manifests:read-tile-record (lexter/grid:display-grid-records *grid*)
                                     (lexter/grid:cell-index *grid* col row)))

(defun tile-fields (col row &rest keys)
  "The values of KEYS in the tile record at COL, ROW of *GRID*: each a field,
or a list of a field and the field within it, as (:TOP :TILE)."
  (let ((record (tile-record col row)))
    (mapcar (lambda (key)
              (if (consp key)
                  (getf (getf record (first key)) (second key))
                  (getf record key)))
            keys)))

(defun rgb (color)
  "COLOR, #xRRGGBB, as a list of red, green, and blue."
  (list (ldb (byte 8 16) color) (ldb (byte 8 8) color) (ldb (byte 8 0) color)))

(defun cell-pixel-colors (image col row y)
  "The colors of row Y of the cell at COL, ROW of IMAGE, each #xRRGGBB."
  (loop :for x :below *test-cell-width*
        :collect (destructuring-bind (r g b)
                     (pixel image (+ (* col *test-cell-width*) x) (+ (* row *test-cell-height*) y))
                   (logior (ash r 16) (ash g 8) b))))

;;; ------------------------------------------------------------
;;; The record
;;; ------------------------------------------------------------

(def-test a-tile-record-lays-out-its-fields-as-the-architecture-says ()
  "LEXTER-D91, LEXTER-D95: a tile record's fields lie where the architecture
puts them: format 4 and the glyph count in word 0 with bit 23, the top tile
above the glyphs, the transparency field and the offsets in byte 3; the
cycles and the grouping bit above the background slot in the header word;
the tiles in word 5, each fourteen bits and two flips; and swatches A-D in
words 6 and 7."
  (with-clean-records (:count 1)
    (lexter/manifests:write-tile-record *records* 0
      :glyph-count 1 :g0 (:glyph 77 :ink-slot 2) :top-above 1 :transparency 2
      :bottom-offset 2 :top-offset 1 :swatch 5 :palette-slot 9 :background-slot 1
      :cycle-a 3 :cycle-b 2 :grouping 1
      :bottom (:tile 300 :flip-h 1) :top (:tile 16383 :flip-v 1)
      :swatch-a 1 :swatch-b 2 :swatch-c 3 :swatch-d #xFFFF)
    (is (equalp (record-octets 4 1 #x80 #x62  5 0 9 #x6D  77 0 0 4  0 0 0 0
                               0 0 0 0  #x2C #x41 #xFF #xBF  1 0 2 0  3 0 #xFF #xFF)
                *records*))
    (is (null (lexter/manifests:record-invariant-violations *records* 0)))
    (is (= 2 (lexter/manifests:record-ink-slot *records* 0 0)))
    (is (= 0 (lexter/manifests:record-topmost-layer *records* 0)))))

(def-test a-tile-record-of-tile-0-with-a-flip-breaks-an-invariant ()
  "LEXTER-D91: tile 0 is no tile, and its flip bits are zero; a record whose
tile 0 has a flip set breaks the invariants, as does one with a reserved bit
set."
  (with-clean-records (:count 2)
    (lexter/manifests:write-tile-record *records* 0 :bottom (:tile 0 :flip-h 1))
    (is (equal '(:tile-flips) (lexter/manifests:record-invariant-violations *records* 0)))
    (lexter/manifests:write-tile-record *records* 1)
    (setf (aref *records* (+ 32 3)) #x04)
    (is (equal '(:reserved-bits) (lexter/manifests:record-invariant-violations *records* 1)))))

(def-test records-cycle-when-a-tile-cell-has-a-cycle-field ()
  "LEXTER-D95: records cycle when one is of the tile format with a cycle field
or its grouping bit set, so that a compositor draws frames as the clocks step;
a tile record without them, whatever its background and palette slots, does
not."
  (with-clean-records (:count 2)
    (lexter/manifests:write-tile-record *records* 0)
    (is-false (lexter/manifests:records-cycle-p *records*))
    (lexter/manifests:write-tile-record *records* 1 :grouping 1)
    (is-true (lexter/manifests:records-cycle-p *records*))
    (lexter/manifests:write-tile-record *records* 1 :cycle-b 1)
    (is-true (lexter/manifests:records-cycle-p *records*))
    (lexter/manifests:write-tile-record *records* 1 :cycle-a 1)
    (is-true (lexter/manifests:records-cycle-p *records*))
    (lexter/manifests:write-tile-record *records* 1 :background-slot 3 :palette-slot 255)
    (is-false (lexter/manifests:records-cycle-p *records*))))

;;; ------------------------------------------------------------
;;; Tile sets and the tile texture
;;; ------------------------------------------------------------

(def-test a-sheet-matrix-is-sliced-into-tiles-row-by-row ()
  "LEXTER-DRAFT-tile-format: a sheet's matrix of values is sliced into tiles
row by row of the sheet, each value mapped by a function or a vector."
  (let* ((matrix (make-array '(2 4) :initial-contents '((1 2 3 4) (5 6 7 8))))
         (tiles (lexter/atlas:matrix-tiles matrix 2 1 :map (lambda (v) (* 10 v)))))
    (is (equalp (list #(10 20) #(30 40) #(50 60) #(70 80)) tiles))
    (is (equalp (list #(0 1)) (lexter/atlas:matrix-tiles matrix 2 1 :count 1
                                                         :map #(0 0 1 0 0 0 0 0 0))))))

(def-test a-set-of-the-tile-format-takes-values-to-15 ()
  "LEXTER-DRAFT-tile-format: a set of the tile format takes values 0-15, and
refuses a value beyond; its palette's colors lie from its offset's position,
and the positions before it are empty."
  (signals error (lexter/atlas:make-tile-set (list (vector 16)) :kind :tiles :width 1 :height 1))
  (let ((set (lexter/atlas:make-tile-set (list (vector 15)) :kind :tiles :width 1 :height 1
                                         :offset 2 :palette '(#xAA (1 2 3)))))
    (is (= #xAA (aref (lexter/atlas:tile-set-palette set) 8)))
    (is (= #x010203 (aref (lexter/atlas:tile-set-palette set) 9)))
    (is (null (aref (lexter/atlas:tile-set-palette set) 0)))))

(def-test tiles-of-the-tile-format-are-cells-of-the-tile-texture-from-1 ()
  "LEXTER-D91, LEXTER-O51: the tiles of the tile format are fitted and sliced
into the atlas's cells and become tiles of the tile texture, from tile 1, tile
0 no tile, slices of equal values sharing one; the atlas's glyphs are not
moved by them."
  (with-clean-tile-cells ()
    (let ((top (lexter/atlas:atlas-tile-layout *atlas* *top-set*))
          (wide (lexter/atlas:atlas-tile-layout *atlas* *wide-set*)))
      (is (equalp #(1) (aref (lexter/atlas:tile-layout-cells top) 0)))
      (is (equalp #(2) (aref (lexter/atlas:tile-layout-cells top) 1)))
      (is (= 2 (lexter/atlas:tile-layout-cols wide)))
      (is (equalp #(4 5) (aref (lexter/atlas:tile-layout-cells wide) 0)))
      (is (equalp (tile16 "1111" "1111" "1111" "1111" "1111" "1111")
                  (lexter/atlas:atlas-tile-pixels *atlas* 4)))
      (is (null (lexter/atlas:atlas-tile-pixels *atlas* 0)))
      (is (= 6 (length (lexter/atlas:atlas-tiles *atlas*))))
      (is (= (glyph (make-test-atlas :cursor-glyphs nil) #x41) (glyph *atlas* #x41))))
    (let ((twice (lexter/atlas:make-tile-set (list (tile16 "1111" "1111" "1111" "1111" "1111" "1111")
                                                   (tile16 "1111" "1111" "1111" "1111" "1111" "1111"))
                                             :kind :tiles :width 4 :height 6)))
      (is (equalp #(nil #(1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1))
                  (lexter/atlas:atlas-tiles
                   (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16 :tile-sets (list twice))))))))

;;; ------------------------------------------------------------
;;; Tile palettes
;;; ------------------------------------------------------------

(def-test a-tile-palette-holds-the-default-colors-then-the-sets ()
  "LEXTER-DRAFT-tile-format-D3: a tile palette holds the default palette's
sixteen colors first, so that glyphs over tiles draw in text's colors, then
each color of its sets once; it refuses more than 240 colors."
  (with-clean-tile-cells ()
    (is (equalp (subseq (lexter/swatches:make-default-palette) 0 64)
                (subseq (lexter/surface:tile-palette-bytes *tile-palette*) 0 64)))
    (is (= 16 (lexter/surface:tile-palette-index *tile-palette* #x100000)))
    (is (= 32 (lexter/surface:tile-palette-index *tile-palette* #x200000)))
    (is (= 16 (lexter/surface:tile-palette-index *tile-palette* #x100000))))
  (let ((palette (lexter/surface:make-tile-palette nil 1)))
    (dotimes (k 240) (lexter/surface:tile-palette-index palette k))
    (signals error (lexter/surface:tile-palette-index palette 240))))

(def-test a-tile-palette-interns-each-set-of-swatches-once ()
  "LEXTER-DRAFT-tile-format-D3: the four swatches of sixteen colors are
interned once in the palette's table, each naming the entries of its four
positions, and the same colors give the same swatches."
  (with-clean-tile-cells ()
    (let ((swatches (lexter/surface:tile-palette-swatches *tile-palette* (test-colors #x100000))))
      (is (= 4 (length swatches)))
      (is (equal swatches (lexter/surface:tile-palette-swatches *tile-palette* (test-colors #x100000))))
      (is (equal '(20 21 22 23) (multiple-value-list
                                 (lexter/swatches:store-swatch *store* (second swatches))))))))

;;; ------------------------------------------------------------
;;; Writing tile cells
;;; ------------------------------------------------------------

(def-test a-tile-cell-names-its-tiles-palette-and-composed-swatches ()
  "LEXTER-D91, LEXTER-DRAFT-tile-format-D2: PUT-TILES writes a record of the
tile format naming its tiles, their offsets and the top tile's transparency
field, the tile palette's slot, and swatches composed from the two tiles: the
bottom set's for the swatches its values reach at its offset, C-D, and the
top set's for those its values reach but its transparent value, A; a swatch
neither reaches, B, is black; and where both reach a swatch, the top set's.
Its text is the top tile's stand-in."
  (with-clean-tile-cells ()
    (lexter/surface:put-tiles *grid* 0 0 :bottom (list *bottom-set* 0) :top (list *top-set* 1))
    (is (eq :tiles (lexter/manifests:record-format (lexter/grid:display-grid-records *grid*) 0)))
    (destructuring-bind (slot transparency bottom-offset top-offset)
        (tile-fields 0 0 :palette-slot :transparency :bottom-offset :top-offset)
      (is (= 1 slot))
      (is (= 2 transparency))
      (is (= 2 bottom-offset))
      (is (= 0 top-offset)))
    (is (equal '(2 3) (tile-fields 0 0 '(:top :tile) '(:bottom :tile))))
    (is (equal (lexter/surface:tile-palette-swatches
                *tile-palette*
                (append (subseq (test-colors #x100000) 0 4) '(0 0 0 0)
                        (subseq (test-colors #x200000) 0 8)))
               (tile-fields 0 0 :swatch-a :swatch-b :swatch-c :swatch-d)))
    (lexter/surface:put-tiles *grid* 1 0 :bottom (list *bottom-set* 0) :top (list *top-set* 0))
    (is (equal (lexter/surface:tile-palette-swatches *tile-palette* (test-colors #x100000))
               (tile-fields 1 0 :swatch-a :swatch-b :swatch-c :swatch-d)))))

(def-test a-tile-of-several-cells-is-written-in-each-mirrored-when-flipped ()
  "LEXTER-D91: a tile of two cells is written in both, and flipped across it
is written with its cells in mirrored order, each flipped; one cell of it may
be written alone."
  (with-clean-tile-cells ()
    (is (equal '(2 1) (multiple-value-list
                       (lexter/surface:put-tiles *grid* 0 0 :bottom (list *wide-set* 0)))))
    (is (equal '((4) (5)) (list (tile-fields 0 0 '(:bottom :tile))
                                (tile-fields 1 0 '(:bottom :tile)))))
    (lexter/surface:put-tiles *grid* 2 0 :bottom (list *wide-set* 0 :flip-h t))
    (is (equal '((5 1) (4 1)) (list (tile-fields 2 0 '(:bottom :tile) '(:bottom :flip-h))
                                    (tile-fields 3 0 '(:bottom :tile) '(:bottom :flip-h)))))
    (is (equal '(1 1) (multiple-value-list
                       (lexter/surface:put-tiles *grid* 4 0 :bottom (list *wide-set* 0 :cell '(1 0))))))
    (is (equal '(5) (tile-fields 4 0 '(:bottom :tile))))))

(def-test a-character-over-tiles-is-a-glyph-layer-and-the-cell-s-text ()
  "LEXTER-D91: a character given to PUT-TILES is drawn over the tiles as the
cell's glyph layer, in its ink slot of the glyph swatch, and is the cell's
text in place of the tile's stand-in."
  (with-clean-tile-cells ()
    (let ((surface (lexter/grid:make-surface :cols 4 :rows 1 :atlas *atlas*)))
      (lexter/surface:put-tiles surface 0 0 :top (list *top-set* 0) :char #\A :char-ink-slot 2
                                            :swatch *swatch*)
      (lexter/surface:put-tiles surface 1 0 :top (list *top-set* 1))
      (let ((*grid* surface))
        (is (equal (list 1 (glyph *atlas* #x41) 2 *swatch*)
                   (tile-fields 0 0 :glyph-count '(:g0 :glyph) '(:g0 :ink-slot) :swatch))))
      (is (equal "A#" (lexter/surface:surface-string surface 0 :end 2))))))

(def-test tiles-of-sets-in-two-palettes-cannot-share-a-cell ()
  "LEXTER-DRAFT-tile-format-D3: a cell's two tiles must be of sets bound to
one tile palette; a set bound to none cannot be written; and a cell holds at
most three glyph words."
  (with-clean-tile-cells ()
    (let ((other (lexter/atlas:make-tile-set (list (tile16 "1111" "1111" "1111" "1111" "1111" "1111"))
                                             :kind :tiles :width 4 :height 6)))
      (setf (lexter/atlas:tile-set-tile-palette other) (lexter/surface:make-tile-palette nil 2))
      (signals error (lexter/surface:put-tiles *grid* 0 0 :bottom (list other 0)
                                                         :top (list *top-set* 0)))
      (setf (lexter/atlas:tile-set-tile-palette other) nil)
      (signals error (lexter/surface:put-tiles *grid* 0 0 :bottom (list other 0)))
      (signals error (lexter/surface:put-tiles *grid* 0 0 :top (list *top-set* 0)
                                                         :glyphs '((:layer :char #\A) (:layer :char #\B)
                                                                   (:layer :char #\A) (:layer :char #\B)))))))

;;; ------------------------------------------------------------
;;; Drawing
;;; ------------------------------------------------------------

(def-test the-top-tile-s-transparent-value-shows-the-bottom-tile ()
  "LEXTER-D91: the top tile is drawn over the bottom tile, each value in the
color of the position its offset moves it to, and the top tile's transparent
value shows the bottom tile beneath; a cell with no tile beneath shows its
background slot there."
  (with-clean-tile-cells (:cols 2 :rows 1)
    (lexter/surface:put-tiles *grid* 0 0 :bottom (list *bottom-set* 0) :top (list *top-set* 1))
    (lexter/surface:put-tiles *grid* 1 0 :top (list *top-set* 1) :swatch *swatch*)
    (let ((image (render)))
      ;; Row 1: the frame's 8 0 0 8 over the bottom tile's 4 5 6 7 at offset 2
      (is (equal (list #x200004 #x100000 #x100000 #x200007) (cell-pixel-colors image 0 0 1)))
      (is (equal (palette-color 1) (rgb (first (cell-pixel-colors image 1 0 1))))))))

(def-test glyphs-are-drawn-over-tiles-or-beneath-the-top-tile-above-them ()
  "LEXTER-D91: a cell's glyph layers are drawn over its tiles, in the glyph
swatch's slots; with the top tile drawn above the glyphs, the top tile's
opaque pixels cover them, and the glyphs cover the bottom tile."
  (with-clean-tile-cells (:cols 2 :rows 1)
    (let ((block-glyph (- lexter/atlas:+cursor-block-glyph+ lexter/atlas:+generated-glyph-base+)))
      (lexter/surface:put-tiles *grid* 0 0 :top (list *top-set* 1) :swatch *swatch*
                                           :glyphs `((:layer :glyph ,block-glyph :ink-slot 2)))
      (lexter/surface:put-tiles *grid* 1 0 :bottom (list *bottom-set* 0) :top (list *top-set* 1)
                                           :swatch *swatch* :above-glyphs t
                                           :glyphs `((:layer :glyph ,block-glyph :ink-slot 2))))
    (let ((image (render)))
      (is (every (lambda (c) (equal (rgb c) (palette-color 3))) (cell-pixel-colors image 0 0 1)))
      (is (equal (list (palette-color 3) (rgb #x100000) (rgb #x100000) (palette-color 3))
                 (mapcar #'rgb (cell-pixel-colors image 1 0 1)))))))

(def-test a-flipped-tile-reads-its-pixels-mirrored ()
  "LEXTER-D91: a tile flipped across reads column w - 1 - x, and flipped down
reads row h - 1 - y."
  (with-clean-tile-cells (:cols 2 :rows 1)
    (lexter/surface:put-tiles *grid* 0 0 :bottom (list *top-set* 0 :flip-h t))
    (lexter/surface:put-tiles *grid* 1 0 :bottom (list *top-set* 0 :flip-v t))
    (let ((image (render)))
      (is (equal (list #x100003 #x100002 #x100001 #x100000) (cell-pixel-colors image 0 0 0)))
      (is (equal (list #x100001 #x100001 #x100001 #x100001) (cell-pixel-colors image 1 0 0))))))

(def-test cycles-move-positions-within-their-groups ()
  "LEXTER-D95: a cycle field of 3 moves its pair's eight positions as one
group; of 1 or 2 its pair's first two or four, the rest still, or with the
grouping bit every group of two or four; of 0 none; A-B on the first clock
and C-D on the second; and the grouping bit with both fields 0 cycles all
sixteen forward on the first clock, with both 3 in reverse."
  (flet ((at (c a b g c1 c2) (funcall 'lexter/cpu-renderer:cycle-position c a b g c1 c2)))
    (is (equal '(3 0 5) (list (at 2 3 0 0 1 0) (at 7 3 0 0 1 0) (at 2 3 0 0 3 0))))
    (is (equal '(0 0 7) (list (at 1 1 0 0 1 0) (at 0 1 0 0 2 0) (at 7 1 0 0 1 0))))
    (is (equal '(3 4 5) (list (at 2 2 0 0 1 0) (at 4 2 0 0 1 0) (at 5 2 0 0 1 0))))
    (is (equal '(7 4) (list (at 6 1 0 1 1 0) (at 5 2 0 1 3 0))))
    (is (equal '(5 10 8) (list (at 5 0 3 0 1 2) (at 8 0 3 0 9 2) (at 15 0 3 0 0 1))))
    (is (equal '(5 0 14) (list (at 2 0 0 1 3 0) (at 15 0 0 1 1 0) (at 0 3 3 1 2 0))))))

(def-test a-tile-cell-s-colors-cycle-with-the-clocks ()
  "LEXTER-D95: the CPU renderer draws a tile cell's colors cycled at the steps
of the two clocks it is given, as its set's cycle fields say, the top set's
for A-B and the bottom set's for C-D; a pair whose field is 0 stays still."
  (with-clean-tile-cells (:cols 1 :rows 1)
    (setf (lexter/atlas:tile-set-cycle-a *top-set*) 3)
    (lexter/surface:put-tiles *grid* 0 0 :top (list *top-set* 0))
    (is (equal '(3 0 0) (tile-fields 0 0 :cycle-a :cycle-b :grouping)))
    (is (equal (list #x100001 #x100002 #x100003 #x100004)
               (cell-pixel-colors (render :clocks '(1 0)) 0 0 0)))
    (is (equal (list #x100001 #x100002 #x100003 #x100004)
               (cell-pixel-colors (render :clocks '(5 7)) 0 0 1)))
    (is (equal (list #x100009 #x10000A #x10000B)
               (rest (cell-pixel-colors (render :clocks '(5 7)) 0 0 2))))))

;;; ------------------------------------------------------------
;;; The cursor
;;; ------------------------------------------------------------

(def-test the-block-cursor-over-a-tile-cell-is-the-outlined-block ()
  "LEXTER-O45: a record of the tile format with a tile is a tile's cell, and
the block cursor over it is the outlined block; one with no tile is not."
  (with-clean-tile-cells ()
    (lexter/surface:put-tiles *grid* 0 0 :bottom (list *bottom-set* 0))
    (lexter/surface:put-tiles *grid* 1 0 :char #\A :swatch *swatch*)
    (is-true (lexter/overlays:tile-cell-p *grid* 0 0))
    (is-false (lexter/overlays:tile-cell-p *grid* 1 0))
    (let ((*overlays* (lexter/overlays:make-overlay-list)))
      (lexter/overlays:add-cursor *overlays* *grid* 0 0 :block)
      (is (= (lexter/overlays:cursor-glyph :hollow) (getf (getf (instance-record 0) :g0) :glyph))))))

;;; ------------------------------------------------------------
;;; Text in tile fonts
;;; ------------------------------------------------------------

(def-test a-string-in-a-tile-font-is-its-tiles-over-a-pattern-beneath ()
  "LEXTER-DRAFT-tile-format-D4: PUT-TILE-STRING writes each character as the
tile whose stand-in it is, the top tile, over the pattern beneath, which takes
its cells by their place in the grid so that it runs unbroken; a character
the font lacks is drawn from the grid's font over the pattern."
  (with-clean-tile-cells ()
    (is (= 4 (lexter/surface:put-tile-string *grid* 1 0 "#@A" *top-set*
                                             :beneath (list *wide-set* 0) :swatch *swatch*)))
    (is (equal '((2 5) (1 4) (0 5))
               (loop :for c :from 1 :to 3
                     :collect (tile-fields c 0 '(:top :tile) '(:bottom :tile)))))
    (is (equal (list (glyph *atlas* #x41)) (tile-fields 3 0 '(:g0 :glyph))))))

(def-test a-tile-font-s-shadow-is-drawn-as-glyph-layers ()
  "LEXTER-DRAFT-tile-format-D5: a shadow set of glyphs, numbered as the font's
tiles are, draws each tile's shadow as glyph layers in the shadow's ink slot,
so that it takes no color position."
  (let* ((top (lexter/atlas:make-tile-set (list (tile16 "8888" "8888" "8888" "8888" "8888" "8888"))
                                          :kind :tiles :width 4 :height 6 :transparency 2
                                          :stand-ins "#"))
         (shadow (lexter/atlas:make-tile-set (list (tile16 "1000" "0000" "0000" "0000" "0000" "0000"))
                                             :width 4 :height 6))
         (*atlas* (lexter/atlas:pack-atlas (list (make-test-font)) :cols 16 :tile-sets (list top shadow)))
         (*grid* (lexter/grid:make-display-grid :cols 2 :rows 1 :atlas *atlas*)))
    (lexter/surface:bind-tile-sets (list top) (lexter/swatches:make-swatch-table
                                               (lexter/swatches:make-swatch-store))
                                   1)
    (lexter/surface:put-tile-string *grid* 0 0 "#" top :shadow shadow :shadow-ink-slot 3)
    (is (equal (list 1 (lexter/atlas:atlas-tile-start *atlas*) 3)
               (tile-fields 0 0 :glyph-count '(:g0 :glyph) '(:g0 :ink-slot))))))

;;; ------------------------------------------------------------
;;; Sheet files
;;; ------------------------------------------------------------

(def-test a-sheet-file-s-sections-are-read-by-their-headers ()
  "LEXTER-DRAFT-tile-format-D6: a sheet file's sections are read by their
headers, each a name and indices or palette, a trailing \" font\" dropped from
the name: a Lisp array, rows of integers as APL prints a matrix, and a
palette as a Lisp list of colors."
  (uiop:with-temporary-file (:stream out :pathname path :direction :output)
    (format out "notes before any header~%~
                 bubbler indices:~%#2A((1 2) (3 4))~%~%~
                 Saboten font indices:~% 1  2 3~%14 15 0~%~%~
                 Saboten palette:~%((1 2 3) (4 5 6))~%")
    (finish-output out)
    (let ((sections (lexter/tile-sheets:read-sheet-file path)))
      (is (equal '("bubbler" "Saboten") (mapcar #'first sections)))
      (is (equalp #2A((1 2) (3 4)) (getf (rest (first sections)) :indices)))
      (is (equalp #2A((1 2 3) (14 15 0)) (getf (rest (second sections)) :indices)))
      (is (equal '((1 2 3) (4 5 6)) (getf (rest (second sections)) :palette))))))

;;; ------------------------------------------------------------
;;; The compositor
;;; ------------------------------------------------------------

(defun make-tile-compositor (tile-sets)
  "A compositor of one empty workspace, in the test font, its atlas packed
with TILE-SETS without a window."
  (let ((comp (lexter/panes:make-paned-compositor
               :workspaces (list (make-instance 'lexter/panes:workspace :panes '()))
               :fonts (list (make-test-font)) :cols 4 :rows 2 :atlas-cols 16
               :tile-sets tile-sets)))
    (lexter/panes:compositor-initialize-windowless comp)
    comp))

(def-test a-compositor-binds-its-tile-sets-to-a-palette-slot-of-their-own ()
  "LEXTER-DRAFT-tile-format-D3, LEXTER-O50: a compositor binds its tile sets
of the tile format to a tile palette in a palette slot it allocates, and draws
that palette in its slot, as its palettes say; with no slot free it fails."
  (let* ((set (lexter/atlas:make-tile-set (list (tile16 "1111" "1111" "1111" "1111" "1111" "1111"))
                                          :kind :tiles :width 4 :height 6 :palette '(#x123456 #x654321)))
         (comp (make-tile-compositor (list set)))
         (palette (lexter/panes:compositor-tile-palette comp)))
    (is (eq palette (lexter/atlas:tile-set-tile-palette set)))
    (is (= 1 (lexter/surface:tile-palette-slot palette)))
    (is (eq (lexter/surface:tile-palette-bytes palette)
            (cdr (assoc 1 (lexter/panes:compositor-palettes comp))))))
  (let ((comp (lexter/panes:make-paned-compositor
               :workspaces (list (make-instance 'lexter/panes:workspace :panes '()))
               :fonts (list (make-test-font)) :cols 4 :rows 2 :atlas-cols 16
               :tile-sets (list (lexter/atlas:make-tile-set
                                 (list (tile16 "1111" "1111" "1111" "1111" "1111" "1111"))
                                 :kind :tiles :width 4 :height 6)))))
    (setf (lexter/panes::compositor-palette-slots comp) (lexter/swatches:make-palette-slots :count 2))
    (lexter/swatches:allocate-palette-slot (lexter/panes::compositor-palette-slots comp) :taken)
    (signals lexter/swatches:palette-slots-exhausted
      (lexter/panes:compositor-initialize-windowless comp))))

(def-test a-compositor-s-cycle-clocks-call-for-frames-only-while-cells-cycle ()
  "LEXTER-D95: a compositor's two cycle clocks step at its CYCLE-RATES, 8 and
4 steps a second by default, and a step calls for a frame only while the
composed grid holds a cell that cycles."
  (let ((comp (make-tile-compositor '())))
    (is-false (lexter/panes::update-compositor-cycles comp 0.2d0))
    (is (equal '(1 0) (lexter/panes::compositor-cycle-steps comp)))
    (setf (lexter/panes::compositor-cycling comp) t)
    (is-true (lexter/panes::update-compositor-cycles comp 0.1d0))
    (is (equal '(2 1) (lexter/panes::compositor-cycle-steps comp)))
    (is-false (lexter/panes::update-compositor-cycles comp 0.01d0))))

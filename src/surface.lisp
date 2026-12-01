(in-package #:lexter/surface)

;;;; The API: records written by Lexter's own writers
;;;;
;;;; Chrome, decorators, function panes, and Common Lisp applications write
;;;; cells through these calls, which write records of the plain format, or
;;;; of the inline-color format when they are given colors (LEXTER-D82),
;;;; and, on a surface, the text cells beside them (LEXTER-D124). They take
;;;; codepoints, looked up in the target's atlas at the width the caller asks
;;;; for, by default the glyph's natural width (LEXTER-D117), or atlas
;;;; positions; a glyph that is wide is written as two halves, each naming the
;;;; atlas column it draws, so that callers never write halves by hand
;;;; (LEXTER-D126). A TARGET is a surface or the composed grid itself, which
;;;; keeps no text. A surface reaches the composed grid by COMPOSE-SURFACE,
;;;; which copies its rows (LEXTER-D107).
;;;;
;;;; While *CHECK-RECORDS* is true, as it is in debugging builds, every record
;;;; written is checked against the invariants of a record (LEXTER-D130).

;;; --------------------------------------------------------------------------
;;; Glyphs
;;; --------------------------------------------------------------------------

(defun %wide-glyph-p (target glyph)
  "True when GLYPH, an atlas position, begins a wide entry of TARGET's atlas."
  (let ((atlas (display-grid-atlas target)))
    (and atlas (lexter/atlas:atlas-glyph-wide-p atlas glyph) t)))

(defun char-glyph (target char &optional width)
  "The atlas position of CHAR, a character or codepoint, in TARGET's atlas, at
   WIDTH, 1 or 2, or by default its glyph's natural width (LEXTER-D117); the
   \"no glyph\" glyph for a character no font covers (LEXTER-D122). The second
   value is the width it is drawn at."
  (let* ((codepoint (if (characterp char) (char-code char) char))
         (atlas (display-grid-atlas target))
         (glyph (and atlas (lexter/atlas:atlas-glyph-index atlas codepoint width))))
    (cond (glyph (values glyph (if (lexter/atlas:atlas-glyph-wide-p atlas glyph) 2 1)))
          (t (values lexter/atlas:+no-glyph-position+ (or width 1))))))

;;; --------------------------------------------------------------------------
;;; Writing one cell's records and text
;;; --------------------------------------------------------------------------

(defun %set-text (target col row content wide)
  "Write the text cell at COL, ROW of TARGET, when it is a surface."
  (when (surface-p target)
    (write-text-cell (surface-text target) (cell-index target col row)
                     :content content :wide (if wide 1 0))))

(defun %write-blank (records index colors &key (swatch 0) (palette-slot 0) (background-slot 0))
  "Write record INDEX of RECORDS as a cell with no glyphs, in BACKGROUND-SLOT:
   of the inline-color format with COLORS, four colors #xRRGGBB, and
   otherwise of the plain format in SWATCH."
  (if colors
      (flet ((c (i shift) (ldb (byte 8 shift) (elt colors i))))
        (write-inline-record records index
          :palette-slot palette-slot :background-slot background-slot
          :c0 (:red (c 0 16) :green (c 0 8) :blue (c 0 0))
          :c1 (:red (c 1 16) :green (c 1 8) :blue (c 1 0))
          :c2 (:red (c 2 16) :green (c 2 8) :blue (c 2 0))
          :c3 (:red (c 3 16) :green (c 3 8) :blue (c 3 0))))
      (write-plain-record records index
        :swatch swatch :palette-slot palette-slot :background-slot background-slot)))

(defun %record-colors (records index)
  "The colors of record INDEX of RECORDS, as a list of four, when it is of
   the inline-color format, and otherwise NIL."
  (and (eq (record-format records index) :inline-colors)
       (multiple-value-list (inline-colors-of records index))))

(defun %break-pair (target col row)
  "Before the cell at COL, ROW of TARGET is written, empty the other half of
   the double-width glyph it is half of, keeping its swatch, or its colors
   in the inline-color format, so that no half is left alone (LEXTER-D126)."
  (let ((records (display-grid-records target)))
    (flet ((empty (c)
             (let ((index (cell-index target c row)))
               (%write-blank records index (%record-colors records index)
                             :swatch (read-record-common records index :swatch)
                             :palette-slot (read-record-common records index :palette-slot))
               (%set-text target c row 0 nil)
               (touch-row target row))))
      (cond ((and (continuation-p target col row) (plusp col))
             (empty (1- col)))
            ((and (wide-left-p target col row) (< (1+ col) (display-grid-cols target)))
             (empty (1+ col)))))))

(defun %check (target col row pair)
  (when *check-records*
    (check-record (display-grid-records target) (cell-index target col row)
                  :pair pair
                  :wide-first-column-p (lambda (glyph) (%wide-glyph-p target glyph)))))

(defun %write-glyphs (target col row glyphs &key (swatch 0) (background-slot 0)
                                                 (content 0) blink colors)
  "Write GLYPHS, a list of glyph words each (kind glyph selector slot-or-op
   reach), KIND :LAYER or :MASK, as the cell at COL, ROW of TARGET, with
   SWATCH, BACKGROUND-SLOT, and BLINK, and CONTENT as its text; with COLORS,
   a sequence of four colors #xRRGGBB, in the inline-color format, its
   slots those colors and SWATCH unused, three glyph words at most
   (LEXTER-D82). When any glyph begins a wide entry of the atlas and the next
   column is in TARGET, the cell is written as two halves, each glyph word of
   the right half naming the glyph's second column if it is wide, and itself
   if it is narrow (LEXTER-D126). Return the columns written, 1 or 2."
  (when (and colors (/= 4 (length colors)))
    (error "An inline-color cell takes four colors, one for each slot, not ~d."
           (length colors)))
  (when (and colors (> (length glyphs) +inline-glyph-words+))
    (error "An inline-color cell holds ~d glyph words; ~d were given."
           +inline-glyph-words+ (length glyphs)))
  (let* ((records (display-grid-records target))
         (cols (display-grid-cols target))
         (wide (and (some (lambda (g) (%wide-glyph-p target (second g))) glyphs)
                    (< (1+ col) cols)))
         (palette-slot (display-grid-palette-slot target)))
    (%break-pair target col row)
    (when wide
      (%break-pair target (1+ col) row))
    (flet ((write-half (c right)
             (let ((index (cell-index target c row)))
               (%write-blank records index colors :swatch swatch :palette-slot palette-slot
                                                  :background-slot background-slot)
               (patch-record-common records index :blink (if blink 1 0)
                                                  :wide (if wide 1 0) :right-half (if right 1 0)
                                                  :structure (length glyphs))
               (loop :for (kind glyph selector setting reach) :in glyphs
                     :for i :from 0
                     :for named = (if (and right (%wide-glyph-p target glyph)) (1+ glyph) glyph)
                     :do (ecase kind
                           (:layer
                            (when (plusp i)
                              (%set-type-bit records index i 0))
                            (setf (record-glyph records index i) named
                                  (record-selector records index i) selector
                                  (record-ink-slot records index i) setting))
                           (:mask
                            (%set-type-bit records index i 1)
                            (%set-mask records index i named selector setting reach)))))))
      (write-half col nil)
      (%set-text target col row content wide)
      (when wide
        (write-half (1+ col) t)
        (%set-text target (1+ col) row +continuation-marker+ t)))
    (touch-row target row)
    (%check target col row wide)
    (if wide 2 1)))

(defun %set-type-bit (records index i bit)
  "Set the type bit of glyph I, 1-5, of record INDEX of RECORDS, a record of
   a glyph format: bit 3 + I - 1 of byte 1 (LEXTER-D83)."
  (let ((structure (read-record-common records index :structure)))
    (patch-record-common records index
                         :structure (dpb bit (byte 1 (+ 2 i)) structure))))

(defun %set-mask (records index i glyph selector operation reach)
  (when (eq (record-format records index) :inline-colors)
    (return-from %set-mask
      (ecase i
        (1 (patch-inline-record records index (:g1 :glyph) glyph (:g1 :selector) selector
                                (:g1 :operation) operation (:g1 :reach) reach))
        (2 (patch-inline-record records index (:g2 :glyph) glyph (:g2 :selector) selector
                                (:g2 :operation) operation (:g2 :reach) reach)))))
  (ecase i
    (1 (patch-plain-record records index (:g1 :glyph) glyph (:g1 :selector) selector
                           (:g1 :operation) operation (:g1 :reach) reach))
    (2 (patch-plain-record records index (:g2 :glyph) glyph (:g2 :selector) selector
                           (:g2 :operation) operation (:g2 :reach) reach))
    (3 (patch-plain-record records index (:g3 :glyph) glyph (:g3 :selector) selector
                           (:g3 :operation) operation (:g3 :reach) reach))
    (4 (patch-plain-record records index (:g4 :glyph) glyph (:g4 :selector) selector
                           (:g4 :operation) operation (:g4 :reach) reach))
    (5 (patch-plain-record records index (:g5 :glyph) glyph (:g5 :selector) selector
                           (:g5 :operation) operation (:g5 :reach) reach))))

;;; --------------------------------------------------------------------------
;;; The calls
;;; --------------------------------------------------------------------------

(defun put-char (target col row char &key (swatch 0) (ink-slot 1) (background-slot 0)
                                          width underline blink colors)
  "Write CHAR, a character or codepoint, at COL, ROW of TARGET, in INK-SLOT
   over BACKGROUND-SLOT of SWATCH, at WIDTH, by default its glyph's natural
   width; with UNDERLINE, cut by the single underline as a mask in its color
   (LEXTER-D88); with BLINK, blinking (LEXTER-D94). With COLORS, a sequence
   of four colors #xRRGGBB, the slots take those colors in place of
   SWATCH's, in the inline-color format (LEXTER-D82). Return the columns it
   takes, 1 or 2."
  (let ((codepoint (if (characterp char) (char-code char) char))
        (glyph (char-glyph target char width)))
    (%write-glyphs target col row
                   (cons (list :layer glyph 0 ink-slot 0)
                         (and underline
                              (list (list :mask (lexter/atlas:line-glyph-position 0 1)
                                          0 :union 0))))
                   :swatch swatch :background-slot background-slot
                   :content codepoint :blink blink :colors colors)))

(defun put-string (target col row string &key (swatch 0) (ink-slot 1) (background-slot 0)
                                              underline blink colors)
  "Write the characters of STRING from COL, ROW of TARGET, each at its
   natural width, as PUT-CHAR does, with COLORS when given, as far as the row
   reaches. Return the column after the last written."
  (let ((c col)
        (cols (display-grid-cols target)))
    (loop :for char :across string
          :while (< c cols)
          :do (incf c (put-char target c row char :swatch swatch :ink-slot ink-slot
                                                  :background-slot background-slot
                                                  :underline underline :blink blink
                                                  :colors colors)))
    c))

(defun put-glyph (target col row glyph &key (swatch 0) (ink-slot 1) (background-slot 0)
                                            (content 0) colors)
  "Write GLYPH, an atlas position, at COL, ROW of TARGET, as one layer in
   INK-SLOT over BACKGROUND-SLOT of SWATCH, or of COLORS as PUT-CHAR takes
   them, two halves when it is wide; its text is CONTENT, by default none.
   Return the columns it takes."
  (%write-glyphs target col row (list (list :layer glyph 0 ink-slot 0))
                 :swatch swatch :background-slot background-slot :content content
                 :colors colors))

(defun %glyph-word (target spec)
  "The glyph word that SPEC describes, as %WRITE-GLYPHS takes it, and its
   codepoint, or NIL."
  (destructuring-bind (kind &key char glyph (selector 0) (ink-slot 1)
                                 (operation :union) (reach 0))
      spec
    (let ((position (or glyph (char-glyph target char)))
          (codepoint (and char (if (characterp char) (char-code char) char))))
      (values (ecase kind
                (:layer (list :layer position selector ink-slot 0))
                (:mask (list :mask position selector operation reach)))
              codepoint))))

(defun put-cell (target col row specs &key (swatch 0) (background-slot 0) text blink colors)
  "Write one cell of several glyphs at COL, ROW of TARGET: SPECS is a list of
   glyph words in order, each a layer followed by the masks that cut it
   (LEXTER-D85), as (:LAYER &key char glyph selector ink-slot) or
   (:MASK &key char glyph selector operation reach), naming the glyph by a
   character or an atlas position. The cell is two halves when any glyph is
   wide, each half drawing its own column of a wide glyph and the whole of a
   narrow one (LEXTER-D126). Its text is TEXT, by default the character of its
   last layer named by one. With COLORS, as PUT-CHAR takes them, the cell is
   of the inline-color format, of three glyph words at most (LEXTER-D82).
   Return the columns it takes."
  (let ((words '())
        (last-char nil))
    (dolist (spec specs)
      (multiple-value-bind (word codepoint) (%glyph-word target spec)
        (push word words)
        (when (and codepoint (eq (first spec) :layer))
          (setf last-char codepoint))))
    (%write-glyphs target col row (nreverse words)
                   :swatch swatch :background-slot background-slot :blink blink
                   :colors colors
                   :content (cond ((characterp text) (char-code text))
                                  (text)
                                  (last-char)
                                  (t 0)))))

(defun put-tile (target col row tile-set tile &key (swatch 0) (background-slot 0) colors
                                                   char (char-ink-slot 3) blink)
  "Write TILE, a tile number of TILE-SET, with its top-left cell at COL, ROW of
   TARGET, whose atlas was packed with TILE-SET (LEXTER-DRAFT-glyph-tiles-D1):
   in each cell the tile takes, as far as TARGET reaches, a layer for each of
   its colors 1-3 that has ink there, in the ink slot of its value, over
   BACKGROUND-SLOT of SWATCH, or of COLORS, four colors #xRRGGBB, in the
   inline-color format (LEXTER-DRAFT-glyph-tiles-D3). With CHAR, a character
   or codepoint, the tile's top-left cell has it drawn over the tile, narrow,
   in CHAR-INK-SLOT, and holds it as its text; every other cell holds the
   tile's stand-in (LEXTER-DRAFT-glyph-tiles-D5). With BLINK, the topmost
   layer of each cell blinks (LEXTER-D94). Return the columns and the rows
   the tile takes."
  (let* ((layout (lexter/atlas:atlas-tile-layout (display-grid-atlas target) tile-set))
         (cols (lexter/atlas:tile-layout-cols layout))
         (rows (lexter/atlas:tile-layout-rows layout))
         (cells (aref (lexter/atlas:tile-layout-cells layout) tile))
         (stand-in (lexter/atlas:tile-stand-in tile-set tile)))
    (dotimes (dy rows)
      (dotimes (dx cols)
        (let ((c (+ col dx))
              (r (+ row dy)))
          (when (and (< -1 c (display-grid-cols target)) (< -1 r (display-grid-rows target)))
            (let ((glyphs (mapcar (lambda (g) (list :layer (car g) 0 (cdr g) 0))
                                  (aref cells (+ (* dy cols) dx))))
                  (text stand-in))
              (when (and char (zerop dx) (zerop dy))
                (setf glyphs (append glyphs (list (list :layer (char-glyph target char 1)
                                                        0 char-ink-slot 0)))
                      text (if (characterp char) (char-code char) char)))
              (%write-glyphs target c r glyphs
                             :swatch swatch :background-slot background-slot
                             :content text :blink blink :colors colors))))))
    (values cols rows)))

(defun fill-cells (target col row cols rows &key (swatch 0) (background-slot 0) colors)
  "Make the COLS by ROWS cells from COL, ROW of TARGET solid, with no glyphs,
   in BACKGROUND-SLOT of SWATCH, or of COLORS as PUT-CHAR takes them, and
   their text empty (LEXTER-D86)."
  (when (and colors (/= 4 (length colors)))
    (error "An inline-color cell takes four colors, one for each slot, not ~d."
           (length colors)))
  (loop :for r :from row :below (min (+ row rows) (display-grid-rows target))
        :do (loop :for c :from col :below (min (+ col cols) (display-grid-cols target))
                  :do (%break-pair target c r)
                      (%write-blank (display-grid-records target) (cell-index target c r) colors
                                    :swatch swatch :palette-slot (display-grid-palette-slot target)
                                    :background-slot background-slot)
                      (%set-text target c r 0 nil))
            (touch-row target r)))

(defun clear-cells (target col row cols rows)
  "Make the COLS by ROWS cells from COL, ROW of TARGET records of zeros, blank
   in global swatch 0, with their text empty."
  (fill-cells target col row cols rows))

;;; --------------------------------------------------------------------------
;;; Reading a surface's text
;;; --------------------------------------------------------------------------

(defun surface-char (surface col row)
  "The content of the text cell at COL, ROW of SURFACE: its codepoint, 0 when
   it is empty, or the continuation marker."
  (read-text-cell (surface-text surface) (cell-index surface col row) :content))

(defun surface-string (surface row &key (start 0) end)
  "The text of ROW of SURFACE from column START to END, without the
   continuations of wide characters, empty cells as spaces."
  (with-output-to-string (out)
    (loop :for col :from start :below (or end (display-grid-cols surface))
          :for content = (surface-char surface col row)
          :unless (= content +continuation-marker+)
            :do (write-char (if (zerop content) #\Space (code-char content)) out))))

;;; --------------------------------------------------------------------------
;;; Composing a surface into the grid
;;; --------------------------------------------------------------------------

(defun compose-surface (surface grid col row &key (cols (display-grid-cols surface))
                                                  (rows (display-grid-rows surface)))
  "Copy the records of SURFACE's first COLS by ROWS cells into GRID with its
   origin at COL, ROW, as far as GRID reaches, unchanged: they hold global
   swatch indices and their own palette slot (LEXTER-D107, LEXTER-D100). Each
   row of GRID written takes a new stamp. A wide glyph whose right half falls
   past what is copied loses its pair, its left half drawn narrow."
  (let* ((width (min cols (display-grid-cols surface) (max 0 (- (display-grid-cols grid) col))))
         (height (min rows (display-grid-rows surface) (max 0 (- (display-grid-rows grid) row)))))
    (when (plusp width)
      (dotimes (r height)
        (copy-records (display-grid-records surface) (cell-index surface 0 r)
                      (display-grid-records grid) (cell-index grid col (+ row r)) width)
        (when (wide-left-p grid (+ col width -1) (+ row r))
          (patch-record-common (display-grid-records grid) (cell-index grid (+ col width -1) (+ row r))
                               :wide 0))
        (touch-row grid (+ row r))))
    grid))

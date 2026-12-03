(in-package #:lexter/atlas)

;;;; Glyph atlas: packs bitmaps from an ordered list of PCF fonts into a
;;;; single GL_R8 texture.  The first font in the list that covers a given
;;;; codepoint wins.  A font whose cell one integer enlarges to the first
;;;; font's, on both axes, is enlarged by it (LEXTER-DRAFT-multi-scale-fonts-D1).
;;;; Packing needs no GL (PACK-ATLAS); UPLOAD-ATLAS makes the texture.
;;;;
;;;; Positions 0-63 are reserved for glyphs Lexter generates itself, and a
;;;; font's glyphs begin at position 64 (LEXTER-D89):
;;;;
;;;;   0      the empty glyph, every cell's blank
;;;;   1-4    cursor glyphs: full block, underline, bar, outlined block
;;;;   5      the replacement glyph: a wide glyph whose ink cannot fit one cell
;;;;   6      the "no glyph" glyph: a character no font in the chain covers
;;;;   7-8    the outlined block's left and right halves, the hollow cursor
;;;;          over a double-width character (LEXTER-DRAFT-cell-model-D20)
;;;;   8-63   line glyphs, at 8 + 8 x style + flags, flags never 0; style 0
;;;;          with flag 1, the single underline at 9, is the one generated so
;;;;          far
;;;;
;;;; Generated glyph K is named by the value #x110000 + K in the codepoint
;;;; table, beyond Unicode, so that no host can print one and no font can
;;;; displace one.
;;;;
;;;; Glyphs are fitted to the widths of the atlas's width policy (LEXTER-D117):
;;;; where Unicode's table gives a codepoint another width than the glyph of
;;;; the first font that covers it, the first font whose glyph has that width is
;;;; used; failing that, a narrow glyph is centred in a wide entry, and a wide
;;;; glyph whose ink fits one cell is cropped to a window centred on its ink, or
;;;; else drawn as the replacement glyph. The fitting is done when the atlas is
;;;; packed, so it is deterministic.

;;; --------------------------------------------------------------------------
;;; Generated glyphs
;;; --------------------------------------------------------------------------

(defconstant +generated-glyph-base+ #x110000
  "The name of generated glyph 0; generated glyph K is named this plus K.")
(defconstant +first-font-position+ 64
  "The first atlas position of a font's glyphs; 0-63 are generated glyphs.")

(defconstant +empty-glyph+            #x110000 "Name of the empty glyph, position 0.")
(defconstant +cursor-block-glyph+     #x110001 "Name of the full block cursor glyph, position 1.")
(defconstant +cursor-underline-glyph+ #x110002 "Name of the underline cursor glyph, position 2.")
(defconstant +cursor-bar-glyph+       #x110003 "Name of the bar (I-beam) cursor glyph, position 3.")
(defconstant +cursor-outline-glyph+   #x110004 "Name of the outlined block cursor glyph, position 4.")
(defconstant +replacement-glyph+      #x110005 "Name of the replacement glyph, position 5.")
(defconstant +no-glyph-glyph+         #x110006 "Name of the \"no glyph\" glyph, position 6.")
(defconstant +cursor-outline-left-glyph+  #x110007
  "Name of the outlined block's left half, open on the right, position 7: the
   hollow cursor's glyph in the left cell of a double-width character
   (LEXTER-DRAFT-cell-model-D20).")
(defconstant +cursor-outline-right-glyph+ #x110008
  "Name of the outlined block's right half, open on the left, position 8: the
   hollow cursor's glyph in the right cell of a double-width character, the
   left half's position plus 1, as a wide glyph's columns are (LEXTER-D126).")

(defconstant +empty-glyph-position+       0 "Atlas position of the empty glyph.")
(defconstant +replacement-glyph-position+ 5 "Atlas position of the replacement glyph.")
(defconstant +no-glyph-position+          6 "Atlas position of the \"no glyph\" glyph.")

(defconstant +underline-glyph+          #x110009 "Name of the single underline, position 9.")

(defun line-glyph-position (style flags)
  "The atlas position of the line glyph of line STYLE, 0-6, and FLAGS, 1-7:
   bit 0 underline, bit 1 strikethrough, bit 2 overline (LEXTER-D89)."
  (+ 8 (* 8 style) flags))

(defstruct atlas
  "GPU glyph atlas."
  (texture-id  0  :type (unsigned-byte 32))
  (cell-width  0  :type (unsigned-byte 16))
  (cell-height 0  :type (unsigned-byte 16))
  (cols        0  :type (unsigned-byte 16))  ; atlas width in glyph columns (single-width units)
  (rows        0  :type (unsigned-byte 16))  ; atlas height in glyph rows
  ;; hash: codepoint -> atlas position of the glyph of the first font that
  ;; covers it, at its natural width; also the names of the generated glyphs
  (codepoint-table (make-hash-table :test 'eql) :type hash-table)
  ;; hash: codepoint -> atlas position of its glyph at the width the width
  ;; policy gives it, for the codepoints whose natural glyph has another width
  (fitted-table (make-hash-table :test 'eql) :type hash-table)
  ;; The width policy the glyphs were fitted to
  (width-policy lexter/width:*default-width-policy*)
  ;; hash: atlas-position -> t for double-wide glyphs. NIL if none.
  (wide-set    nil :type (or null hash-table))
  ;; hash: atlas-position -> pixel-array for texture rebuilds
  (position-pixels (make-hash-table :test 'eql) :type hash-table)
  ;; hash: tile set -> its TILE-LAYOUT, for the tile sets packed with the
  ;; fonts (LEXTER-DRAFT-glyph-tiles-D1); NIL if none
  (tile-layouts nil :type (or null hash-table))
  ;; The atlas positions of the tile glyphs, START below END; both 0 if none
  (tile-start 0 :type (unsigned-byte 32))
  (tile-end   0 :type (unsigned-byte 32))
  ;; The tile texture of the tile format (LEXTER-D91): each tile's values, a
  ;; cell's worth, from tile 1, and the GL texture made of them, 0 if none
  (tiles #(nil) :type simple-vector)
  (tile-texture-id 0 :type (unsigned-byte 32)))

(defun atlas-glyph-wide-p (atlas glyph-index)
  "Return T if the glyph at GLYPH-INDEX is double-wide."
  (let ((ws (atlas-wide-set atlas)))
    (and ws (gethash glyph-index ws))))

(defun atlas-glyph-index (atlas codepoint &optional width)
  "Return the atlas position of CODEPOINT's glyph, or NIL if no font covers it.
   Without WIDTH, the glyph of the first font that covers CODEPOINT, at its
   natural width, as Lexter's own writers draw it by default; with WIDTH, 1 or
   2, the glyph fitted to that width, as the VT handler draws a character at
   the width the width table gives it (LEXTER-D117)."
  (let ((natural (gethash codepoint (atlas-codepoint-table atlas))))
    (if (or (null natural) (null width) (zerop width)
            (= width (if (atlas-glyph-wide-p atlas natural) 2 1)))
        natural
        (or (gethash codepoint (atlas-fitted-table atlas)) natural))))

;;; Pixels of the generated glyphs, each CELL-W by CELL-H, 0 or 255

(defun %blank-pixels (cell-w cell-h)
  (make-array (* cell-w cell-h) :element-type '(unsigned-byte 8) :initial-element 0))

(defun %make-block-cursor (cell-w cell-h)
  "Generate a solid block cursor (fully filled cell)."
  (make-array (* cell-w cell-h)
              :element-type '(unsigned-byte 8)
              :initial-element 255))

(defun %make-underline-cursor (cell-w cell-h &key (thickness 2))
  "Generate an underline cursor (bottom THICKNESS rows filled)."
  (let ((pixels (%blank-pixels cell-w cell-h)))
    (loop :for row :from (max 0 (- cell-h thickness)) :below cell-h
          :do (loop :for col :from 0 :below cell-w
                    :do (setf (aref pixels (+ (* row cell-w) col)) 255)))
    pixels))

(defun %make-bar-cursor (cell-w cell-h &key (width 2))
  "Generate a vertical bar (I-beam) cursor (left WIDTH columns filled)."
  (let ((pixels (%blank-pixels cell-w cell-h)))
    (loop :for row :from 0 :below cell-h
          :do (loop :for col :from 0 :below (min width cell-w)
                    :do (setf (aref pixels (+ (* row cell-w) col)) 255)))
    pixels))

(defun %draw-box (pixels cell-w left top right bottom)
  "Draw the outline of the box from LEFT, TOP to RIGHT, BOTTOM, inclusive."
  (loop :for col :from left :to right
        :do (setf (aref pixels (+ (* top cell-w) col)) 255
                  (aref pixels (+ (* bottom cell-w) col)) 255))
  (loop :for row :from top :to bottom
        :do (setf (aref pixels (+ (* row cell-w) left)) 255
                  (aref pixels (+ (* row cell-w) right)) 255))
  pixels)

(defun %inset-box (cell-w cell-h)
  "The bounds LEFT, TOP, RIGHT, BOTTOM of a box inset by a pixel from the cell's
   edges, or the cell's own edges when it is too small to inset."
  (if (and (>= cell-w 4) (>= cell-h 4))
      (values 1 1 (- cell-w 2) (- cell-h 2))
      (values 0 0 (1- cell-w) (1- cell-h))))

(defun %make-outline-cursor (cell-w cell-h)
  "Generate an outlined block cursor: the cell's edges, a pixel wide."
  (%draw-box (%blank-pixels cell-w cell-h) cell-w 0 0 (1- cell-w) (1- cell-h)))

(defun %make-outline-half (cell-w cell-h side)
  "Generate one half of an outlined block two cells wide: the cell's top and
   bottom edges, and its left edge for SIDE :LEFT or its right edge for
   :RIGHT, each a pixel wide, so that the two halves side by side draw one
   box (LEXTER-DRAFT-cell-model-D20)."
  (let ((pixels (%blank-pixels cell-w cell-h))
        (edge (if (eq side :left) 0 (1- cell-w))))
    (dotimes (col cell-w)
      (setf (aref pixels col) 255
            (aref pixels (+ (* (1- cell-h) cell-w) col)) 255))
    (dotimes (row cell-h)
      (setf (aref pixels (+ (* row cell-w) edge)) 255))
    pixels))

(defun %make-no-glyph-glyph (cell-w cell-h)
  "Generate the \"no glyph\" glyph: an empty box inset from the cell's edges."
  (multiple-value-bind (left top right bottom) (%inset-box cell-w cell-h)
    (%draw-box (%blank-pixels cell-w cell-h) cell-w left top right bottom)))

(defun %make-replacement-glyph (cell-w cell-h)
  "Generate the replacement glyph: the inset box crossed by its diagonals, or,
   in a cell too narrow for the diagonals to show inside the box, the box
   filled, or, in a cell so small that the box is already solid, a
   checkerboard, so that it never looks like the \"no glyph\" glyph."
  (multiple-value-bind (left top right bottom) (%inset-box cell-w cell-h)
    (let ((pixels (%draw-box (%blank-pixels cell-w cell-h) cell-w left top right bottom))
          (span (max 1 (- bottom top))))
      (loop :for row :from top :to bottom
            :for col = (+ left (round (* (- right left) (- row top)) span))
            :do (setf (aref pixels (+ (* row cell-w) col)) 255
                      (aref pixels (+ (* row cell-w) (- (+ left right) col))) 255))
      (when (equalp pixels (%make-no-glyph-glyph cell-w cell-h))
        (loop :for row :from top :to bottom
              :do (loop :for col :from left :to right
                        :do (setf (aref pixels (+ (* row cell-w) col)) 255))))
      (when (equalp pixels (%make-no-glyph-glyph cell-w cell-h))
        (dotimes (row cell-h)
          (dotimes (col cell-w)
            (setf (aref pixels (+ (* row cell-w) col))
                  (if (evenp (+ row col)) 255 0)))))
      pixels)))

(defun %make-underline (cell-w cell-h ascent)
  "Generate the single underline: rows beginning just below the baseline, at
   row ASCENT, max(1, CELL-H / 16) thick, and inside the cell. The font's XLFD
   UNDERLINE_POSITION and UNDERLINE_THICKNESS are not read yet (LEXTER-D89)."
  (let* ((pixels (%blank-pixels cell-w cell-h))
         (thickness (max 1 (floor cell-h 16)))
         (top (max 0 (min ascent (- cell-h thickness)))))
    (loop :for row :from top :below (min cell-h (+ top thickness))
          :do (loop :for col :from 0 :below cell-w
                    :do (setf (aref pixels (+ (* row cell-w) col)) 255)))
    pixels))

(defun %generated-glyphs (cell-w cell-h ascent)
  "The generated glyphs, as a list of (position pixels)."
  (list (list 0 (%blank-pixels cell-w cell-h))
        (list 1 (%make-block-cursor cell-w cell-h))
        (list 2 (%make-underline-cursor cell-w cell-h))
        (list 3 (%make-bar-cursor cell-w cell-h))
        (list 4 (%make-outline-cursor cell-w cell-h))
        (list 5 (%make-replacement-glyph cell-w cell-h))
        (list 6 (%make-no-glyph-glyph cell-w cell-h))
        (list 7 (%make-outline-half cell-w cell-h :left))
        (list 8 (%make-outline-half cell-w cell-h :right))
        (list (line-glyph-position 0 1) (%make-underline cell-w cell-h ascent))))

;;;; Builder
;;;;
;;;; Packing, which assigns each glyph its atlas position and keeps its pixels,
;;;; is separate from uploading the texture, so that an atlas can be packed
;;;; with no GL context (LEXTER-DRAFT-cell-model-revision-D22). PACK-ATLAS takes
;;;; its column count from its caller; BUILD-ATLAS derives one from the GPU's
;;;; maximum texture size, packs, and uploads.

(defun %chain-scales (fonts)
  "The cell width and height of the font chain FONTS, its first font's, and
   the scale of each font, in order: the integer by which a font's cell,
   enlarged on both axes, becomes the first font's, 1 for a font of the same
   cell (LEXTER-DRAFT-multi-scale-fonts-D1). Signals an error for a font whose
   cell no integer enlarges to the first font's."
  (assert fonts () "At least one font required")
  (let* ((primary (first fonts))
         (cell-w  (bitmap-font-cell-width  primary))
         (cell-h  (bitmap-font-cell-height primary)))
    (values cell-w cell-h
            (mapcar (lambda (font)
                      (let ((w (bitmap-font-cell-width font))
                            (h (bitmap-font-cell-height font)))
                        (multiple-value-bind (sx rx) (floor cell-w (max 1 w))
                          (multiple-value-bind (sy ry) (floor cell-h (max 1 h))
                            (unless (and (zerop rx) (zerop ry) (= sx sy) (plusp sx))
                              (error "A font of cells ~dx~d cannot join a chain of cells ~dx~d: ~
                                      a font's cell must enlarge to the first font's by one ~
                                      integer on both axes."
                                     w h cell-w cell-h))
                            sx))))
                    fonts))))

(defun %scale-pixels (pixels width height scale)
  "PIXELS, a glyph WIDTH by HEIGHT pixels, row-major, enlarged SCALE times on
   both axes by repeating each pixel; PIXELS itself at a scale of 1."
  (if (= scale 1)
      pixels
      (let* ((out-w (* width scale))
             (out (make-array (* out-w height scale) :element-type '(unsigned-byte 8))))
        (dotimes (row (* height scale) out)
          (let ((src (* (floor row scale) width))
                (dst (* row out-w)))
            (dotimes (col out-w)
              (setf (aref out (+ dst col)) (aref pixels (+ src (floor col scale))))))))))

(defun %font-glyph (font codepoint &optional (scale 1))
  "FONT's glyph for CODEPOINT as its pixels and its width, 1 or 2, or NIL;
   enlarged SCALE times, so that it fills a cell of a chain whose first font's
   cell is SCALE times FONT's (LEXTER-DRAFT-multi-scale-fonts-D1)."
  (let ((index (gethash codepoint (bitmap-font-encoding font))))
    (when index
      (let ((width (if (and (bitmap-font-wide-glyphs font)
                            (gethash index (bitmap-font-wide-glyphs font)))
                       2 1)))
        (values (%scale-pixels (aref (bitmap-font-bitmaps font) index)
                               (* width (bitmap-font-cell-width font))
                               (bitmap-font-cell-height font)
                               scale)
                width)))))

(defun %pad-glyph (pixels cell-w cell-h)
  "A wide glyph holding the narrow glyph PIXELS centred, at column CELL-W / 2."
  (let ((wide (make-array (* 2 cell-w cell-h) :element-type '(unsigned-byte 8)
                                              :initial-element 0))
        (offset (floor cell-w 2)))
    (dotimes (row cell-h wide)
      (dotimes (col cell-w)
        (setf (aref wide (+ (* row 2 cell-w) offset col))
              (aref pixels (+ (* row cell-w) col)))))))

(defun %crop-glyph (pixels cell-w cell-h)
  "A narrow glyph cropped from the wide glyph PIXELS: the window of CELL-W
   columns centred on its ink, when the ink fits in it; otherwise NIL."
  (let* ((width (* 2 cell-w))
         (inked (loop :for col :below width
                      :when (loop :for row :below cell-h
                                  :thereis (plusp (aref pixels (+ (* row width) col))))
                        :collect col))
         (start (if inked
                    (let ((lo (first inked)) (hi (car (last inked))))
                      (when (<= (1+ (- hi lo)) cell-w)
                        (max 0 (min cell-w (floor (- (+ lo hi 1) cell-w) 2)))))
                    (floor cell-w 2))))
    (when start
      (let ((narrow (make-array (* cell-w cell-h) :element-type '(unsigned-byte 8))))
        (dotimes (row cell-h narrow)
          (dotimes (col cell-w)
            (setf (aref narrow (+ (* row cell-w) col))
                  (aref pixels (+ (* row width) start col)))))))))

(defun %plan-atlas (fonts width-policy)
  "Plan the font glyphs of an atlas for the font chain FONTS, fitted to
   WIDTH-POLICY. Returns, in packing order, a list of (kind codepoint pixels
   wide-p), KIND being :NATURAL for the glyph of the first font that covers the
   codepoint, :FITTED for its glyph at the width the policy gives it, or
   :REPLACEMENT for a codepoint that the replacement glyph stands for at that
   width (with no pixels); and the cell width and height."
  (multiple-value-bind (cell-w cell-h scales) (%chain-scales fonts)
    (let ((seen (make-hash-table :test 'eql))
          (natural '())
          (fitted '())
          (chain (mapcar #'cons fonts scales)))
      (loop :for (font . scale) :in chain :do
        (maphash (lambda (codepoint index)
                   (declare (ignore index))
                   (unless (gethash codepoint seen)
                     (setf (gethash codepoint seen) t)
                     (multiple-value-bind (pixels width) (%font-glyph font codepoint scale)
                       (push (list :natural codepoint pixels (= width 2)) natural)
                       (let ((wanted (lexter/width:char-width codepoint width-policy)))
                         (when (and (/= wanted 0) (/= wanted width))
                           (push (%fit-glyph chain codepoint pixels wanted cell-w cell-h)
                                 fitted))))))
                 (bitmap-font-encoding font)))
      (values (append (nreverse natural) (nreverse fitted)) cell-w cell-h))))

(defun %fit-glyph (chain codepoint pixels wanted cell-w cell-h)
  "The plan entry for CODEPOINT at the WANTED width, whose first glyph PIXELS
   has the other width: the first font of CHAIN, a list of fonts and their
   scales, whose glyph has the wanted width, enlarged by its scale, or else
   PIXELS padded or cropped, or else the replacement glyph."
  (loop :for (font . scale) :in chain :do
    (multiple-value-bind (candidate width) (%font-glyph font codepoint scale)
      (when (and candidate (= width wanted))
        (return-from %fit-glyph (list :fitted codepoint candidate (= wanted 2))))))
  (if (= wanted 2)
      (list :fitted codepoint (%pad-glyph pixels cell-w cell-h) t)
      (let ((cropped (%crop-glyph pixels cell-w cell-h)))
        (if cropped
            (list :fitted codepoint cropped nil)
            (list :replacement codepoint nil nil)))))

;;; --------------------------------------------------------------------------
;;; Tile sets (LEXTER-DRAFT-glyph-tiles)
;;; --------------------------------------------------------------------------
;;;
;;; A tile set's tiles are pictures of up to four colors, each pixel a value
;;; 0-3, 0 the cell's background. They are packed into the atlas after the
;;; fonts' glyphs, as one-bit glyphs: each tile is enlarged by its set's
;;; scale, each pixel repeated, and sliced into the atlas's cells, and each
;;; slice of each of its colors 1-3 that has ink becomes a narrow glyph,
;;; drawn as a layer in the ink slot of its color's value
;;; (LEXTER-DRAFT-glyph-tiles-D3). The glyphs are named from +TILE-NAME-BASE+,
;;; beyond Unicode and the generated glyphs' names, so that no host can print
;;; one, and they take a run of atlas positions of their own, by which the
;;; cursor knows a tile's cell (LEXTER-DRAFT-glyph-tiles-D6).

(defconstant +tile-name-base+ #x200000
  "The name of an atlas's first tile glyph; its tile glyphs are named from it
   upward, in the order they are packed.")

(defconstant +max-tile-scale+ 8
  "The largest scale a tile set is enlarged by when none is given.")

(defstruct (tile-set (:constructor %make-tile-set))
  "Tiles, each WIDTH by HEIGHT pixels, packed into an atlas with its fonts: of
   KIND :GLYPHS, up to four colors drawn as one-bit glyphs
   (LEXTER-DRAFT-glyph-tiles), or of KIND :TILES, values 0-15 drawn from the
   tile texture by records of the tile format (LEXTER-D91)."
  (name   nil)
  (kind   :glyphs :type (member :glyphs :tiles))
  (width  1 :type (integer 1))
  (height 1 :type (integer 1))
  ;; The scale to enlarge the tiles by, or NIL for the smallest that fits
  (scale  nil :type (or null (integer 1)))
  ;; Each tile's pixels, row-major, each a value 0-3
  (tiles     #() :type simple-vector)
  ;; Each tile's stand-in, the codepoint its cells hold as text
  (stand-ins #() :type simple-vector)
  ;; Each tile's colors #xRRGGBB: of a set of glyphs, those of its values
  ;; 1-3, as its sheet drew them; of a set of the tile format, those of the 16
  ;; color positions, or NIL for the set's palette
  (colors    #() :type simple-vector)
  ;; Of the tile format (LEXTER-D91, LEXTER-D95): the 16 colors #xRRGGBB of the
  ;; color positions the set's values reach, the offset its values are drawn
  ;; at, in whole swatches, its transparent value's field, or NIL for a set
  ;; drawn opaque, and the cycles it is drawn with
  (palette   nil)
  (offset    0 :type (integer 0 3))
  (transparency nil :type (or null (integer 0 3)))
  (cycle-a   0 :type (integer 0 3))
  (cycle-b   0 :type (integer 0 3))
  (grouping  0 :type bit)
  ;; The tile palette the set is drawn in, once bound (BIND-TILE-SETS)
  (tile-palette nil))

(defun %color-value (color)
  "COLOR, an integer #xRRGGBB or a list of red, green, and blue, as an
   integer."
  (if (listp color)
      (destructuring-bind (r g b) color (logior (ash r 16) (ash g 8) b))
      color))

(defun make-tile-set (tiles &key width height scale stand-ins colors name (kind :glyphs)
                                 palette (offset 0) transparency
                                 (cycle-a 0) (cycle-b 0) (grouping 0))
  "A tile set of TILES, a sequence of pixel arrays, each WIDTH by HEIGHT
   values, row-major: 0-3 for KIND :GLYPHS, drawn as one-bit glyphs, and 0-15
   for KIND :TILES, drawn by records of the tile format (LEXTER-D91). SCALE,
   when given, is the integer to enlarge them by; by default it is the
   smallest that fits the atlas's cells (TILE-SET-FIT). STAND-INS gives each
   tile the character its cells hold as text, as a sequence whose Nth
   element, a character or codepoint, is tile N's, or as an alist of tile
   numbers and characters; a tile it does not name stands in as a space
   (LEXTER-DRAFT-glyph-tiles-D5). COLORS, a sequence, gives each tile its
   colors, as a list of #xRRGGBB: of glyphs, those of its values 1-3; of the
   tile format, those of the 16 color positions, or NIL for PALETTE.

   Of KIND :TILES: PALETTE, up to 16 colors #xRRGGBB or lists of red, green,
   and blue, the colors of the color positions from the set's OFFSET, in
   whole swatches, which its values are drawn at, the positions it does not
   reach, and those it gives as NIL, left empty; TRANSPARENCY, the field
   whose value 4 x TRANSPARENCY is transparent where the set is the top tile,
   or NIL for a set drawn as the bottom tile; and CYCLE-A, CYCLE-B, and
   GROUPING, the color cycles it is drawn with (LEXTER-D95)."
  (check-type width (integer 1))
  (check-type height (integer 1))
  (check-type scale (or null (integer 1)))
  (let* ((tiles (coerce tiles 'simple-vector))
         (count (length tiles))
         (codes (make-array count :initial-element #x20))
         (top-value (if (eq kind :tiles) 15 3)))
    (loop :for tile :across tiles
          :for i :from 0
          :do (unless (= (length tile) (* width height))
                (error "Tile ~d has ~d pixels; a tile of ~dx~d has ~d."
                       i (length tile) width height (* width height)))
              (unless (every (lambda (v) (<= 0 v top-value)) tile)
                (error "Tile ~d has a value beyond 0-~d." i top-value)))
    (flet ((code (c) (if (characterp c) (char-code c) c)))
      (if (and (listp stand-ins) (consp (first stand-ins)))
          (loop :for (i . c) :in stand-ins
                :do (setf (aref codes i) (code c)))
          (loop :for c :in (coerce (or stand-ins '()) 'list)
                :for i :from 0 :below count
                :when c :do (setf (aref codes i) (code c)))))
    (%make-tile-set :name name :kind kind :width width :height height :scale scale
                    :tiles (map 'simple-vector
                                (lambda (tile) (coerce tile '(simple-array (unsigned-byte 8) (*))))
                                tiles)
                    :stand-ins codes
                    :colors (let ((c (make-array count :initial-element nil)))
                              (replace c (coerce (or colors '()) 'simple-vector))
                              c)
                    :palette (and (eq kind :tiles)
                                  (let ((p (make-array 16 :initial-element nil)))
                                    (loop :for color :in (coerce (or palette '()) 'list)
                                          :for k :from (* 4 offset) :below 16
                                          :when color
                                            :do (setf (aref p k) (%color-value color)))
                                    p))
                    :offset offset :transparency transparency
                    :cycle-a cycle-a :cycle-b cycle-b :grouping grouping)))

(defun matrix-tiles (matrix tile-width tile-height &key map count)
  "The tiles of MATRIX, a sheet of values, rows by columns, as a list of pixel
   arrays TILE-WIDTH by TILE-HEIGHT, row-major, read row by row of the sheet,
   COUNT of them or all: each value mapped by MAP, a function or a vector
   indexed by value, or as it is (LEXTER-DRAFT-tile-format)."
  (let* ((down (floor (array-dimension matrix 0) tile-height))
         (across (floor (array-dimension matrix 1) tile-width))
         (total (min (* down across) (or count (* down across))))
         (map (etypecase map
                (null #'identity)
                (function map)
                (vector (lambda (v) (aref map v))))))
    (loop :for n :below total
          :collect (multiple-value-bind (ty tx) (floor n across)
                     (let ((pixels (make-array (* tile-width tile-height)
                                               :element-type '(unsigned-byte 8))))
                       (dotimes (y tile-height pixels)
                         (dotimes (x tile-width)
                           (setf (aref pixels (+ (* y tile-width) x))
                                 (funcall map (aref matrix (+ (* ty tile-height) y)
                                                    (+ (* tx tile-width) x)))))))))))

(defun tile-set-count (tile-set)
  "The number of tiles in TILE-SET."
  (length (tile-set-tiles tile-set)))

(defun tile-stand-in (tile-set tile)
  "The codepoint that the cells of TILE of TILE-SET hold as text."
  (aref (tile-set-stand-ins tile-set) tile))

(defun tile-colors (tile-set tile)
  "The colors of TILE of TILE-SET's values 1-3, as its sheet drew them, a
   list of #xRRGGBB, or NIL."
  (aref (tile-set-colors tile-set) tile))

(defun tile-set-fit (tile-set cell-w cell-h)
  "The scale TILE-SET's tiles are enlarged by in cells of CELL-W by CELL-H,
   and the cells a tile then takes across and down: the set's scale, or by
   default the smallest integer, at most +MAX-TILE-SCALE+, by which a tile
   becomes a whole number of cells on both axes. Signals an error when the
   set's scale, or every scale tried, would leave a fraction of a cell
   (LEXTER-O51, LEXTER-DRAFT-glyph-tiles-D2)."
  (let ((w (tile-set-width tile-set))
        (h (tile-set-height tile-set)))
    (flet ((fits (s) (and (zerop (mod (* s w) cell-w)) (zerop (mod (* s h) cell-h)))))
      (let ((scale (or (tile-set-scale tile-set)
                       (loop :for s :from 1 :to +max-tile-scale+
                             :when (fits s) :return s))))
        (unless (and scale (fits scale))
          (error "Tiles of ~dx~d cannot be fitted to cells of ~dx~d~@[ at scale ~d~]: ~
                  a tile, enlarged by an integer, must be a whole number of cells ~
                  across and down~:[, at a scale of at most ~d~;~]."
                 w h cell-w cell-h (tile-set-scale tile-set)
                 (tile-set-scale tile-set) +max-tile-scale+))
        (values scale (/ (* scale w) cell-w) (/ (* scale h) cell-h))))))

(defstruct tile-layout
  "Where a tile set's glyphs lie in an atlas: its scale, the cells a tile
   takes across and down, and for each tile, a vector of its cells, row by
   row, each a list of (position . value), the glyph of each of its colors
   that has ink in that cell, by value."
  (scale 1 :type (integer 1))
  (cols  1 :type (integer 1))
  (rows  1 :type (integer 1))
  (cells #() :type simple-vector))

(defun %tile-slice (tile w scale value cx cy cell-w cell-h)
  "The pixels of cell CX, CY of TILE, W pixels wide, enlarged SCALE times,
   255 where its pixel is VALUE and 0 elsewhere; or NIL when none is."
  (let ((pixels (make-array (* cell-w cell-h) :element-type '(unsigned-byte 8)
                                              :initial-element 0))
        (ink nil))
    (dotimes (y cell-h)
      (let ((src (* (floor (+ (* cy cell-h) y) scale) w)))
        (dotimes (x cell-w)
          (when (= value (aref tile (+ src (floor (+ (* cx cell-w) x) scale))))
            (setf (aref pixels (+ (* y cell-w) x)) 255
                  ink t)))))
    (and ink pixels)))

(defun %plan-tiles (tile-sets cell-w cell-h)
  "Plan the tile glyphs of TILE-SETS of glyphs in cells of CELL-W by CELL-H: a list, in
   packing order, of (:tile name pixels nil), named from +TILE-NAME-BASE+, and
   a list of each set and its TILE-LAYOUT, whose cells hold the glyphs' names."
  (let ((name +tile-name-base+)
        (plan '())
        (layouts '()))
    (dolist (set (remove :tiles tile-sets :key #'tile-set-kind))
      (multiple-value-bind (scale cols rows) (tile-set-fit set cell-w cell-h)
        (let ((cells (make-array (tile-set-count set))))
          (loop :for tile :across (tile-set-tiles set)
                :for i :from 0
                :do (let ((tile-cells (make-array (* cols rows) :initial-element '())))
                      (dotimes (cy rows)
                        (dotimes (cx cols)
                          (loop :for value :from 1 :to 3
                                :for pixels := (%tile-slice tile (tile-set-width set) scale value
                                                            cx cy cell-w cell-h)
                                :when pixels
                                  :do (push (list :tile name pixels nil) plan)
                                      (push (cons name value)
                                            (aref tile-cells (+ (* cy cols) cx)))
                                      (incf name))))
                      (setf (aref cells i)
                            (map 'simple-vector #'reverse tile-cells))))
          (push (cons set (make-tile-layout :scale scale :cols cols :rows rows :cells cells))
                layouts))))
    (values (nreverse plan) (nreverse layouts))))

;;; Tiles of the tile format (LEXTER-DRAFT-tile-format)
;;;
;;; A set of the tile format is fitted and sliced into cells as a set of
;;; glyphs is (LEXTER-O51), but each slice keeps its values, 0-15, and becomes
;;; one tile of the tile texture, which the atlas keeps beside its glyphs, as
;;; R8UI texels (LEXTER-D91). Slices of the same values share one tile. Tile
;;; 0 is no tile, so the slices take tiles from 1, below 16,384, the tile
;;; field's fourteen bits.

(defconstant +max-texture-tiles+ 16384
  "Tiles a tile field addresses, tile 0 among them.")

(defun %plan-texture-tiles (tile-sets cell-w cell-h)
  "The tiles of TILE-SETS of the tile format in cells of CELL-W by CELL-H: a
   vector of each tile's values, CELL-W by CELL-H, from tile 1, tile 0 NIL; and
   a list of each set and its TILE-LAYOUT, whose cells hold tiles."
  (let ((tiles (make-array 1 :adjustable t :fill-pointer 1 :initial-element nil))
        (seen (make-hash-table :test 'equalp))
        (layouts '()))
    (dolist (set (remove :glyphs tile-sets :key #'tile-set-kind))
      (multiple-value-bind (scale cols rows) (tile-set-fit set cell-w cell-h)
        (let ((cells (make-array (tile-set-count set)))
              (w (tile-set-width set)))
          (loop :for tile :across (tile-set-tiles set)
                :for i :from 0
                :do (let ((tile-cells (make-array (* cols rows))))
                      (dotimes (cy rows)
                        (dotimes (cx cols)
                          (let ((slice (make-array (* cell-w cell-h)
                                                   :element-type '(unsigned-byte 8))))
                            (dotimes (y cell-h)
                              (let ((src (* (floor (+ (* cy cell-h) y) scale) w)))
                                (dotimes (x cell-w)
                                  (setf (aref slice (+ (* y cell-w) x))
                                        (aref tile (+ src (floor (+ (* cx cell-w) x) scale)))))))
                            (setf (aref tile-cells (+ (* cy cols) cx))
                                  (or (gethash slice seen)
                                      (progn
                                        (when (>= (fill-pointer tiles) +max-texture-tiles+)
                                          (error "The tile sets need more than ~d tiles."
                                                 (1- +max-texture-tiles+)))
                                        (setf (gethash slice seen) (fill-pointer tiles))
                                        (vector-push-extend slice tiles)
                                        (1- (fill-pointer tiles))))))))
                      (setf (aref cells i) tile-cells)))
          (push (cons set (make-tile-layout :scale scale :cols cols :rows rows :cells cells))
                layouts))))
    (values (coerce tiles 'simple-vector) (nreverse layouts))))

(defun atlas-tile-pixels (atlas tile)
  "The values of TILE of ATLAS's tile texture, a cell's worth, row-major, or
   NIL for tile 0 or a tile the texture lacks."
  (let ((tiles (atlas-tiles atlas)))
    (and (< 0 tile (length tiles)) (aref tiles tile))))

(defun atlas-tile-texture-cols (atlas)
  "The tiles in each row of ATLAS's tile texture: as many of its cells as fit
   1024 texels across."
  (max 1 (floor 1024 (atlas-cell-width atlas))))

(defun atlas-tile-glyph-p (atlas position)
  "True when POSITION of ATLAS holds a tile glyph."
  (and (<= (atlas-tile-start atlas) position) (< position (atlas-tile-end atlas))))

(defun atlas-tile-layout (atlas tile-set)
  "The TILE-LAYOUT of TILE-SET in ATLAS; signals an error when ATLAS was not
   packed with it."
  (or (and (atlas-tile-layouts atlas) (gethash tile-set (atlas-tile-layouts atlas)))
      (error "The atlas was not packed with the tile set~@[ ~a~]." (tile-set-name tile-set))))

(defun %slot-count (plan)
  "The number of atlas column slots the generated glyphs and the glyphs of
   PLAN take; a wide glyph takes two."
  (+ +first-font-position+
     (loop :for (kind nil nil wide-p) :in plan
           :sum (case kind (:replacement 0) (t (if wide-p 2 1))))))

(defun %max-texture-size ()
  "The GPU's maximum texture size, at least 1024. Needs a current GL context."
  (let ((m (gl:get-integer :max-texture-size)))
    (max 1024 (if (numberp m) m (elt m 0)))))

(defun atlas-columns-for (fonts max-texture-size
                          &optional (width-policy lexter/width:*default-width-policy*)
                            tile-sets)
  "Choose an atlas column count for FONTS and TILE-SETS so that the texture is
   roughly square and no wider than MAX-TEXTURE-SIZE pixels. A fixed small
   column count makes a large font (e.g. Unifont, ~57k glyphs) produce a
   texture thousands of pixels tall, exceeding the GL limit."
  (multiple-value-bind (plan cell-w cell-h) (%plan-atlas fonts width-policy)
    (let* ((slot-count  (+ (%slot-count plan)
                           (length (%plan-tiles tile-sets cell-w cell-h))))
           (max-cols    (max 2 (floor max-texture-size cell-w)))
           ;; cols such that cols*cell-w ~= (slots/cols)*cell-h  =>  square
           (square-cols (max 2 (ceiling (sqrt (/ (* (max 1 slot-count) (max 1 cell-h))
                                                 (max 1 cell-w)))))))
      (max 2 (min max-cols (max 32 square-cols))))))

(defun pack-atlas (fonts &key cols (width-policy lexter/width:*default-width-policy*)
                            tile-sets)
  "Pack a glyph atlas from an ordered list of BITMAP-FONT structs, with COLS
   atlas columns, fitting glyphs to WIDTH-POLICY, without touching GL. Returns
   an ATLAS struct whose texture-id is 0; UPLOAD-ATLAS gives it a texture.
   The generated glyphs take positions 0-6 and 9, and font glyphs begin at
   position 64. Double-wide glyphs occupy 2 adjacent atlas columns, on one row, and are
   tracked in wide-set. The glyphs of the tiles of TILE-SETS follow the
   fonts', in a run of positions of their own (LEXTER-DRAFT-glyph-tiles-D1)."
  (check-type cols (integer 2))
  (multiple-value-bind (plan cell-w cell-h) (%plan-atlas fonts width-policy)
    (multiple-value-bind (tile-plan layouts) (%plan-tiles tile-sets cell-w cell-h)
    (multiple-value-bind (texture-tiles texture-layouts)
        (%plan-texture-tiles tile-sets cell-w cell-h)
      (let ((codepoint-table (make-hash-table :test 'eql))
            (fitted-table (make-hash-table :test 'eql))
            (wide-set nil)
            (pos-pixels (make-hash-table :test 'eql))
            (cur-col (mod +first-font-position+ cols))
            (cur-row (floor +first-font-position+ cols))
            (tile-layouts nil)
            (tile-range nil))
        (loop :for (position pixels) :in (%generated-glyphs cell-w cell-h
                                                            (lexter/pcf:bitmap-font-ascent
                                                             (first fonts)))
              :do (setf (gethash position pos-pixels) pixels
                        (gethash (+ +generated-glyph-base+ position) codepoint-table) position))
        (dolist (entry plan)
          (destructuring-bind (kind codepoint pixels wide-p) entry
            (if (eq kind :replacement)
                (setf (gethash codepoint fitted-table) +replacement-glyph-position+)
                (progn
                  (when (and wide-p (> cur-col (- cols 2)))
                    (setf cur-col 0)
                    (incf cur-row))
                  (let ((atlas-pos (+ (* cur-row cols) cur-col)))
                    (setf (gethash codepoint (if (eq kind :natural) codepoint-table fitted-table))
                          atlas-pos)
                    (setf (gethash atlas-pos pos-pixels) pixels)
                    (when wide-p
                      (unless wide-set
                        (setf wide-set (make-hash-table :test 'eql)))
                      (setf (gethash atlas-pos wide-set) t)))
                  (incf cur-col (if wide-p 2 1))
                  (when (>= cur-col cols)
                    (setf cur-col 0)
                    (incf cur-row))))))
        (let ((tile-start (+ (* cur-row cols) cur-col)))
          (loop :for (nil name pixels) :in tile-plan
                :for atlas-pos :from tile-start
                :do (setf (gethash name codepoint-table) atlas-pos
                          (gethash atlas-pos pos-pixels) pixels))
          (incf cur-col (length tile-plan))
          (incf cur-row (floor cur-col cols))
          (setf cur-col (mod cur-col cols))
          (setf tile-layouts
                (and (or layouts texture-layouts)
                     (let ((table (make-hash-table :test 'eq)))
                       (loop :for (set . layout) :in texture-layouts
                             :do (setf (gethash set table) layout))
                       (loop :for (set . layout) :in layouts
                             :do (loop :for cells :across (tile-layout-cells layout)
                                       :do (map-into cells
                                                     (lambda (glyphs)
                                                       (mapcar (lambda (g)
                                                                 (cons (gethash (car g) codepoint-table)
                                                                       (cdr g)))
                                                               glyphs))
                                                     cells))
                                 (setf (gethash set table) layout))
                       table))
                tile-range (cons tile-start (+ tile-start (length tile-plan)))))
        (make-atlas
         :texture-id      0
         :cell-width      cell-w
         :cell-height     cell-h
         :cols            cols
         :rows            (1+ cur-row)
         :codepoint-table codepoint-table
         :fitted-table    fitted-table
         :width-policy    width-policy
         :wide-set        wide-set
         :position-pixels pos-pixels
         :tile-layouts    tile-layouts
         :tile-start      (if tile-plan (car tile-range) 0)
         :tile-end        (if tile-plan (cdr tile-range) 0)
         :tiles           texture-tiles))))))

(defun %atlas-texture-data (atlas)
  "Blit ATLAS's glyph pixels into a fresh R8 texture image.
   Returns the image, its width, and its height."
  (let* ((cell-w     (atlas-cell-width  atlas))
         (cell-h     (atlas-cell-height atlas))
         (atlas-cols (atlas-cols atlas))
         (wide-set   (atlas-wide-set atlas))
         (tex-w      (* atlas-cols cell-w))
         (tex-h      (* (atlas-rows atlas) cell-h))
         (tex-data   (make-array (* tex-w tex-h)
                                 :element-type '(unsigned-byte 8)
                                 :initial-element 0)))
    (maphash (lambda (atlas-pos pixels)
               (let* ((gc  (mod atlas-pos atlas-cols))
                      (gr  (floor atlas-pos atlas-cols))
                      (wide-p (and wide-set (gethash atlas-pos wide-set)))
                      (glyph-w (if wide-p (* 2 cell-w) cell-w)))
                 (dotimes (row cell-h)
                   (dotimes (col glyph-w)
                     (let ((src-idx (+ (* row glyph-w) col))
                           (dst-x   (+ (* gc cell-w) col))
                           (dst-y   (+ (* gr cell-h) row)))
                       (when (and (< src-idx (length pixels))
                                  (< dst-x tex-w) (< dst-y tex-h))
                         (setf (aref tex-data (+ (* dst-y tex-w) dst-x))
                               (aref pixels src-idx))))))))
             (atlas-position-pixels atlas))
    (values tex-data tex-w tex-h)))

;;; --------------------------------------------------------------------------
;;; Glyph pixels without GL (LEXTER-0030, the CPU renderer)
;;; --------------------------------------------------------------------------
;;;
;;; The CPU renderer reads a glyph's pixels from the packing, by its atlas
;;; position, rather than from the texture the GPU samples, so that no image is
;;; built for an atlas (LEXTER-D189). The texture is blitted from the same
;;; pixels (%ATLAS-TEXTURE-DATA), so both renderers read the same ink.

(defun glyph-pixels (atlas position)
  "The pixels of the cell's worth of glyph at POSITION of ATLAS, as three
   values: the glyph's pixel array, row-major, 0 or 255 for each pixel, or
   NIL when the position holds none; the array's stride, a row's pixels; and
   the column of the array at which the cell begins. A narrow glyph is its
   own array, one cell wide. A wide glyph is kept at its first position, two
   cells wide: its first position reads the array from column 0, and the
   position after it, which the right half of a double-width character names
   (LEXTER-D126), from column one cell along, as the texture holds it."
  (let* ((table (atlas-position-pixels atlas))
         (cell-w (atlas-cell-width atlas))
         (pixels (gethash position table)))
    (cond (pixels
           (values pixels (if (atlas-glyph-wide-p atlas position) (* 2 cell-w) cell-w) 0))
          ((and (plusp position) (atlas-glyph-wide-p atlas (1- position)))
           (values (gethash (1- position) table) (* 2 cell-w) cell-w))
          (t (values nil cell-w 0)))))

(declaim (inline glyph-ink))
(defun glyph-ink (pixels stride offset x y)
  "1 where pixel X, Y of a cell's worth of glyph, as GLYPH-PIXELS gives it,
   is inked, and 0 elsewhere: a value above 127, as the shader takes one above
   one half (LEXTER-D110). A pixel beyond the array, as the texture's blit
   leaves it, is not inked."
  (declare (type (or null (simple-array (unsigned-byte 8) (*))) pixels)
           (type (unsigned-byte 16) stride offset x y))
  (if pixels
      (let ((index (+ (* y stride) offset x)))
        (if (and (< index (length pixels)) (> (aref pixels index) 127)) 1 0))
      0))

(defun upload-atlas (atlas)
  "Upload ATLAS's glyph pixels as its GL texture, creating the texture if ATLAS
   has none yet. Needs a current GL context. Signals an error if the texture
   would exceed GL_MAX_TEXTURE_SIZE. Returns ATLAS."
  (multiple-value-bind (tex-data tex-w tex-h) (%atlas-texture-data atlas)
    (let ((max-tex (%max-texture-size)))
      (when (or (> tex-w max-tex) (> tex-h max-tex))
        (error "Glyph atlas ~dx~d exceeds GL_MAX_TEXTURE_SIZE (~d). ~
                Font has ~d glyphs at ~dx~d cells -- too large to atlas in a ~
                single texture."
               tex-w tex-h max-tex
               (hash-table-count (atlas-position-pixels atlas))
               (atlas-cell-width atlas) (atlas-cell-height atlas))))
    (if (zerop (atlas-texture-id atlas))
        (let ((tex-id (first (gl:gen-textures 1))))
          (setf (atlas-texture-id atlas) tex-id)
          (gl:bind-texture :texture-2d tex-id)
          (gl:tex-parameter :texture-2d :texture-min-filter :nearest)
          (gl:tex-parameter :texture-2d :texture-mag-filter :nearest)
          (gl:tex-parameter :texture-2d :texture-wrap-s :clamp-to-edge)
          (gl:tex-parameter :texture-2d :texture-wrap-t :clamp-to-edge))
        (gl:bind-texture :texture-2d (atlas-texture-id atlas)))
    (gl:pixel-store :unpack-alignment 1)
    (cffi:with-pointer-to-vector-data (ptr tex-data)
      (gl:tex-image-2d :texture-2d 0 :r8 tex-w tex-h 0
                       :red :unsigned-byte ptr))
    (gl:bind-texture :texture-2d 0))
  (when (> (length (atlas-tiles atlas)) 1)
    (%upload-tile-texture atlas))
  atlas)

(defun %tile-texture-data (atlas)
  "ATLAS's tiles blitted into a fresh R8UI texture image, tile K at column K
   mod the texture's tile columns and row K div them, each a cell. Returns
   the image, its width, and its height."
  (let* ((cell-w (atlas-cell-width atlas))
         (cell-h (atlas-cell-height atlas))
         (tiles (atlas-tiles atlas))
         (tile-cols (atlas-tile-texture-cols atlas))
         (tex-w (* tile-cols cell-w))
         (tex-h (* (ceiling (length tiles) tile-cols) cell-h))
         (data (make-array (* tex-w tex-h) :element-type '(unsigned-byte 8) :initial-element 0)))
    (loop :for tile :across tiles
          :for k :from 0
          :when tile
            :do (multiple-value-bind (tr tc) (floor k tile-cols)
                  (dotimes (y cell-h)
                    (replace data tile :start1 (+ (* (+ (* tr cell-h) y) tex-w) (* tc cell-w))
                                       :start2 (* y cell-w) :end2 (* (1+ y) cell-w)))))
    (values data tex-w tex-h)))

(defun %upload-tile-texture (atlas)
  "Upload ATLAS's tiles as its R8UI tile texture, creating the texture if it
   has none yet (LEXTER-D91). Signals an error if the texture would exceed
   GL_MAX_TEXTURE_SIZE."
  (multiple-value-bind (data tex-w tex-h) (%tile-texture-data atlas)
    (let ((max-tex (%max-texture-size)))
      (when (> tex-h max-tex)
        (error "Tile texture ~dx~d exceeds GL_MAX_TEXTURE_SIZE (~d): ~d tiles of ~dx~d."
               tex-w tex-h max-tex (1- (length (atlas-tiles atlas)))
               (atlas-cell-width atlas) (atlas-cell-height atlas))))
    (when (zerop (atlas-tile-texture-id atlas))
      (setf (atlas-tile-texture-id atlas) (first (gl:gen-textures 1))))
    (gl:bind-texture :texture-2d (atlas-tile-texture-id atlas))
    (gl:tex-parameter :texture-2d :texture-min-filter :nearest)
    (gl:tex-parameter :texture-2d :texture-mag-filter :nearest)
    (gl:tex-parameter :texture-2d :texture-wrap-s :clamp-to-edge)
    (gl:tex-parameter :texture-2d :texture-wrap-t :clamp-to-edge)
    (gl:pixel-store :unpack-alignment 1)
    (cffi:with-pointer-to-vector-data (ptr data)
      (gl:tex-image-2d :texture-2d 0 :r8ui tex-w tex-h 0 :red-integer :unsigned-byte ptr))
    (gl:bind-texture :texture-2d 0)))

(defun build-atlas (fonts &key cols (width-policy lexter/width:*default-width-policy*)
                             tile-sets)
  "Build and upload a glyph atlas from an ordered list of BITMAP-FONT structs,
   fitting glyphs to WIDTH-POLICY, with the glyphs of TILE-SETS after theirs.
   Returns an ATLAS struct with a valid GL texture. COLS fixes the atlas's
   column count; by default it is chosen from the GPU's maximum texture
   size. Needs a current GL context."
  (upload-atlas
   (pack-atlas fonts
               :cols (or cols (atlas-columns-for fonts (%max-texture-size) width-policy
                                                 tile-sets))
               :width-policy width-policy
               :tile-sets tile-sets)))

(defun add-cursor-glyphs (atlas)
  "Return ATLAS. The cursor glyphs are generated when an atlas is packed, at
   positions 1-4 (LEXTER-D89); this function remains for its callers."
  atlas)

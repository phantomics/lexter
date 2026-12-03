(in-package #:lexter/surface)

;;;; Tiles of the tile format, written through the API (LEXTER-DRAFT-tile-format)
;;;;
;;;; A record of the tile format draws a bottom tile, a top tile, and up to three
;;;; glyph layers, its tiles' sixteen colors read through swatches A-D in the
;;;; palette slot of its header (LEXTER-D91). The tile sets a cell stacks are
;;;; bound to one tile palette, which holds the default palette's sixteen
;;;; colors first, so that glyphs over the tiles draw in the colors text does,
;;;; and then the sets' colors, at most 240 (LEXTER-DRAFT-tile-format-D3).
;;;;
;;;; A tile set gives each value the color of the position it reaches from the
;;;; set's offset. A cell's swatches are composed from its two tiles: each
;;;; swatch that a tile's values reach, at the offset it is drawn at, takes
;;;; that tile's colors, the top tile's where both reach one
;;;; (LEXTER-DRAFT-tile-format-D2); colors given to the call replace them.

;;; --------------------------------------------------------------------------
;;; Tile palettes
;;; --------------------------------------------------------------------------

(defconstant +tile-palette-base+ 16
  "The first entry of a tile palette that holds a tile set's color; entries
   0-15 hold the default palette's.")

(defstruct (tile-palette (:constructor %make-tile-palette))
  "A palette in a palette slot of its own, which bound tile sets draw in, and
   the swatch table their swatches are interned in."
  (slot 0 :type (integer 0 255))
  (table nil)
  (bytes (lexter/swatches:make-default-palette))
  (count +tile-palette-base+ :type (integer 0 256))
  (indices (make-hash-table) :type hash-table)
  (swatch-cache (make-hash-table :test 'equalp) :type hash-table)
  ;; Bumped as colors are added, so that a renderer uploads the palette again
  (generation 0 :type fixnum))

(defun make-tile-palette (table slot)
  "A tile palette in palette SLOT, interning its swatches in TABLE, a swatch
   table: the default palette's sixteen colors in entries 0-15 and the rest
   free (LEXTER-DRAFT-tile-format-D3). SLOT is one the caller has allocated,
   as ALLOCATE-PALETTE-SLOT hands them out, signalling when none is free
   (LEXTER-O50)."
  (let ((palette (%make-tile-palette :slot slot :table table)))
    (fill (tile-palette-bytes palette) 0 :start (* 4 +tile-palette-base+))
    palette))

(defun tile-palette-index (palette color)
  "The entry of PALETTE that holds COLOR, #xRRGGBB, adding it after the
   others when it holds none. Signals an error when the palette is full."
  (or (gethash color (tile-palette-indices palette))
      (let ((index (tile-palette-count palette)))
        (when (>= index lexter/swatches:+palette-entries+)
          (error "A tile palette holds ~d colors besides the default palette's ~d; ~
                  the tile sets bound to it need more."
                 (- lexter/swatches:+palette-entries+ +tile-palette-base+) +tile-palette-base+))
        (lexter/manifests:write-palette-texel (tile-palette-bytes palette) index
                                              (ldb (byte 8 16) color) (ldb (byte 8 8) color)
                                              (ldb (byte 8 0) color))
        (incf (tile-palette-count palette))
        (incf (tile-palette-generation palette))
        (setf (gethash color (tile-palette-indices palette)) index))))

(defun tile-palette-swatches (palette colors)
  "The global indices of swatches A-D that draw COLORS, sixteen colors
   #xRRGGBB, the colors of the sixteen color positions, in PALETTE: each
   color added to the palette, and each swatch interned in its table."
  (let ((entries (map 'vector (lambda (c) (tile-palette-index palette c)) colors)))
    (or (gethash entries (tile-palette-swatch-cache palette))
        (setf (gethash entries (tile-palette-swatch-cache palette))
              (loop :for k :from 0 :below 16 :by 4
                    :collect (lexter/swatches:intern-swatch
                              (tile-palette-table palette)
                              (aref entries k) (aref entries (+ k 1))
                              (aref entries (+ k 2)) (aref entries (+ k 3))))))))

(defun bind-tile-sets (tile-sets table slot)
  "Bind TILE-SETS, of the tile format, to a fresh tile palette in palette
   SLOT, interning swatches in TABLE, so that their tiles can be stacked in
   one cell, and add their colors to it. Returns the tile palette, which the
   renderer uploads to SLOT (LEXTER-DRAFT-tile-format-D3)."
  (let ((palette (make-tile-palette table slot)))
    (dolist (set tile-sets palette)
      (unless (eq (lexter/atlas:tile-set-kind set) :tiles)
        (error "Only tile sets of the tile format are bound to a tile palette."))
      (setf (lexter/atlas:tile-set-tile-palette set) palette)
      (map nil (lambda (c) (when c (tile-palette-index palette c)))
           (lexter/atlas:tile-set-palette set))
      (loop :for colors :across (lexter/atlas::tile-set-colors set)
            :when colors
              :do (map nil (lambda (c)
                             (when c (tile-palette-index palette (lexter/atlas::%color-value c))))
                       colors)))))

;;; --------------------------------------------------------------------------
;;; A cell's colors
;;; --------------------------------------------------------------------------

(defun %tile-values (set tile)
  "The values TILE of SET holds, as a 16-bit mask."
  (let ((mask 0))
    (loop :for v :across (aref (lexter/atlas:tile-set-tiles set) tile)
          :do (setf mask (logior mask (ash 1 v))))
    mask))

(defun %value-colors (set tile)
  "The colors of TILE of SET's values 0-15: the color of the position each
   reaches from the set's offset, in the tile's colors or the set's palette,
   black for a position it leaves empty."
  (let ((positions (or (aref (lexter/atlas::tile-set-colors set) tile)
                       (lexter/atlas:tile-set-palette set)))
        (offset (* 4 (lexter/atlas:tile-set-offset set))))
    (let ((colors (make-array 16)))
      (dotimes (v 16 colors)
        (setf (aref colors v) (let ((c (elt positions (mod (+ v offset) 16))))
                                (if c (lexter/atlas::%color-value c) 0)))))))

(defun %compose-colors (colors layers)
  "Fill COLORS, the sixteen colors of a cell's positions, from LAYERS, each a
   list of a set, a tile, the offset it is drawn at, and its transparent
   value or NIL, bottom first: each swatch that a layer's values reach takes
   that layer's colors, a later layer's where two reach one. Returns, for
   each pair of swatches A-B and C-D, the set that supplied it, or NIL."
  (let ((suppliers (make-array 2 :initial-element nil)))
    (loop :for (set tile offset transparent) :in layers
          :do (let ((values (%tile-values set tile))
                    (value-colors (%value-colors set tile))
                    (reached 0))
                (when transparent
                  (setf values (logandc2 values (ash 1 transparent))))
                (dotimes (v 16)
                  (when (logbitp v values)
                    (setf reached (logior reached (ash 1 (floor (mod (+ v (* 4 offset)) 16) 4))))))
                (dotimes (swatch 4)
                  (when (logbitp swatch reached)
                    (setf (aref suppliers (floor swatch 2)) set)
                    (dotimes (k 4)
                      (let ((position (+ (* 4 swatch) k)))
                        (setf (aref colors position)
                              (aref value-colors (mod (- position (* 4 offset)) 16)))))))))
    suppliers))

;;; --------------------------------------------------------------------------
;;; Writing tile cells
;;; --------------------------------------------------------------------------

(defun %tile-spec (spec)
  "SPEC, a tile as PUT-TILES takes it, (set tile &key flip-h flip-v offset
   transparency cell), as a plist of its parts."
  (destructuring-bind (set tile &key flip-h flip-v offset transparency cell) spec
    (unless (eq (lexter/atlas:tile-set-kind set) :tiles)
      (error "A tile cell's tiles are of tile sets of the tile format."))
    (list :set set :tile tile :flip-h flip-h :flip-v flip-v
          :offset (or offset (lexter/atlas:tile-set-offset set))
          :transparency (or transparency (lexter/atlas:tile-set-transparency set) 0)
          :cell cell)))

(defun %tile-cell (target spec dx dy)
  "The texture tile that SPEC, a plist of %TILE-SPEC, draws in its cell DX, DY,
   or in the one cell its :CELL names, its flips mirroring the cells' order;
   NIL when the tile has no cell there."
  (let* ((set (getf spec :set))
         (layout (lexter/atlas:atlas-tile-layout (display-grid-atlas target) set))
         (cols (lexter/atlas:tile-layout-cols layout))
         (rows (lexter/atlas:tile-layout-rows layout)))
    (destructuring-bind (cx cy) (or (getf spec :cell) (list dx dy))
      (when (and (< -1 cx cols) (< -1 cy rows))
        (aref (aref (lexter/atlas:tile-layout-cells layout) (getf spec :tile))
              (+ (* (if (getf spec :flip-v) (- rows 1 cy) cy) cols)
                 (if (getf spec :flip-h) (- cols 1 cx) cx)))))))

(defun %tile-span (target spec)
  "The cells SPEC's tile takes across and down: one when it names a :CELL."
  (if (getf spec :cell)
      (values 1 1)
      (let ((layout (lexter/atlas:atlas-tile-layout (display-grid-atlas target)
                                                    (getf spec :set))))
        (values (lexter/atlas:tile-layout-cols layout) (lexter/atlas:tile-layout-rows layout)))))

(defun %write-tile-cell (target col row bottom top glyphs
                         &key (swatch 0) (background-slot 0) colors cycle-a cycle-b grouping
                              above-glyphs blink content)
  "Write the cell at COL, ROW of TARGET as a record of the tile format: BOTTOM
   and TOP, each NIL or a list of a texture tile, its flips, a plist of
   %TILE-SPEC, and its set's tile; GLYPHS, up to three glyph words as
   %WRITE-GLYPHS takes them, narrow; and its text CONTENT."
  (let* ((records (display-grid-records target))
         (index (cell-index target col row))
         (layers (remove nil (list bottom top)))
         (sets (mapcar (lambda (l) (getf (second l) :set)) layers))
         (palette (and sets (lexter/atlas:tile-set-tile-palette (first sets)))))
    (when (> (length glyphs) +inline-glyph-words+)
      (error "A tile cell holds ~d glyph words; ~d were given." +inline-glyph-words+
             (length glyphs)))
    (when (some (lambda (s) (not (eq (lexter/atlas:tile-set-tile-palette s) palette))) sets)
      (error "A cell's two tiles must be of tile sets bound to one tile palette."))
    (when (and sets (null palette))
      (error "The tile set~@[ ~a~] is not bound to a tile palette (BIND-TILE-SETS)."
             (lexter/atlas:tile-set-name (first sets))))
    (let* ((cell-colors (make-array 16 :initial-element 0))
           (suppliers (%compose-colors
                       cell-colors
                       (loop :for (texture spec tile) :in (list bottom top)
                             :for top-p :in '(nil t)
                             :when texture
                               :collect (list (getf spec :set) tile (getf spec :offset)
                                              (and top-p (* 4 (getf spec :transparency)))))))
           (swatches (if palette
                         (tile-palette-swatches palette (or colors cell-colors))
                         (list 0 0 0 0)))
           (grouping (or grouping
                         (if (some (lambda (s) (and s (= 1 (lexter/atlas:tile-set-grouping s))))
                                   suppliers)
                             1 0))))
      (%break-pair target col row)
      (flet ((field (layer)
               (if layer
                   (destructuring-bind (texture spec &rest rest) layer
                     (declare (ignore rest))
                     (list texture (if (getf spec :flip-h) 1 0) (if (getf spec :flip-v) 1 0)))
                   (list 0 0 0))))
        (destructuring-bind (bt bh bv) (field bottom)
          (destructuring-bind (tt th tv) (field top)
            (write-tile-record records index
              :glyph-count 0 :blink (if blink 1 0) :top-above (if above-glyphs 1 0)
              :transparency (if top (getf (second top) :transparency) 0)
              :bottom-offset (if bottom (getf (second bottom) :offset) 0)
              :top-offset (if top (getf (second top) :offset) 0)
              :swatch swatch :background-slot background-slot
              :palette-slot (if palette (tile-palette-slot palette) (display-grid-palette-slot target))
              :cycle-a (or cycle-a (let ((s (aref suppliers 0))) (if s (lexter/atlas:tile-set-cycle-a s) 0)))
              :cycle-b (or cycle-b (let ((s (aref suppliers 1))) (if s (lexter/atlas:tile-set-cycle-b s) 0)))
              :grouping grouping
              :bottom (:tile bt :flip-h bh :flip-v bv)
              :top (:tile tt :flip-h th :flip-v tv)
              :swatch-a (first swatches) :swatch-b (second swatches)
              :swatch-c (third swatches) :swatch-d (fourth swatches))))))
    (loop :for (kind glyph selector setting reach) :in glyphs
          :for i :from 0
          :do (when (%wide-glyph-p target glyph)
                (error "A tile cell's glyphs are narrow."))
              (ecase kind
                (:layer
                 (when (plusp i) (%set-type-bit records index i 0))
                 (setf (record-glyph records index i) glyph
                       (record-selector records index i) selector
                       (record-ink-slot records index i) setting))
                (:mask
                 (%set-type-bit records index i 1)
                 (%set-tile-mask records index i glyph selector setting reach))))
    (patch-record-common records index :structure
                         (dpb (length glyphs) (byte 3 0)
                              (read-record-common records index :structure)))
    (%set-text target col row (or content #x20) nil)
    (touch-row target row)
    (%check target col row nil)))

(defun %set-tile-mask (records index i glyph selector operation reach)
  (ecase i
    (1 (patch-tile-record records index (:g1 :glyph) glyph (:g1 :selector) selector
                          (:g1 :operation) operation (:g1 :reach) reach))
    (2 (patch-tile-record records index (:g2 :glyph) glyph (:g2 :selector) selector
                          (:g2 :operation) operation (:g2 :reach) reach))))

(defun %glyph-specs (target specs)
  "SPECS, glyph words as PUT-CELL takes them, as %WRITE-GLYPHS takes them, each
   character's glyph fitted to one cell."
  (mapcar (lambda (spec)
            (destructuring-bind (kind &key char glyph (selector 0) (ink-slot 1)
                                           (operation :union) (reach 0))
                spec
              (let ((position (or glyph (char-glyph target char 1))))
                (ecase kind
                  (:layer (list :layer position selector ink-slot 0))
                  (:mask (list :mask position selector operation reach))))))
          specs))

(defun put-tiles (target col row &key bottom top glyphs char (char-ink-slot 1) (swatch 0)
                                      (background-slot 0) colors cycle-a cycle-b grouping
                                      above-glyphs blink)
  "Write a cell of the tile format at COL, ROW of TARGET, or the cells its
   tiles take, as far as TARGET reaches (LEXTER-D91, LEXTER-DRAFT-tile-format).
   BOTTOM and TOP are each NIL or a tile, (set tile &key flip-h flip-v offset
   transparency cell): a tile of a set of the tile format packed into
   TARGET's atlas and bound to a tile palette, its flips, the offset its values
   are drawn at, by default its set's, its transparency field when it is the
   top tile, by default its set's, and :CELL, (cx cy), one of the cells a
   tile of several takes, to write it alone. The two tiles' sets must share a
   tile palette, whose slot the cells name. A tile of several cells mirrored
   is written with its cells in mirrored order.

   GLYPHS, up to three glyph words as PUT-CELL takes them, or a function of a
   cell's place in the tiles, DX and DY, that returns them, are drawn over
   the tiles in SWATCH, or beneath the top tile with ABOVE-GLYPHS; CHAR is
   drawn over the top-left cell in CHAR-INK-SLOT and is its text. Pixels that
   nothing covers take BACKGROUND-SLOT of SWATCH. COLORS, sixteen colors
   #xRRGGBB, replace the colors composed from the tiles' sets; CYCLE-A,
   CYCLE-B, and GROUPING replace their cycles (LEXTER-D95). Each cell holds
   the top tile's stand-in as its text, or the bottom tile's. Returns the
   cells written across and down."
  (let* ((bottom (and bottom (%tile-spec bottom)))
         (top (and top (%tile-spec top))))
    (multiple-value-bind (cols rows)
        (let ((spans (mapcar (lambda (s) (multiple-value-list (%tile-span target s)))
                             (remove nil (list bottom top)))))
          (values (reduce #'max spans :key #'first :initial-value 1)
                  (reduce #'max spans :key #'second :initial-value 1)))
      (dotimes (dy rows)
        (dotimes (dx cols)
          (let ((c (+ col dx))
                (r (+ row dy)))
            (when (and (< -1 c (display-grid-cols target)) (< -1 r (display-grid-rows target)))
              (flet ((layer (spec)
                       (let ((texture (and spec (%tile-cell target spec dx dy))))
                         (and texture (list texture spec (getf spec :tile))))))
                (let* ((bottom-layer (layer bottom))
                       (top-layer (layer top))
                       (first-cell (and (zerop dx) (zerop dy)))
                       (specs (append (if (functionp glyphs)
                                          (funcall glyphs dx dy)
                                          (and first-cell glyphs))
                                      (and char first-cell
                                           (list (list :layer :char char :ink-slot char-ink-slot))))))
                  (%write-tile-cell target c r bottom-layer top-layer (%glyph-specs target specs)
                                    :swatch swatch :background-slot background-slot
                                    :colors colors :cycle-a cycle-a :cycle-b cycle-b
                                    :grouping grouping :above-glyphs above-glyphs :blink blink
                                    :content (cond ((and char first-cell)
                                                    (if (characterp char) (char-code char) char))
                                                   (top-layer (lexter/atlas:tile-stand-in
                                                               (getf top :set) (getf top :tile)))
                                                   (bottom-layer (lexter/atlas:tile-stand-in
                                                                  (getf bottom :set)
                                                                  (getf bottom :tile)))))))))))
      (values cols rows))))

;;; --------------------------------------------------------------------------
;;; Text in tile fonts
;;; --------------------------------------------------------------------------

(defun tile-font-tile (font char)
  "The tile of FONT, a tile set, whose stand-in is CHAR, a character or
   codepoint, or NIL."
  (position (if (characterp char) (char-code char) char) (tile-set-stand-ins* font)))

(defun tile-set-stand-ins* (set)
  (lexter/atlas::tile-set-stand-ins set))

(defun %shadow-glyphs (target shadow tile dx dy ink-slot)
  "The glyph words of SHADOW, a tile set of glyphs, whose tile TILE draws a
   font's shadow, in its cell DX, DY, each a layer in INK-SLOT."
  (let* ((layout (lexter/atlas:atlas-tile-layout (display-grid-atlas target) shadow))
         (cols (lexter/atlas:tile-layout-cols layout))
         (rows (lexter/atlas:tile-layout-rows layout)))
    (when (and (< dx cols) (< dy rows))
      (mapcar (lambda (g) (list :layer :glyph (car g) :ink-slot ink-slot))
              (aref (aref (lexter/atlas:tile-layout-cells layout) tile) (+ (* dy cols) dx))))))

(defun put-tile-string (target col row string font
                        &key beneath shadow (shadow-ink-slot 1) (swatch 0) (background-slot 0)
                             colors (fallback-ink-slot 1) above-glyphs)
  "Write STRING from COL, ROW of TARGET in FONT, a tile set of the tile format
   whose stand-ins are the characters its tiles draw: each character as its
   tile, the top tile, over BENEATH, NIL or a tile as PUT-TILES takes one,
   repeated across the cells by their place in TARGET, so that a pattern runs
   unbroken under the text. SHADOW, a tile set of glyphs numbered as FONT's
   tiles are, draws each tile's shadow as glyph layers in SHADOW-INK-SLOT of
   SWATCH, so that the shadow takes no color position. A character FONT
   lacks is drawn from TARGET's font, in FALLBACK-INK-SLOT, over BENEATH, in
   one cell. COLORS, BACKGROUND-SLOT, and ABOVE-GLYPHS are as PUT-TILES takes
   them. Return the column after the last written."
  (let ((c col)
        (beneath (and beneath (%tile-spec beneath))))
    (flet ((beneath-at (x y)
             (when beneath
               (multiple-value-bind (bcols brows)
                   (%tile-span target (list :set (getf beneath :set)))
                 (append (list (getf beneath :set) (getf beneath :tile)
                               :cell (list (mod x bcols) (mod y brows)))
                         (list :flip-h (getf beneath :flip-h) :flip-v (getf beneath :flip-v)
                               :offset (getf beneath :offset)))))))
      (loop :for char :across string
            :while (< c (display-grid-cols target))
            :do (let ((tile (tile-font-tile font char)))
                  (if tile
                      (let ((layout (lexter/atlas:atlas-tile-layout (display-grid-atlas target)
                                                                    font)))
                        (dotimes (dy (lexter/atlas:tile-layout-rows layout))
                          (dotimes (dx (lexter/atlas:tile-layout-cols layout))
                            (put-tiles target (+ c dx) (+ row dy)
                                       :bottom (beneath-at (+ c dx) (+ row dy))
                                       :top (list font tile :cell (list dx dy))
                                       :glyphs (and shadow
                                                    (%shadow-glyphs target shadow tile dx dy
                                                                    shadow-ink-slot))
                                       :swatch swatch :background-slot background-slot
                                       :colors colors :above-glyphs above-glyphs)))
                        (incf c (lexter/atlas:tile-layout-cols layout)))
                      (progn
                        (put-tiles target c row :bottom (beneath-at c row) :char char
                                                :char-ink-slot fallback-ink-slot
                                                :swatch swatch :background-slot background-slot
                                                :colors colors)
                        (incf c))))))
    c))

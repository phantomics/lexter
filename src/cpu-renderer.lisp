(in-package #:lexter/cpu-renderer)

;;;; The renderer on the CPU (LEXTER-D111, LEXTER-0030).
;;;;
;;;; It draws grids of records, and their overlay lists, into an image of
;;;; bytes laid out as the GPU's capture is, (H W 3), row 0 at the top
;;;; (LEXTER-D193), with no GL. Each cell's record is decoded once, unchecked,
;;;; through the manifests (LEXTER-D130), into a structure that is reused from
;;;; cell to cell, and each pixel then follows the procedure of Drawing a
;;;; Pixel in the cell-model architecture (LEXTER-0016) for the plain and the
;;;; inline-color formats, on integers, selecting one color without blending
;;;; (LEXTER-D110), as the shader does. A record of another format is drawn
;;;; in its background slot (LEXTER-D82). Glyph pixels come from the atlas's
;;;; packing, by position (LEXTER-D189); swatches from the swatch store; and
;;;; colors from a palette store's bytes, laid out as the GPU's
;;;; (LEXTER-D195). It is the test rig's reference made into a renderer
;;;; (LEXTER-D191).

;;; --------------------------------------------------------------------------
;;; Images and palette stores
;;; --------------------------------------------------------------------------

(deftype image ()
  "An image of RGB bytes, (height width 3), row 0 at the top."
  '(simple-array (unsigned-byte 8) (* * 3)))

(defun make-image (width height)
  "A fresh black image of WIDTH by HEIGHT pixels (LEXTER-D194)."
  (make-array (list height width 3) :element-type '(unsigned-byte 8) :initial-element 0))

(defconstant +palette-bytes+ (* lexter/swatches:+palette-entries+ lexter/manifests:+texel-bytes+)
  "Bytes in one slot of a palette store: 256 RGBA texels.")

(defun make-palette-store (&key (slots lexter/swatches:+default-palette-slots+))
  "A palette store's bytes of SLOTS slots, laid out as the GPU's: slot S's 256
   RGBA entries from byte S x 1024. Slot 0 holds the default palette, as the
   GPU's does, and the others are zeros (LEXTER-D195)."
  (let ((store (make-array (* slots +palette-bytes+) :element-type '(unsigned-byte 8)
                                                       :initial-element 0)))
    (set-palette-store-slot store 0 (lexter/swatches:make-default-palette))
    store))

(defun palette-store-slots (store)
  "The number of slots the palette store STORE holds."
  (floor (length store) +palette-bytes+))

(defun set-palette-store-slot (store slot palette)
  "Copy PALETTE, a palette's 1024 bytes, into SLOT of the palette store STORE.
   Returns STORE."
  (replace store palette :start1 (* slot +palette-bytes+))
  store)

;;; --------------------------------------------------------------------------
;;; Decoding a cell
;;; --------------------------------------------------------------------------

(defconstant +glyph-words+ lexter/manifests:+plain-glyph-words+)

(defstruct (cell (:constructor make-cell ()))
  "A record decoded for drawing, reused from cell to cell, so that decoding
   allocates nothing."
  ;; Whether the record is of the inline-color format, whose colors it
  ;; holds itself (LEXTER-D82)
  (inline nil :type boolean)
  ;; Of the tile format (LEXTER-D91): its tiles' values, NIL for no tile,
  ;; their flips, offsets, the top tile's transparent value, whether it is
  ;; drawn above the glyphs, the cycles (LEXTER-D95), and the palette indices
  ;; of the sixteen color positions of swatches A-D
  (tiles nil :type boolean)
  (bottom nil)
  (top nil)
  (bottom-flips 0 :type (integer 0 3))
  (top-flips 0 :type (integer 0 3))
  (bottom-offset 0 :type (integer 0 3))
  (top-offset 0 :type (integer 0 3))
  (transparent 0 :type (integer 0 12))
  (top-above 0 :type bit)
  (cycle-a 0 :type (integer 0 3))
  (cycle-b 0 :type (integer 0 3))
  (grouping 0 :type bit)
  (positions (make-array 16 :element-type '(unsigned-byte 8))
             :type (simple-array (unsigned-byte 8) (16)))
  (count 0 :type (integer 0 #.+glyph-words+))
  (blink 0 :type bit)
  (line-size 0 :type (integer 0 3))
  (magnified 0 :type bit)
  (background 0 :type (integer 0 3))
  (palette-slot 0 :type (unsigned-byte 8))
  ;; The palette indices of the swatch's four slots, and the colors they
  ;; take, red, green, and blue of each in turn, when the cell is drawn
  (swatch (make-array 4 :element-type '(unsigned-byte 8)) :type (simple-array (unsigned-byte 8) (4)))
  ;; The colors drawn: the swatch's four slots, then the sixteen color
  ;; positions of a tile cell, red, green, and blue of each in turn
  (colors (make-array 60 :element-type '(unsigned-byte 8))
           :type (simple-array (unsigned-byte 8) (60)))
  ;; Each glyph word: whether it is a mask, its selector, its ink slot or its
  ;; operation and reach, and its glyph's pixels, stride, and offset
  (mask (make-array +glyph-words+ :element-type 'bit) :type (simple-bit-vector #.+glyph-words+))
  (selector (make-array +glyph-words+ :element-type 'bit) :type (simple-bit-vector #.+glyph-words+))
  (ink (make-array +glyph-words+ :element-type '(unsigned-byte 2))
       :type (simple-array (unsigned-byte 2) (#.+glyph-words+)))
  (operation (make-array +glyph-words+ :element-type '(unsigned-byte 2))
             :type (simple-array (unsigned-byte 2) (#.+glyph-words+)))
  (reach (make-array +glyph-words+ :element-type '(unsigned-byte 3))
         :type (simple-array (unsigned-byte 3) (#.+glyph-words+)))
  (pixels (make-array +glyph-words+ :initial-element nil) :type simple-vector)
  (stride (make-array +glyph-words+ :element-type '(unsigned-byte 16))
          :type (simple-array (unsigned-byte 16) (#.+glyph-words+)))
  (offset (make-array +glyph-words+ :element-type '(unsigned-byte 16))
          :type (simple-array (unsigned-byte 16) (#.+glyph-words+))))

(defun %operation-code (operation)
  (ecase operation (:union 0) (:intersection 1) (:exclusion 2) (:mask-less-coverage 3)))

(defun decode-cell (cell records index atlas store)
  "Decode record INDEX of RECORDS into CELL for drawing, reading it unchecked
   through the manifests (LEXTER-D130): its flags and slots, the palette
   indices of its swatch in STORE, or, in the inline-color format, its
   slots' own colors (LEXTER-D82), and each glyph word in use, with the
   pixels of its glyph in ATLAS (LEXTER-D189). Returns CELL."
  (let* ((format (lexter/manifests:read-record-common* records index :format))
         (glyphs (lexter/manifests:glyph-format-p format))
         (inline (eq format :inline-colors)))
    (setf (cell-inline cell) inline)
    (setf (cell-tiles cell) (eq format :tiles))
    (when (cell-tiles cell)
      (%decode-tiles cell records index atlas store))
    (multiple-value-bind (swatch palette-slot background)
        (lexter/manifests:read-record-common* records index :swatch :palette-slot :background-slot)
      (setf (cell-palette-slot cell) palette-slot
            (cell-background cell) background)
      (if inline
          (let ((colors (cell-colors cell)))
            (loop :for color :in (multiple-value-list
                                   (lexter/manifests:inline-colors-of records index))
                  :for k :from 0 :by 3
                  :do (setf (aref colors k) (ldb (byte 8 16) color)
                            (aref colors (+ k 1)) (ldb (byte 8 8) color)
                            (aref colors (+ k 2)) (ldb (byte 8 0) color))))
          (multiple-value-bind (s0 s1 s2 s3) (lexter/swatches:store-swatch store swatch)
            (let ((sw (cell-swatch cell)))
              (setf (aref sw 0) s0 (aref sw 1) s1 (aref sw 2) s2 (aref sw 3) s3)))))
    (if (not glyphs)
        (setf (cell-count cell) 0)
        (multiple-value-bind (structure blink line-size magnified)
            (lexter/manifests:read-record-common* records index
                                                  :structure :blink :line-size :magnified-half)
          (let ((n (min (ldb (byte 3 0) structure) (lexter/manifests:format-glyph-words format)))
                (types (ldb (byte 5 3) structure)))
            (setf (cell-count cell) n
                  (cell-blink cell) blink
                  (cell-line-size cell) line-size
                  (cell-magnified cell) magnified)
            (dotimes (i n)
              (let ((mask (and (plusp i) (logbitp (1- i) types))))
                (setf (aref (cell-mask cell) i) (if mask 1 0))
                (if mask
                    (multiple-value-bind (glyph selector operation reach)
                        (lexter/manifests:read-glyph-word* records index i t format)
                      (setf (aref (cell-selector cell) i) selector
                            (aref (cell-operation cell) i) (%operation-code operation)
                            (aref (cell-reach cell) i) reach)
                      (%cell-glyph cell i glyph atlas))
                    (multiple-value-bind (glyph selector ink)
                        (lexter/manifests:read-glyph-word* records index i nil format)
                      (setf (aref (cell-selector cell) i) selector
                            (aref (cell-ink cell) i) ink)
                      (%cell-glyph cell i glyph atlas))))))))
    cell))

(defun %decode-tiles (cell records index atlas store)
  "Decode the tiles of record INDEX of RECORDS, a tile record, into CELL: each
   tile's values from ATLAS's tile texture, and the palette indices of
   swatches A-D from STORE (LEXTER-D91)."
  (multiple-value-bind (bottom bh bv top th tv bottom-offset top-offset transparency top-above
                        cycle-a cycle-b grouping sa sb sc sd)
      (lexter/manifests:read-tile-record* records index (:bottom :tile) (:bottom :flip-h)
                                          (:bottom :flip-v) (:top :tile) (:top :flip-h)
                                          (:top :flip-v) :bottom-offset :top-offset
                                          :transparency :top-above :cycle-a :cycle-b :grouping
                                          :swatch-a :swatch-b :swatch-c :swatch-d)
    (setf (cell-bottom cell) (lexter/atlas:atlas-tile-pixels atlas bottom)
          (cell-top cell) (lexter/atlas:atlas-tile-pixels atlas top)
          (cell-bottom-flips cell) (+ bh (* 2 bv))
          (cell-top-flips cell) (+ th (* 2 tv))
          (cell-bottom-offset cell) bottom-offset
          (cell-top-offset cell) top-offset
          (cell-transparent cell) (* 4 transparency)
          (cell-top-above cell) top-above
          (cell-cycle-a cell) cycle-a
          (cell-cycle-b cell) cycle-b
          (cell-grouping cell) grouping)
    (loop :for swatch :in (list sa sb sc sd)
          :for k :from 0 :by 4
          :do (multiple-value-bind (s0 s1 s2 s3) (lexter/swatches:store-swatch store swatch)
                (let ((p (cell-positions cell)))
                  (setf (aref p k) s0 (aref p (+ k 1)) s1 (aref p (+ k 2)) s2
                        (aref p (+ k 3)) s3))))))

(declaim (inline cycle-position))
(defun cycle-position (c cycle-a cycle-b grouping clock-1 clock-2)
  "The color position that position C, 0-15, of a tile cell draws at the
   steps CLOCK-1 and CLOCK-2 of the two cycle clocks, by its cycle fields
   CYCLE-A and CYCLE-B and its GROUPING bit (LEXTER-D95): forward within its
   group, the sixteen-color cycles on the first clock, A-B on the first and
   C-D on the second."
  (declare (type (integer 0 15) c) (type (integer 0 3) cycle-a cycle-b) (type bit grouping)
           (type (unsigned-byte 32) clock-1 clock-2))
  (cond ((and (= grouping 1) (= cycle-a 0) (= cycle-b 0))
         (mod (+ c clock-1) 16))
        ((and (= grouping 1) (= cycle-a 3) (= cycle-b 3))
         (mod (- c clock-1) 16))
        (t
         (let* ((pair (floor c 8))
                (q (mod c 8))
                (field (if (zerop pair) cycle-a cycle-b))
                (clock (if (zerop pair) clock-1 clock-2)))
           (if (zerop field)
               c
               (let ((n (ash 1 field)))
                 (+ (* 8 pair)
                    (cond ((= field 3) (mod (+ q clock) 8))
                          ((= grouping 1) (+ (* n (floor q n)) (mod (+ q clock) n)))
                          ((< q n) (mod (+ q clock) n))
                          (t q)))))))))

(declaim (inline tile-value))
(defun tile-value (pixels flips x y cell-w cell-h)
  "The value of pixel X, Y of a tile's PIXELS, a cell's worth, under its FLIPS,
   bit 0 across and bit 1 down."
  (declare (type (simple-array (unsigned-byte 8) (*)) pixels) (type (integer 0 3) flips)
           (type (unsigned-byte 16) x y cell-w cell-h))
  (aref pixels (+ (* (if (logbitp 1 flips) (- cell-h 1 y) y) cell-w)
                  (if (logbitp 0 flips) (- cell-w 1 x) x))))

(defun %cell-glyph (cell i glyph atlas)
  (multiple-value-bind (pixels stride offset) (lexter/atlas:glyph-pixels atlas glyph)
    (setf (aref (cell-pixels cell) i) pixels
          (aref (cell-stride cell) i) stride
          (aref (cell-offset cell) i) offset)))

;;; --------------------------------------------------------------------------
;;; Drawing a pixel
;;; --------------------------------------------------------------------------

(declaim (inline pixel-slot))
(defun pixel-slot (cell x y cell-w cell-h blink-off)
  "The slot that pixel X, Y of CELL, decoded by DECODE-CELL, takes, by the
   procedure of Drawing a Pixel for the glyph formats (LEXTER-0016), in a
   cell CELL-W by CELL-H pixels: the topmost layer covering it after its
   masks, or the background slot. BLINK-OFF is the blink phase (LEXTER-D94).
   The second value is true when a layer covers the pixel."
  (declare (type cell cell) (type (unsigned-byte 16) x y cell-w cell-h)
           (optimize speed) (sb-ext:muffle-conditions sb-ext:compiler-note))
  (let ((background (cell-background cell))
        (n (cell-count cell)))
    (when (zerop n)
      (return-from pixel-slot (values background nil)))
    ;; LEXTER-D114: a cell with a line size reads its glyphs magnified two
    ;; times across, and down for double height
    (let* ((line-size (cell-line-size cell))
           (gx (if (zerop line-size) x (floor (+ (* (cell-magnified cell) cell-w) x) 2)))
           (gy (if (< line-size 2) y (floor (+ (* (- line-size 2) cell-h) y) 2)))
           (coverage 0)
           (layers 0))
      (declare (type (unsigned-byte 16) gx gy) (type (unsigned-byte #.+glyph-words+) coverage)
               (type (integer 0 #.+glyph-words+) layers))
      (dotimes (i n)
        (let ((p (logxor (lexter/atlas:glyph-ink (aref (cell-pixels cell) i)
                                                 (aref (cell-stride cell) i)
                                                 (aref (cell-offset cell) i) gx gy)
                         (aref (cell-selector cell) i))))
          (if (zerop (aref (cell-mask cell) i))
              (setf coverage (logior coverage (ash p layers))
                    layers (1+ layers))
              (let* ((r (min (1+ (aref (cell-reach cell) i)) layers))
                     (reached (ash (1- (ash 1 r)) (- layers r)))
                     (m (if (= p 1) reached 0))
                     (result (case (aref (cell-operation cell) i)
                               (0 (logior coverage m))
                               (1 (logand coverage m))
                               (2 (logxor coverage m))
                               (t (logandc2 m coverage)))))
                (declare (type (unsigned-byte #.+glyph-words+) reached m result))
                (setf coverage (logior (logandc2 coverage reached) (logand result reached)))))))
      (when (and (= 1 (cell-blink cell)) blink-off (plusp layers))
        (setf coverage (logandc2 coverage (ash 1 (1- layers)))))
      (let ((slot background) (covered nil) (l 0))
        (declare (type (integer 0 3) slot) (type (integer 0 #.+glyph-words+) l))
        (dotimes (i n)
          (when (zerop (aref (cell-mask cell) i))
            (when (logbitp l coverage)
              (setf slot (aref (cell-ink cell) i) covered t))
            (incf l)))
        (values slot covered)))))

(defun pixel-color (cell x y cell-w cell-h blink-off clock-1 clock-2)
  "The color that pixel X, Y of CELL takes, as an index into its colors: 0-3
   a slot of its swatch, by PIXEL-SLOT, or, in a tile cell, 4 + the color
   position a tile draws there (LEXTER-D91): the glyph layers over the top
   tile over the bottom tile, or the top tile over the glyphs when it is drawn
   above them, a transparent pixel of the top tile showing what lies beneath
   it, and a position moved by the offset and then by the cycles at the
   clocks' steps CLOCK-1 and CLOCK-2 (LEXTER-D95). The second value is true
   when a layer or a tile covers the pixel."
  (declare (type cell cell) (type (unsigned-byte 16) x y cell-w cell-h)
           (type (unsigned-byte 32) clock-1 clock-2)
           (optimize speed) (sb-ext:muffle-conditions sb-ext:compiler-note))
  (multiple-value-bind (slot covered) (pixel-slot cell x y cell-w cell-h blink-off)
    (if (not (cell-tiles cell))
        (values slot covered)
        (flet ((position-of (v offset)
                 (declare (type (integer 0 15) v) (type (integer 0 3) offset))
                 (+ 4 (cycle-position (mod (+ v (* 4 offset)) 16)
                                      (cell-cycle-a cell) (cell-cycle-b cell)
                                      (cell-grouping cell) clock-1 clock-2))))
          (let* ((top (cell-top cell))
                 (bottom (cell-bottom cell))
                 (top-v (and top (tile-value top (cell-top-flips cell) x y cell-w cell-h)))
                 (top-color (and top-v (/= top-v (cell-transparent cell))
                                 (position-of top-v (cell-top-offset cell))))
                 (bottom-color (and bottom
                                    (position-of (tile-value bottom (cell-bottom-flips cell)
                                                             x y cell-w cell-h)
                                                 (cell-bottom-offset cell)))))
            (cond ((and top-color (= 1 (cell-top-above cell))) (values top-color t))
                  (covered (values slot t))
                  (top-color (values top-color t))
                  (bottom-color (values bottom-color t))
                  (t (values slot nil))))))))

;;; --------------------------------------------------------------------------
;;; Drawing a grid
;;; --------------------------------------------------------------------------

(defun %cell-colors (cell palettes)
  "Fill CELL's colors from PALETTES, a palette store's bytes: the color of
   each slot of its swatch in its palette slot, or in slot 0 when the store
   has no such slot; a cell of the inline-color format has its own, filled
   when it was decoded (LEXTER-D82)."
  (declare (type cell cell) (type (simple-array (unsigned-byte 8) (*)) palettes))
  (let ((palette-slot (if (< (cell-palette-slot cell) (palette-store-slots palettes))
                          (cell-palette-slot cell)
                          0))
        (colors (cell-colors cell)))
    (flet ((fill-color (k entry)
             (let ((base (* (+ (* palette-slot lexter/swatches:+palette-entries+) entry)
                            lexter/manifests:+texel-bytes+)))
               (dotimes (j 3)
                 (setf (aref colors (+ (* k 3) j)) (aref palettes (+ base j)))))))
      (unless (cell-inline cell)
        (dotimes (s 4)
          (fill-color s (aref (cell-swatch cell) s))))
      (when (cell-tiles cell)
        (dotimes (c 16)
          (fill-color (+ 4 c) (aref (cell-positions cell) c)))))))

(defun %draw-cell (image cell left top cell-w cell-h scale palettes blink-off
                   draws-background clip-top clip-bottom &optional (clock-1 0) (clock-2 0))
  "Draw CELL, decoded, into IMAGE with its top left at LEFT, TOP, CELL-W by
   CELL-H pixels each SCALE image pixels square, within the image's rows
   CLIP-TOP to CLIP-BOTTOM. A pixel no layer covers is left as it is unless
   DRAWS-BACKGROUND. The slot of each of the cell's pixels in view is found
   once, however many image pixels it covers, and a cell with no layers and
   no tiles is filled with its background alone (LEXTER-D196). CLOCK-1 and
   CLOCK-2 are the steps of the cycle clocks (LEXTER-D95)."
  (declare (type image image) (type cell cell)
           (type fixnum left top clip-top clip-bottom)
           (type (unsigned-byte 16) cell-w cell-h) (type (integer 1 256) scale)
           (type (simple-array (unsigned-byte 8) (*)) palettes)
           (type (unsigned-byte 32) clock-1 clock-2)
           (optimize speed) (sb-ext:muffle-conditions sb-ext:compiler-note))
  (let* ((width (the (unsigned-byte 24) (array-dimension image 1)))
         ;; The image's rows and columns in which the cell is drawn
         (row-lo (max 0 clip-top top))
         (row-hi (min (array-dimension image 0) clip-bottom (+ top (* cell-h scale))))
         (col-lo (max 0 left))
         (col-hi (min width (+ left (* cell-w scale))))
         (colors (cell-colors cell)))
    (declare (type (unsigned-byte 24) width) (type fixnum row-lo row-hi col-lo col-hi))
    (when (and (< row-lo row-hi) (< col-lo col-hi)
               (or draws-background (plusp (cell-count cell)) (cell-tiles cell)))
      (%cell-colors cell palettes)
      (flet ((fill-rect (slot top bottom left right)
               (declare (type (integer 0 19) slot) (type (unsigned-byte 24) top bottom left right))
               (let ((r (aref colors (* slot 3)))
                     (g (aref colors (+ (* slot 3) 1)))
                     (b (aref colors (+ (* slot 3) 2))))
                 (loop :for sy fixnum :from top :below bottom
                       :do (loop :for i fixnum :from (* 3 (+ (* sy width) left))
                                   :below (* 3 (+ (* sy width) right)) :by 3
                                 :do (setf (row-major-aref image i) r
                                           (row-major-aref image (+ i 1)) g
                                           (row-major-aref image (+ i 2)) b))))))
        (declare (inline fill-rect))
        (if (and (zerop (cell-count cell)) (not (cell-tiles cell)))
            (fill-rect (cell-background cell) row-lo row-hi col-lo col-hi)
            ;; The cell's pixels whose squares lie in view
            (loop :for y fixnum :from (floor (- row-lo top) scale)
                    :below (ceiling (- row-hi top) scale)
                  :for y0 fixnum := (+ top (* y scale))
                  :do (loop :for x fixnum :from (floor (- col-lo left) scale)
                              :below (ceiling (- col-hi left) scale)
                            :for x0 fixnum := (+ left (* x scale))
                            :do (multiple-value-bind (slot covered)
                                    (pixel-color cell x y cell-w cell-h blink-off
                                                 clock-1 clock-2)
                                  (when (or covered draws-background)
                                    (fill-rect slot (max row-lo y0) (min row-hi (+ y0 scale))
                                               (max col-lo x0) (min col-hi (+ x0 scale))))))))))))

(defun render-grid (image grid atlas store palettes
                    &key overlays (x 0) (y 0) (scale 1) blink-off rows (clocks '(0 0)))
  "Draw GRID, its records naming positions of ATLAS, into IMAGE with its first
   cell's top left at X, Y, each atlas pixel SCALE image pixels square, and
   then the instances of OVERLAYS over it, in list order (LEXTER-D93).
   Swatches are read from STORE, a swatch store, and colors from PALETTES, a
   palette store's bytes (LEXTER-D195); a palette slot beyond it draws in
   slot 0. BLINK-OFF is the blink phase (LEXTER-D94). ROWS, spans of rows as
   (first-row count), draws those rows alone, and the overlays over them;
   without it every row is drawn (LEXTER-D190). CLOCKS, the steps of the two
   cycle clocks, cycle the colors of tile cells (LEXTER-D95). What lies
   outside IMAGE is not drawn. Returns IMAGE."
  (let* ((cell-w (lexter/atlas:atlas-cell-width atlas))
         (cell-h (lexter/atlas:atlas-cell-height atlas))
         (step-w (* cell-w scale))
         (step-h (* cell-h scale))
         (records (lexter/grid:display-grid-records grid))
         (cols (lexter/grid:display-grid-cols grid))
         (spans (or rows (list (list 0 (lexter/grid:display-grid-rows grid)))))
         (cell (make-cell))
         (copy (and overlays (lexter/manifests:make-record-array 1))))
    (dolist (span spans)
      (destructuring-bind (first count) span
        ;; The grid's rows of the span
        (loop :for row :from first :below (+ first count)
              :do (dotimes (col cols)
                    (decode-cell cell records (lexter/grid:cell-index grid col row) atlas store)
                    (%draw-cell image cell (+ x (* col step-w)) (+ y (* row step-h))
                                cell-w cell-h scale palettes blink-off t
                                most-negative-fixnum most-positive-fixnum
                                (first clocks) (second clocks))))
        ;; The overlays over them, clipped to them
        (when overlays
          (let ((instances (lexter/overlays:overlay-list-instances overlays))
                (clip-top (+ y (* first step-h)))
                (clip-bottom (+ y (* (+ first count) step-h))))
            (dotimes (i (lexter/overlays:overlay-list-count overlays))
              (multiple-value-bind (px py unit draws-background)
                  (lexter/manifests:read-overlay-placement instances i :x :y :unit :draws-background)
                (let ((left (if (eq unit :cells) (* px step-w) (* px scale)))
                      (top (if (eq unit :cells) (* py step-h) (* py scale))))
                  (decode-cell cell (lexter/manifests:overlay-record instances i copy) 0 atlas store)
                  (%draw-cell image cell (+ x left) (+ y top)
                              cell-w cell-h scale palettes blink-off (= draws-background 1)
                              clip-top clip-bottom (first clocks) (second clocks)))))))))
    image))

;;; --------------------------------------------------------------------------
;;; Entries (LEXTER-D190)
;;; --------------------------------------------------------------------------

(defstruct (entry (:constructor make-entry (grid atlas &key overlays (x 0) (y 0) (scale 1) rows)))
  "A grid of records and what it is drawn with: the atlas its records name
   positions of (LEXTER-D189), the overlay list drawn over it, the image
   pixel at which its first cell is drawn, its integer pixel scale, and the
   spans of rows to draw, or NIL for every row (LEXTER-D190)."
  grid
  atlas
  overlays
  (x 0 :type fixnum)
  (y 0 :type fixnum)
  (scale 1 :type (integer 1))
  rows)

(defun entry-right (entry)
  "The image column just beyond ENTRY's grid."
  (+ (entry-x entry)
     (* (lexter/grid:display-grid-cols (entry-grid entry))
        (lexter/atlas:atlas-cell-width (entry-atlas entry))
        (entry-scale entry))))

(defun entry-bottom (entry)
  "The image row just beyond ENTRY's grid."
  (+ (entry-y entry)
     (* (lexter/grid:display-grid-rows (entry-grid entry))
        (lexter/atlas:atlas-cell-height (entry-atlas entry))
        (entry-scale entry))))

(defun render-entries (entries store palettes &key image width height blink-off (clocks '(0 0)))
  "Draw ENTRIES, in list order, a later entry over an earlier one, into IMAGE,
   or into a fresh black image of WIDTH by HEIGHT pixels, by default just
   large enough for every entry (LEXTER-D190, LEXTER-D194). Each is drawn by
   RENDER-GRID with its own atlas, origin, scale, overlays, and spans; every
   entry reads swatches from STORE and colors from PALETTES, a palette
   store's bytes (LEXTER-D195). BLINK-OFF is the blink phase. Returns the
   image."
  (let ((image (or image
                   (make-image (or width (reduce #'max entries :key #'entry-right :initial-value 0))
                               (or height (reduce #'max entries :key #'entry-bottom :initial-value 0))))))
    (dolist (entry entries image)
      (render-grid image (entry-grid entry) (entry-atlas entry) store palettes
                   :overlays (entry-overlays entry)
                   :x (entry-x entry) :y (entry-y entry) :scale (entry-scale entry)
                   :blink-off blink-off :rows (entry-rows entry) :clocks clocks))))

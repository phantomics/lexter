;;;; Tile sheets: tile sets read from PNG images, and the tile demo
;;;;
;;;; A tile sheet is an image of tiles in a grid, each WIDTH by HEIGHT pixels,
;;;; the grid perhaps inset by a margin and its tiles parted by spacing. Each
;;;; tile is read as values 0-3: 0 where the sheet is transparent, or of its
;;;; key color, and 1-3 for its other colors, darkest first, so that the
;;;; tiles are drawn as one-bit glyphs, a layer for each color
;;;; (LEXTER-DRAFT-glyph-tiles). PNG images are read with pngload, which this
;;;; system alone depends on (LEXTER-DRAFT-glyph-tiles-D7).
;;;;
;;;; The tile demo draws a map of Kenney's 1-Bit Pack (CC0), sample_fantasy,
;;;; which the pack draws with its sheet tileset_legacy.png, in Tiled's TMX
;;;; format.

(defpackage #:lexter/tile-sheets
  (:use #:cl)
  (:export #:sheet-tiles
           #:read-tile-sheet
           #:load-tile-sheet
           #:transform-tile
           #:read-tile-map
           #:map-tile-set
           #:draw-tile-demo
           #:run-tile-demo))

(in-package #:lexter/tile-sheets)

;;; --------------------------------------------------------------------------
;;; Reading a sheet
;;; --------------------------------------------------------------------------

(defun %sheet-pixel (data y x)
  "The color #xRRGGBB of pixel X, Y of DATA, an image as pngload gives it,
   of 1-4 channels, and whether it is opaque: its alpha, if it has one, at
   least one half."
  (let ((channels (if (= 3 (array-rank data)) (array-dimension data 2) 1)))
    (flet ((c (k) (if (= 1 channels) (aref data y x) (aref data y x k))))
      (case channels
        ((1 2) (let ((g (c 0)))
                 (values (logior (ash g 16) (ash g 8) g) (or (= channels 1) (>= (c 1) 128)))))
        (t (values (logior (ash (c 0) 16) (ash (c 1) 8) (c 2))
                   (or (= channels 3) (>= (c 3) 128))))))))

(defun %luminance (color)
  (+ (* 299 (ldb (byte 8 16) color)) (* 587 (ldb (byte 8 8) color)) (* 114 (ldb (byte 8 0) color))))

(defun sheet-tiles (data &key (tile-width 16) (tile-height 16) (spacing 0) (margin 0)
                              (key-color :corner) count)
  "The tiles of DATA, an image as pngload gives it, rows by columns of 1-4
   channels: a list of each tile's pixels, TILE-WIDTH by TILE-HEIGHT values
   0-3, row-major, read row by row of the sheet, COUNT of them or all; and a
   list of each tile's colors, those of its values 1-3. A pixel is 0 where it
   is transparent or of KEY-COLOR, #xRRGGBB, by default the color of the
   sheet's first pixel when the sheet has no alpha, or NIL for none. A
   tile's other colors take values 1-3, darkest first. Signals an error for a
   tile of more than three other colors."
  (let* ((height (array-dimension data 0))
         (width (array-dimension data 1))
         (alpha (and (= 3 (array-rank data)) (evenp (array-dimension data 2))))
         (key (if (eq key-color :corner)
                  (and (not alpha) (values (%sheet-pixel data margin margin)))
                  key-color))
         (across (floor (+ (- width (* 2 margin)) spacing) (+ tile-width spacing)))
         (down (floor (+ (- height (* 2 margin)) spacing) (+ tile-height spacing)))
         (total (min (* across down) (or count (* across down))))
         (tiles '())
         (colors '()))
    (dotimes (n total)
      (multiple-value-bind (ty tx) (floor n across)
        (let ((x0 (+ margin (* tx (+ tile-width spacing))))
              (y0 (+ margin (* ty (+ tile-height spacing))))
              (seen '()))
          (dotimes (y tile-height)
            (dotimes (x tile-width)
              (multiple-value-bind (color opaque) (%sheet-pixel data (+ y0 y) (+ x0 x))
                (when (and opaque (not (eql color key)))
                  (pushnew color seen)))))
          (when (> (length seen) 3)
            (error "Tile ~d of the sheet has ~d colors besides its background; ~
                    a tile has at most 3." n (length seen)))
          (let ((ordered (sort seen #'< :key #'%luminance))
                (pixels (make-array (* tile-width tile-height)
                                    :element-type '(unsigned-byte 8) :initial-element 0)))
            (dotimes (y tile-height)
              (dotimes (x tile-width)
                (multiple-value-bind (color opaque) (%sheet-pixel data (+ y0 y) (+ x0 x))
                  (when (and opaque (not (eql color key)))
                    (setf (aref pixels (+ (* y tile-width) x))
                          (1+ (position color ordered)))))))
            (push pixels tiles)
            (push ordered colors)))))
    (values (nreverse tiles) (nreverse colors))))

(defun read-tile-sheet (path &rest keys &key tile-width tile-height spacing margin key-color count)
  "The tiles of the PNG sheet at PATH and their colors, as SHEET-TILES gives
   them."
  (declare (ignore tile-width tile-height spacing margin key-color count))
  (apply #'sheet-tiles (pngload:data (pngload:load-file path :flatten nil)) keys))

(defun load-tile-sheet (path &key (tile-width 16) (tile-height 16) (spacing 0) (margin 0)
                                  (key-color :corner) count scale stand-ins)
  "A tile set of the tiles of the PNG sheet at PATH, read as READ-TILE-SHEET
   reads them, with their colors, SCALE, and STAND-INS as MAKE-TILE-SET takes
   them."
  (multiple-value-bind (tiles colors)
      (read-tile-sheet path :tile-width tile-width :tile-height tile-height :spacing spacing
                            :margin margin :key-color key-color :count count)
    (lexter/atlas:make-tile-set tiles :width tile-width :height tile-height
                                      :scale scale :stand-ins stand-ins :colors colors
                                      :name (pathname-name path))))

(defun transform-tile (pixels width height &key flip-h flip-v diagonal)
  "PIXELS, a tile WIDTH by HEIGHT, transformed as Tiled transforms a tile:
   transposed when DIAGONAL, which needs a square tile, then mirrored across
   with FLIP-H and down with FLIP-V."
  (when (and diagonal (/= width height))
    (error "A tile of ~dx~d cannot be flipped diagonally." width height))
  (let ((out (make-array (* width height) :element-type '(unsigned-byte 8))))
    (dotimes (y height out)
      (dotimes (x width)
        (let* ((sx (if flip-h (- width 1 x) x))
               (sy (if flip-v (- height 1 y) y)))
          (when diagonal (rotatef sx sy))
          (setf (aref out (+ (* y width) x)) (aref pixels (+ (* sy width) sx))))))))

;;; --------------------------------------------------------------------------
;;; Tiled maps
;;; --------------------------------------------------------------------------

(defun %attribute (text name start)
  "The integer value of attribute NAME in TEXT after START."
  (let* ((key (format nil "~a=\"" name))
         (at (+ (search key text :start2 start) (length key))))
    (parse-integer text :start at :end (position #\" text :start at))))

(defun read-tile-map (path)
  "The first layer of the Tiled map at PATH, a TMX file in CSV encoding: its
   width and height in tiles, and a vector of its global tile ids, row by
   row, each with Tiled's flip bits."
  (let* ((text (uiop:read-file-string path))
         (map (search "<map " text))
         (start (+ (search ">" text :start2 (search "<data encoding=\"csv\"" text)) 1))
         (end (search "</data>" text :start2 start))
         (ids (make-array 0 :adjustable t :fill-pointer 0)))
    (loop :with i := start
          :while (< i end)
          :do (multiple-value-bind (value next)
                  (parse-integer text :start i :end end :junk-allowed t)
                (if value
                    (progn (vector-push-extend value ids) (setf i next))
                    (incf i))))
    (values (%attribute text "width" map) (%attribute text "height" map) (coerce ids 'vector))))

(defun map-tile-set (sheet-tiles sheet-colors ids width height)
  "A tile set of the tiles that the map IDS, Tiled global ids, uses, each id
   with its flip bits a tile of its own, transformed from SHEET-TILES, each
   WIDTH by HEIGHT, whose colors are SHEET-COLORS; and a hash table from each
   id to its tile."
  (let ((index (make-hash-table))
        (tiles '())
        (colors '())
        (sheet-tiles (coerce sheet-tiles 'vector))
        (sheet-colors (coerce sheet-colors 'vector)))
    (loop :for id :across ids
          :for sheet := (1- (logand id #x0FFFFFFF))
          :unless (or (minusp sheet) (gethash id index))
            :do (setf (gethash id index) (length tiles))
                (push (transform-tile (aref sheet-tiles sheet) width height
                                      :flip-h (logbitp 31 id) :flip-v (logbitp 30 id)
                                      :diagonal (logbitp 29 id))
                      tiles)
                (push (aref sheet-colors sheet) colors))
    (values (lexter/atlas:make-tile-set (nreverse tiles) :width width :height height
                                                         :colors (nreverse colors)
                                                         :name "map")
            index)))

;;; --------------------------------------------------------------------------
;;; The tile demo (LEXTER-DRAFT-glyph-tiles-D7)
;;; --------------------------------------------------------------------------

(defvar *tile-demo-cursor* (list 0 0 1 1)
  "The tile demo's cursor, its column and row, and the grid's columns and
   rows, which the arrow keys move it within.")

(glfw:def-key-callback tile-demo-keys (window key scancode action mods)
  (declare (ignore scancode mods))
  (when (member action '(:press :repeat))
    (destructuring-bind (col row cols rows) *tile-demo-cursor*
      (case key
        (:escape (glfw:set-window-should-close window t))
        (:left  (setf (first *tile-demo-cursor*) (max 0 (1- col))))
        (:right (setf (first *tile-demo-cursor*) (min (1- cols) (1+ col))))
        (:up    (setf (second *tile-demo-cursor*) (max 0 (1- row))))
        (:down  (setf (second *tile-demo-cursor*) (min (1- rows) (1+ row))))))))

(defparameter *tile-demo-ground* #x472D3C
  "The ground color of Kenney's sheets, the tile demo's background.")

(defun draw-tile-demo (grid set index ids map-width map-height &key (hero '(23 13)))
  "Write the tile demo's scene into GRID through the API: the map IDS,
   MAP-WIDTH by MAP-HEIGHT tiles of SET, INDEX giving each id's tile, each
   tile in the colors of its sheet over the ground; the hero, an @ in white
   drawn over the tile at HERO, a column and row of the map; and beneath the
   map two lines of text. Return the cells a tile takes across and down."
  (let* ((layout (lexter/atlas:atlas-tile-layout (lexter/grid:display-grid-atlas grid) set))
         (tw (lexter/atlas:tile-layout-cols layout))
         (th (lexter/atlas:tile-layout-rows layout))
         (ground *tile-demo-ground*)
         (cols (lexter/grid:display-grid-cols grid)))
    (lexter/surface:fill-cells grid 0 0 cols (lexter/grid:display-grid-rows grid)
                               :colors (list ground ground ground ground))
    (dotimes (my map-height)
      (dotimes (mx map-width)
        (let ((tile (gethash (aref ids (+ (* my map-width) mx)) index)))
          (when tile
            (let ((c (lexter/atlas:tile-colors set tile)))
              (lexter/surface:put-tile grid (* mx tw) (* my th) set tile
                                       :colors (list ground (or (first c) 0) (or (second c) 0)
                                                     #xFFFFFF)
                                       :char (and (equal (list mx my) hero) #\@)))))))
    (let ((row (* map-height th))
          (text (list ground #xC0C0C0 #xFFFFFF 0)))
      (lexter/surface:put-string grid 1 row
                                 "Kenney's 1-Bit Pack (CC0), sample_fantasy: tiles drawn as one-bit glyphs"
                                 :colors text)
      (lexter/surface:put-string grid 1 (1+ row)
                                 "Arrows move the cursor, an outlined block over tiles. Escape quits."
                                 :colors text))
    (values tw th)))

(defun run-tile-demo (&key (pack-path (asdf:system-relative-pathname :lexter "../../fonts/Kenney1Bit/"))
                           fonts pixel-scale stop-flag)
  "Open a window and draw the map sample_fantasy of Kenney's 1-Bit Pack, found
   in PACK-PATH, its tiles packed into the atlas of FONTS, a font chain, by
   default Unifont, and enlarged to its cells (LEXTER-DRAFT-glyph-tiles-D2).
   The arrow keys move a block cursor, drawn as the outlined block over tiles
   (LEXTER-DRAFT-glyph-tiles-D6); Escape or closing the window quits.
   PIXEL-SCALE: integer multiplier for nearest-neighbour scaling, or NIL to
   detect it from the monitor. STOP-FLAG: a list whose CAR is checked each
   frame; a NIL CAR ends the demo."
  (let* ((fonts (or fonts (list (lexter/pcf:load-pcf
                                 (namestring (asdf:system-relative-pathname
                                              :lexter "../unifont-17.0.04.pcf.gz"))))))
         (pack (uiop:ensure-directory-pathname pack-path))
         (cell-w (lexter/pcf:bitmap-font-cell-width (first fonts)))
         (cell-h (lexter/pcf:bitmap-font-cell-height (first fonts))))
    (multiple-value-bind (map-width map-height ids)
        (read-tile-map (merge-pathnames "Tilemap/sample_fantasy.tmx" pack))
      (multiple-value-bind (sheet colors)
          (read-tile-sheet (namestring (merge-pathnames "Tilemap/tileset_legacy.png" pack))
                           :spacing 1)
        (multiple-value-bind (set index) (map-tile-set sheet colors ids 16 16)
          (multiple-value-bind (scale tw th) (lexter/atlas:tile-set-fit set cell-w cell-h)
            (declare (ignore scale))
            (let* ((cols (* map-width tw))
                   (rows (+ 2 (* map-height th))))
              (glfw:initialize)
              (unwind-protect
                   (let* ((pixel-scale (or pixel-scale (lexter/demo:detect-hidpi-scale) 1))
                          (win-w (* cols cell-w pixel-scale))
                          (win-h (* rows cell-h pixel-scale)))
                     (format t "~&~d tiles, ~dx~d cells each, in a window of ~dx~d~%"
                             (lexter/atlas:tile-set-count set) tw th win-w win-h)
                     (glfw:with-window (:title "lexter tile demo" :width win-w :height win-h
                                        :resizable nil
                                        :context-version-major 3 :context-version-minor 3
                                        :opengl-profile :opengl-core-profile
                                        :opengl-forward-compat t)
                       (gl:viewport 0 0 win-w win-h)
                       (glfw:swap-interval 1)
                       (let* ((atlas (lexter/atlas:build-atlas fonts :tile-sets (list set)))
                              (grid (lexter/grid:make-display-grid :cols cols :rows rows
                                                                   :atlas atlas))
                              (store (lexter/swatches:make-swatch-store))
                              (renderer (lexter/renderer:make-renderer atlas win-w win-h
                                                                       :pixel-scale pixel-scale))
                              (overlays (lexter/overlays:make-overlay-list)))
                         (setf *tile-demo-cursor* (list (* 24 tw) (* 13 th) cols rows))
                         (draw-tile-demo grid set index ids map-width map-height)
                         (glfw:set-key-callback 'tile-demo-keys)
                         (loop :until (or (glfw:window-should-close-p)
                                          (and stop-flag (not (car stop-flag))))
                               :do (lexter/overlays:clear-overlay-list overlays)
                                   (lexter/overlays:add-cursor overlays grid
                                                               (first *tile-demo-cursor*)
                                                               (second *tile-demo-cursor*) :block)
                                   (lexter/renderer:render-frame renderer grid store
                                                                 :overlays overlays)
                                   (glfw:swap-buffers)
                                   (glfw:poll-events))
                         (lexter/renderer:destroy-renderer renderer))))
                (glfw:terminate)))))))))

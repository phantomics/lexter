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
           #:read-sheet-file
           #:read-tile-sheet
           #:load-tile-sheet
           #:transform-tile
           #:read-tile-map
           #:map-tile-set
           #:draw-tile-demo
           #:run-tile-demo
           #:png-matrix
           #:tile-font-demo-sets
           #:tile-font-demo-atlas-sets
           #:bind-tile-font-demo
           #:draw-tile-font-demo
           #:run-tile-font-demo))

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
;;; Sheets of values
;;; --------------------------------------------------------------------------

(defun %section-header (line)
  "The name and kind, :INDICES or :PALETTE, of LINE when it heads a section of
   a sheet file, as \"Donpachi font indices:\" does, or NIL; a name's
   trailing \" font\" is dropped, so that \"Donpachi palette:\" names the
   same sheet."
  (let ((line (string-right-trim '(#\Space #\Tab #\Return) line)))
    (loop :for (suffix kind) :in '((" indices:" :indices) (" palette:" :palette))
          :when (and (> (length line) (length suffix))
                     (string= suffix line :start2 (- (length line) (length suffix))))
            :return (let ((name (subseq line 0 (- (length line) (length suffix)))))
                      (values (if (and (> (length name) 5)
                                       (string-equal " font" name :start2 (- (length name) 5)))
                                  (subseq name 0 (- (length name) 5))
                                  name)
                              kind)))))

(defun %parse-rows (text)
  "TEXT, rows of integers a line, as APL prints a matrix, as a 2D array."
  (let ((rows (loop :for line :in (uiop:split-string text :separator '(#\Newline))
                    :for row := (with-input-from-string (in line)
                                  (loop :for value := (read in nil nil)
                                        :while value :collect value))
                    :when row :collect row)))
    (make-array (list (length rows) (length (first rows))) :initial-contents rows)))

(defun read-sheet-file (path)
  "The sections of the sheet file at PATH, as an alist of each name and a
   plist of its :INDICES, a 2D array of a sheet's values, and its :PALETTE, a
   list of colors as lists of red, green, and blue. A section is headed by a
   line ending in \"indices:\" or \"palette:\"; its body is a Lisp form, as
   #2A((...)) or ((r g b) ...), or rows of integers, as APL prints a matrix."
  (let* ((lines (uiop:read-file-lines path))
         (sections '())
         (current nil)
         (body '()))
    (flet ((finish ()
             (when current
               (destructuring-bind (name kind) current
                 (let* ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                                           (format nil "~{~a~%~}" (reverse body))))
                        (value (if (and (plusp (length text))
                                        (member (char text 0) '(#\# #\()))
                                   (let ((*read-eval* nil)) (read-from-string text))
                                   (%parse-rows text)))
                        (entry (or (assoc name sections :test #'string=)
                                   (first (push (list name) sections)))))
                   (setf (cdr entry) (list* kind value (cdr entry))))))))
      (dolist (line lines)
        (multiple-value-bind (name kind) (%section-header line)
          (if name
              (progn (finish) (setf current (list name kind) body '()))
              (push line body))))
      (finish))
    (nreverse sections)))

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

;;; --------------------------------------------------------------------------
;;; The tile format's demo (LEXTER-DRAFT-tile-format-D7)
;;; --------------------------------------------------------------------------
;;;
;;; Three arcade fonts of the steward's sheet file, each a sheet of values: the
;;; Donpachi font, 8 by 16, its eight greens cycling as A-B's one group of
;;; eight over the steward's bubbler, 16 by 16, cycling as C-D's on the second
;;; clock; R-Type Leo's, 8 by 8 enlarged to 16 by 16, its four greens
;;; radiating as A-B's first four over the bubbler; and Saboten Bomber's, 8
;;; by 8 enlarged, all sixteen colors cycling over a still pattern of glyph
;;; layers. The fonts' shadows are glyph layers where the swatches have no
;;; room for them. Beneath them, the steward's BlockGradient blocks are keys
;;; in three palettes, a cursor among them, and one pressed.

(defparameter *tile-font-chars*
  " !\"#$%&'()*+,-./0123456789:;←=→?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[¥]^_ abcdefghijklmnopqrstuvwxyz    "
  "The characters the steward's arcade fonts draw, in the order of their
   sheets' glyphs: ASCII 0x20-0x7E, with ←, →, and ¥ for <, >, and \\, and
   the backquote and {|}~ blank.")

(defparameter *block-gradient-colors* '(#x1F2029 #x3D3433 #x735140 #xA17D54 #xC6C955)
  "BlockGradient's five colors, dark to light, values 0-4.")

(defparameter *block-palettes*
  '((#x1F2029 #x3D3433 #x735140 #xA17D54 #xC6C955)
    (#x101828 #x203858 #x3060A0 #x60A0D8 #xC0E8FF)
    (#x200810 #x502030 #x904050 #xD07070 #xFFD0A0))
  "Three palettes of five colors the keys are drawn in: the sheet's own, and
   two more, dark to light.")

(defun png-matrix (path colors)
  "The PNG image at PATH as a matrix of values, rows by columns: each pixel
   the position of its color in COLORS, a list of #xRRGGBB. Signals an error
   for a color COLORS lacks."
  (let* ((data (pngload:data (pngload:load-file (namestring path) :flatten nil)))
         (matrix (make-array (list (array-dimension data 0) (array-dimension data 1)))))
    (dotimes (y (array-dimension data 0) matrix)
      (dotimes (x (array-dimension data 1))
        (let ((color (%sheet-pixel data y x)))
          (setf (aref matrix y x)
                (or (position color colors)
                    (error "The color #x~6,'0X at ~d, ~d of ~a is not among the sheet's."
                           color x y path))))))))

(defun tile-font-demo-sets (&key (tilesets (asdf:system-relative-pathname :lexter "../tilesets/")))
  "The tile sets of the tile format's demo, as a plist, from the sheet file
   tileIndices.txt and BlockGradient.png in TILESETS: :BUBBLER, :DONPACHI and
   :DONPACHI-SHADOW, :RTYPE, :SABOTEN and :SABOTEN-SHADOW, and :BLOCKS. The
   fonts' values are the sheet file's indices less 1, their ramps first, with
   the background their transparent value and the shadow a set of glyphs, or
   R-Type's in its swatches; the bubbler's are its indices less 2, drawn at
   offset 2 (LEXTER-DRAFT-tile-format-D6)."
  (let* ((dir (uiop:ensure-directory-pathname tilesets))
         (file (read-sheet-file (merge-pathnames "tileIndices.txt" dir))))
    (flet ((sheet (name) (or (cdr (assoc name file :test #'string=))
                             (error "The sheet file has no section ~s." name)))
           (font (matrix size &rest keys)
             (apply #'lexter/atlas:make-tile-set (lexter/atlas:matrix-tiles matrix 8 size :map (getf keys :map))
                    :width 8 :height size :stand-ins *tile-font-chars*
                    (alexandria:remove-from-plist keys :map))))
      (destructuring-bind (&key ((:indices bubbler)) ((:palette bubbler-palette))) (sheet "bubbler")
        (destructuring-bind (&key ((:indices donpachi)) ((:palette donpachi-palette))) (sheet "Donpachi")
          (destructuring-bind (&key ((:indices rtype)) ((:palette rtype-palette))) (sheet "R-Type Leo")
            (destructuring-bind (&key ((:indices saboten)) ((:palette saboten-palette)))
                (sheet "Saboten Bomber")
              (list
               :bubbler (lexter/atlas:make-tile-set
                         (lexter/atlas:matrix-tiles bubbler 16 16 :map (lambda (v) (- v 2)))
                         :kind :tiles :width 16 :height 16 :offset 2 :palette bubbler-palette
                         :cycle-b 3 :name "bubbler")
               :donpachi (font donpachi 16 :kind :tiles :name "Donpachi"
                               :map (lambda (v) (if (<= v 8) (1- v) 8))
                               :palette donpachi-palette :transparency 2 :cycle-a 3)
               :donpachi-shadow (font donpachi 16 :name "Donpachi shadow"
                                      :map (lambda (v) (if (= v 10) 1 0)))
               :rtype (font rtype 8 :kind :tiles :name "R-Type Leo"
                            :map (lambda (v) (case v (5 4) (6 5) (t (1- v))))
                            :palette (append rtype-palette '(nil (14 14 14)))
                            :transparency 1 :cycle-a 2)
               :saboten (font saboten 8 :kind :tiles :name "Saboten Bomber"
                              :map (lambda (v) (if (>= v 14) 0 v))
                              :palette saboten-palette :transparency 0 :grouping 1)
               :saboten-shadow (font saboten 8 :name "Saboten Bomber shadow"
                                     :map (lambda (v) (if (= v 15) 1 0)))
               :blocks (lexter/atlas:make-tile-set
                        (lexter/atlas:matrix-tiles
                         (png-matrix (merge-pathnames "BlockGradient.png" dir) *block-gradient-colors*)
                         16 16)
                        :kind :tiles :width 16 :height 16 :palette *block-gradient-colors*
                        :name "BlockGradient")))))))))

(defun tile-font-demo-atlas-sets (sets)
  "The tile sets of SETS, as TILE-FONT-DEMO-SETS gives them, to pack."
  (loop :for (nil set) :on sets :by #'cddr :collect set))

(defun bind-tile-font-demo (sets table slot)
  "Bind SETS of the tile format to a tile palette in SLOT, interning in TABLE,
   and return it."
  (lexter/surface:bind-tile-sets (remove :glyphs (tile-font-demo-atlas-sets sets)
                                         :key #'lexter/atlas:tile-set-kind)
                                 table slot))

(defun draw-tile-font-demo (grid sets palette table &key (selected 0) pressed)
  "Write the tile format's demo into GRID, whose atlas holds SETS, bound to
   the tile palette PALETTE, interning glyph swatches in TABLE: the three
   fonts, a line of text through which the bubbler shows, a row of keys, key
   SELECTED pressed when PRESSED, and a row of every cycle code. Glyph swatches name the default
   palette's sixteen colors, which a tile palette shares, so that glyphs look
   alike in tile cells and in cells of the grid's own palette
   (LEXTER-DRAFT-tile-format-D3). Returns the column and row of the selected
   key."
  (let* ((cols (lexter/grid:display-grid-cols grid))
         (rows (lexter/grid:display-grid-rows grid))
         (index (lambda (color) (lexter/surface:tile-palette-index palette color)))
         (text (lexter/swatches:intern-swatch table 0 7 15 (funcall index #x001000)))
         (dim (lexter/swatches:intern-swatch table 0 8 15 0))
         (bubbler (getf sets :bubbler)))
    (lexter/surface:fill-cells grid 0 0 cols rows :swatch text)
    (lexter/surface:put-string grid 1 0 "Lexter: the tile format, its colors cycling on two clocks"
                               :swatch text :ink-slot 2)
    ;; Donpachi over the bubbler, its shadow as glyph layers in slot 3
    (lexter/surface:put-tile-string grid 1 2 "DONPACHI: EIGHT GREENS OVER THE BUBBLER"
                                    (getf sets :donpachi) :beneath (list bubbler 0)
                                    :shadow (getf sets :donpachi-shadow) :shadow-ink-slot 3
                                    :swatch text)
    ;; R-Type Leo, enlarged, its shadow in its swatches
    (lexter/surface:put-tile-string grid 1 4 "R-TYPE LEO 16X16" (getf sets :rtype)
                                    :beneath (list bubbler 0) :swatch text)
    ;; Saboten Bomber, all sixteen colors, over a still pattern of glyphs
    (let ((shade (lexter/surface:char-glyph grid (code-char #x2591))))
      (loop :for c :from 1 :below 37
            :do (lexter/surface:put-cell grid c 6 `((:layer :glyph ,shade :ink-slot 1)) :swatch dim))
      (let ((c 1))
        (loop :for char :across "SABOTEN BOMBER"
              :do (let ((tile (lexter/surface:tile-font-tile (getf sets :saboten) char)))
                    (dotimes (dx 2)
                      (lexter/surface:put-tiles
                       grid (+ c dx) 6 :top (list (getf sets :saboten) tile :cell (list dx 0))
                       :above-glyphs t :swatch dim
                       :glyphs (append (list (list :layer :glyph shade :ink-slot 1))
                                       (lexter/surface::%shadow-glyphs
                                        grid (getf sets :saboten-shadow) tile dx 0 3))))
                    (incf c 2)))))
    ;; Text in the grid's font, its letters windows onto the bubbler
    (let ((c 1))
      (loop :for char :across "The bubbler seen through text of the grid's own font"
            :while (< c cols)
            :do (lexter/surface:put-tiles grid c 8 :bottom (list bubbler 0 :cell (list (mod c 2) 0))
                                                   :glyphs `((:layer :char ,char :selector 1 :ink-slot 0))
                                                   :swatch text :char nil)
                (incf c)))
    ;; Keys of BlockGradient's blocks, in three palettes
    (lexter/surface:put-string grid 1 10 "Keys: arrows select, space presses; the cursor over a key is outlined"
                               :swatch text :ink-slot 1)
    (let ((blocks (getf sets :blocks))
          (selected-place nil))
      (dotimes (k 12)
        (let* ((c (+ 1 (* 3 k)))
               (palette-colors (nth (floor k 4) *block-palettes*))
               (down (and pressed (= k selected))))
          (lexter/surface:put-tiles grid c 12 :bottom (list blocks (if down 22 14))
                                              :colors (append palette-colors
                                                              (make-list 11 :initial-element 0))
                                              :swatch text
                                              :glyphs (lambda (dx dy)
                                                        (declare (ignore dy))
                                                        (let ((label (format nil "F~x" (1+ k))))
                                                          (when (< dx (length label))
                                                            `((:layer :char ,(char label dx)
                                                               :ink-slot ,(if down 1 2)))))))
          (when (= k selected) (setf selected-place (list c 12)))))
      ;; Every cycle code, each in two cells of the bubbler, its values drawn
      ;; in A-B and in C-D (LEXTER-D95)
      (let ((c 8))
        (lexter/surface:put-string grid 1 13 "Cycles" :swatch text :ink-slot 1)
        (dotimes (g 2)
          (dotimes (a 4)
            (dotimes (b 4)
              (loop :for offset :in '(0 2)
                    :for dx :from 0
                    :do (lexter/surface:put-tiles grid (+ c dx) 13
                                                  :bottom (list bubbler 0 :offset offset :cell (list dx 0))
                                                  :cycle-a a :cycle-b b :grouping g :swatch text))
              (incf c 2)))))
      (lexter/surface:put-string grid 1 14 "Escape quits." :swatch text :ink-slot 1)
      selected-place)))

(defvar *tile-font-demo-keys* (list 0 nil)
  "The tile format demo's selected key and whether it is pressed.")

(glfw:def-key-callback tile-font-demo-keys (window key scancode action mods)
  (declare (ignore scancode mods))
  (when (member action '(:press :repeat))
    (case key
      (:escape (glfw:set-window-should-close window t))
      (:left  (setf (first *tile-font-demo-keys*) (max 0 (1- (first *tile-font-demo-keys*)))))
      (:right (setf (first *tile-font-demo-keys*) (min 11 (1+ (first *tile-font-demo-keys*)))))
      (:space (setf (second *tile-font-demo-keys*) (not (second *tile-font-demo-keys*)))))))

(defun run-tile-font-demo (&key (tilesets (asdf:system-relative-pathname :lexter "../tilesets/"))
                                (font (asdf:system-relative-pathname :lexter "../dosfonts/IGSVGA8.F16"))
                                (cycle-rates '(12 6)) pixel-scale stop-flag)
  "Open a window and draw the tile format's demo (DRAW-TILE-FONT-DEMO) in FONT,
   an 8-by-16 font, its sheets from TILESETS, the two clocks stepping
   CYCLE-RATES a second. The arrow keys select a key, space presses it, and
   Escape or closing the window quits. PIXEL-SCALE: integer multiplier, or NIL
   to detect it from the monitor. STOP-FLAG: a list whose CAR is checked each
   frame; a NIL CAR ends the demo."
  (let* ((sets (tile-font-demo-sets :tilesets tilesets))
         (fonts (list (lexter/pcf:load-font (namestring font))))
         (cols 80) (rows 15)
         (cell-w (lexter/pcf:bitmap-font-cell-width (first fonts)))
         (cell-h (lexter/pcf:bitmap-font-cell-height (first fonts))))
    (glfw:initialize)
    (unwind-protect
         (let* ((pixel-scale (or pixel-scale (lexter/demo:detect-hidpi-scale) 1))
                (win-w (* cols cell-w pixel-scale))
                (win-h (* rows cell-h pixel-scale)))
           (glfw:with-window (:title "lexter tile format demo" :width win-w :height win-h
                              :resizable nil :context-version-major 3 :context-version-minor 3
                              :opengl-profile :opengl-core-profile :opengl-forward-compat t)
             (gl:viewport 0 0 win-w win-h)
             (glfw:swap-interval 1)
             (let* ((atlas (lexter/atlas:build-atlas fonts :tile-sets (tile-font-demo-atlas-sets sets)))
                    (grid (lexter/grid:make-display-grid :cols cols :rows rows :atlas atlas))
                    (store (lexter/swatches:make-swatch-store))
                    (table (lexter/swatches:swatch-store-display-table store))
                    (palette (bind-tile-font-demo sets table 1))
                    (renderer (lexter/renderer:make-renderer atlas win-w win-h :pixel-scale pixel-scale))
                    (overlays (lexter/overlays:make-overlay-list))
                    (drawn nil))
               (format t "~&~d tiles in the tile texture, ~d colors in the tile palette, ~
                          a window of ~dx~d~%"
                       (1- (length (lexter/atlas:atlas-tiles atlas)))
                       (lexter/surface::tile-palette-count palette) win-w win-h)
               (setf *tile-font-demo-keys* (list 0 nil))
               (glfw:set-key-callback 'tile-font-demo-keys)
               (loop :until (or (glfw:window-should-close-p) (and stop-flag (not (car stop-flag))))
                     :do (let ((time (glfw:get-time)))
                           (unless (equal drawn *tile-font-demo-keys*)
                             (setf drawn (copy-list *tile-font-demo-keys*))
                             (destructuring-bind (c r)
                                 (draw-tile-font-demo grid sets palette table
                                                      :selected (first drawn) :pressed (second drawn))
                               (lexter/overlays:clear-overlay-list overlays)
                               (lexter/overlays:add-cursor overlays grid c r :block))
                             (lexter/renderer:upload-palette renderer (lexter/surface:tile-palette-bytes palette)
                                                             (lexter/surface:tile-palette-generation palette)
                                                             1 palette))
                           (lexter/renderer:render-frame
                            renderer grid store :overlays overlays
                            :clocks (mapcar (lambda (rate) (floor (* time rate))) cycle-rates))
                           (glfw:swap-buffers)
                           (glfw:poll-events)))
               (lexter/renderer:destroy-renderer renderer))))
      (glfw:terminate))))

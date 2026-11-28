;;;; tests/test-cpu-renderer.lisp — The renderer on the CPU.
;;;;
;;;; Pure: grids, atlases, swatch stores, and palette stores in memory, drawn
;;;; into images with no GL (LEXTER-D111, LEXTER-0030). Each test writes
;;;; records whose pixels it can state, with the in-memory font's cells of 4
;;;; by 6 pixels and the generated glyphs: the full block at position 1, the
;;;; bar, its two left columns, at 3, and the underline cursor, its two
;;;; bottom rows, at 2.

(in-package #:lexter-tests)
(in-suite cpu-renderer)

(defvar *palettes* nil "The palette store WITH-CLEAN-CPU-RENDER makes.")
(defvar *swatch* 0 "A swatch of four distinct colours WITH-CLEAN-CPU-RENDER interns.")

(defmacro with-clean-cpu-render ((&key (cols 4) (rows 2)) &body body)
  "Run BODY with *ATLAS* bound to a fresh packed atlas, *GRID* to a display
grid of COLS by ROWS in it, *STORE* to a fresh swatch store, *SWATCH* to a
swatch of palette colours 1, 2, 3, and 4 in its display table, and
*PALETTES* to a palette store of two slots, slot 0 the default palette."
  `(let* ((*atlas* (make-test-atlas))
          (*grid* (lexter/grid:make-display-grid :cols ,cols :rows ,rows :atlas *atlas*))
          (*store* (lexter/swatches:make-swatch-store))
          (*swatch* (lexter/swatches:intern-swatch
                     (lexter/swatches:swatch-store-display-table *store*) 1 2 3 4))
          (*palettes* (lexter/cpu-renderer:make-palette-store :slots 2)))
     ,@body))

(defun render (&rest keys &key (width (* (lexter/grid:display-grid-cols *grid*) *test-cell-width*))
                               (height (* (lexter/grid:display-grid-rows *grid*) *test-cell-height*))
                               (image (lexter/cpu-renderer:make-image width height))
               &allow-other-keys)
  "Draw *GRID* into IMAGE, a fresh black one by default, with KEYS, and return
the image."
  (let ((keys (loop :for (k v) :on keys :by #'cddr
                    :unless (member k '(:width :height :image)) :append (list k v))))
    (apply #'lexter/cpu-renderer:render-grid image *grid* *atlas* *store* *palettes* keys)))

(defun pixel (image x y)
  "The colour of pixel X, Y of IMAGE, as a list of red, green, and blue."
  (list (aref image y x 0) (aref image y x 1) (aref image y x 2)))

(defun palette-colour (index &optional (palette (lexter/swatches:make-default-palette)))
  "Palette entry INDEX of PALETTE, the default one by default, as a list of red,
green, and blue."
  (subseq (multiple-value-list (lexter/manifests:read-palette-texel palette index)) 0 3))

(defun slot-colour (slot)
  "The colour slot SLOT of *SWATCH* draws, palette colours 1 to 4."
  (palette-colour (1+ slot)))

(defun cell-columns (image col row y)
  "The slot each pixel of row Y of the cell at COL, ROW of IMAGE draws, as a
list, or :OTHER for a colour no slot of *SWATCH* gives."
  (loop :for x :below *test-cell-width*
        :collect (let ((colour (pixel image (+ (* col *test-cell-width*) x)
                                      (+ (* row *test-cell-height*) y))))
                   (or (position colour (mapcar #'slot-colour '(0 1 2 3)) :test #'equal)
                       :other))))

(defun write-cell (col row glyphs &rest keys)
  "Write the cell at COL, ROW of *GRID* through the API's PUT-CELL in *SWATCH*."
  (apply #'lexter/surface:put-cell *grid* col row glyphs :swatch *swatch* keys))

(def-test a-record-of-zeros-draws-the-default-background ()
  "A record of zeros draws every pixel of its cell in slot 0 of swatch 0 in
palette slot 0, the default background, and an image is black where nothing
is drawn (LEXTER-D83, LEXTER-D194)."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (let* ((image (render :width 6))
           (background (palette-colour (lexter/swatches:store-swatch *store* 0))))
      (is (equal background (pixel image 0 0)))
      (is (equal background (pixel image 3 5)))
      (is (equal '(0 0 0) (pixel image 5 0))))))

(def-test a-glyph-is-drawn-in-its-ink-slot-over-the-background ()
  "A cell of one layer draws the pixels its glyph inks in the layer's ink
slot and the rest in its background slot, through its swatch and palette
slot (LEXTER-0016, Drawing a Pixel)."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (write-cell 0 0 '((:layer :glyph 3 :ink-slot 2)) :background-slot 1)
    (let ((image (render)))
      (dotimes (y *test-cell-height*)
        (is (equal '(2 2 1 1) (cell-columns image 0 0 y)))))))

(def-test each-mask-operation-cuts-its-layer ()
  "A mask cuts the layer before it by its operation: the intersection keeps
what both cover, the exclusion what one covers, the union adds the mask's
pixels, and the mask less the coverage keeps the mask's pixels the layer
leaves; a selector of 1 takes the glyph's uninked pixels (LEXTER-D84)."
  (with-clean-cpu-render (:cols 5 :rows 1)
    (write-cell 0 0 '((:layer :glyph 1 :ink-slot 1) (:mask :glyph 3 :operation :intersection)))
    (write-cell 1 0 '((:layer :glyph 1 :ink-slot 1) (:mask :glyph 3 :operation :exclusion)))
    (write-cell 2 0 '((:layer :glyph 2 :ink-slot 1) (:mask :glyph 3 :operation :union)))
    (write-cell 3 0 '((:layer :glyph 3 :ink-slot 1) (:mask :glyph 1 :operation :mask-less-coverage)))
    (write-cell 4 0 '((:layer :glyph 1 :ink-slot 1)
                      (:mask :glyph 3 :selector 1 :operation :intersection)))
    (let ((image (render)))
      (is (equal '(1 1 0 0) (cell-columns image 0 0 0)))
      (is (equal '(0 0 1 1) (cell-columns image 1 0 0)))
      (is (equal '(1 1 0 0) (cell-columns image 2 0 0)))
      (is (equal '(1 1 1 1) (cell-columns image 2 0 5)))
      (is (equal '(0 0 1 1) (cell-columns image 3 0 0)))
      (is (equal '(0 0 1 1) (cell-columns image 4 0 0))))))

(def-test a-mask-s-reach-cuts-as-many-layers-as-it-reaches ()
  "A mask reaching two layers cuts both, so outside it the background shows;
one reaching only the last layer leaves the layer beneath (LEXTER-D85)."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (write-cell 0 0 '((:layer :glyph 1 :ink-slot 2) (:layer :glyph 2 :ink-slot 1)
                      (:mask :glyph 3 :operation :intersection :reach 1)))
    (write-cell 1 0 '((:layer :glyph 1 :ink-slot 2) (:layer :glyph 2 :ink-slot 1)
                      (:mask :glyph 3 :operation :intersection)))
    (let ((image (render)))
      (is (equal '(2 2 0 0) (cell-columns image 0 0 0)))
      (is (equal '(1 1 0 0) (cell-columns image 0 0 5)))
      (is (equal '(2 2 2 2) (cell-columns image 1 0 0)))
      (is (equal '(1 1 2 2) (cell-columns image 1 0 5))))))

(def-test a-blinking-cell-hides-its-topmost-layer-in-the-off-phase ()
  "In the off phase of the blink, a blinking cell is drawn without its
topmost layer, the layers beneath and the background staying (LEXTER-D94)."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (write-cell 0 0 '((:layer :glyph 3 :ink-slot 2) (:layer :glyph 2 :ink-slot 1)) :blink t)
    (is (equal '(1 1 1 1) (cell-columns (render) 0 0 5)))
    (let ((off (render :blink-off t)))
      (is (equal '(2 2 0 0) (cell-columns off 0 0 5)))
      (is (equal '(2 2 0 0) (cell-columns off 0 0 0))))))

(def-test a-line-size-magnifies-the-glyphs-two-times ()
  "A cell with a line size reads its glyphs magnified two times across: the
left half of a double-width line draws the bar's two columns as four, and
the right half, the magnified half 1, draws the bar's columns beyond them,
none (LEXTER-D114)."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (let ((records (lexter/grid:display-grid-records *grid*)))
      (lexter/manifests:write-plain-record records 0 :glyph-count 1 :line-size 1 :swatch *swatch*
                                           :g0 (:glyph 3 :ink-slot 1))
      (lexter/manifests:write-plain-record records 1 :glyph-count 1 :line-size 1 :magnified-half 1
                                           :swatch *swatch* :g0 (:glyph 3 :ink-slot 1)))
    (let ((image (render)))
      (is (equal '(1 1 1 1) (cell-columns image 0 0 0)))
      (is (equal '(0 0 0 0) (cell-columns image 1 0 0))))))

(def-test a-cell-draws-in-its-palette-slot-or-slot-0-beyond-the-store ()
  "A cell's colours come from the palette store at its palette slot, and a
slot beyond the store draws in slot 0 (LEXTER-D92, LEXTER-D195)."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (let ((custom (lexter/swatches:make-default-palette))
          (records (lexter/grid:display-grid-records *grid*)))
      (lexter/manifests:write-palette-texel custom 1 10 20 30)
      (lexter/cpu-renderer:set-palette-store-slot *palettes* 1 custom)
      (dolist (col '(0 1))
        (write-cell col 0 '((:layer :glyph 1 :ink-slot 0)))
        (lexter/manifests:patch-record-common records col :palette-slot (if (= col 0) 1 5)))
      (let ((image (render)))
        (is (equal '(10 20 30) (pixel image 0 0)))
        (is (equal (slot-colour 0) (pixel image 4 0)))))))

(def-test a-format-not-drawn-takes-its-background-slot ()
  "A record of a format the renderer does not draw is drawn in its
background slot (LEXTER-D82)."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (let ((records (lexter/grid:display-grid-records *grid*)))
      (lexter/manifests:write-plain-record records 0 :glyph-count 1 :swatch *swatch*
                                           :background-slot 3 :g0 (:glyph 1 :ink-slot 1))
      (lexter/manifests:patch-record-common records 0 :format :tiles))
    (is (equal '(3 3 3 3) (cell-columns (render) 0 0 0)))))

(def-test a-wide-glyph-s-halves-draw-its-two-columns ()
  "The two halves of a double-width character draw its glyph's two columns,
the right half reading the wide glyph one cell along (LEXTER-D126,
LEXTER-D189)."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (lexter/surface:put-char *grid* 0 0 (code-char #x4E00) :swatch *swatch*)
    (let ((image (render))
          (position (glyph *atlas* #x4E00)))
      (multiple-value-bind (pixels stride) (lexter/atlas:glyph-pixels *atlas* position)
        (dotimes (y *test-cell-height*)
          (dotimes (x (* 2 *test-cell-width*))
            (is (equal (slot-colour (lexter/atlas:glyph-ink pixels stride 0 x y))
                       (pixel image x y))
                "pixel ~d,~d" x y)))))))

(def-test a-grid-is-drawn-at-its-origin-and-scale-clipped-to-the-image ()
  "A grid is drawn with its first cell at the origin it is given, each atlas
pixel a square of its scale, and what lies beyond the image is not drawn;
the rest of the image stays black (LEXTER-D190, LEXTER-D194)."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (write-cell 0 0 '((:layer :glyph 3 :ink-slot 1)))
    (let ((image (render :width 12 :height 10 :x 3 :y 2 :scale 2)))
      (is (equal '(0 0 0) (pixel image 2 2)))
      (is (equal (slot-colour 1) (pixel image 3 2)))
      (is (equal (slot-colour 1) (pixel image 6 9)))
      (is (equal (slot-colour 0) (pixel image 7 2)))
      (is (equal (slot-colour 0) (pixel image 10 9)))
      (is (equal '(0 0 0) (pixel image 3 0))))
    (finishes (render :width 4 :height 4 :x -3 :y -5 :scale 3))))

(def-test overlays-are-drawn-over-the-grid ()
  "An overlay list is drawn over the grid in list order: a block cursor's
copy with its slots exchanged, and a glyph cursor that draws no background,
so that the grid's pixels show beneath it (LEXTER-D93)."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (write-cell 0 0 '((:layer :glyph 3 :ink-slot 1)))
    (write-cell 1 0 '((:layer :glyph 3 :ink-slot 1)))
    (let ((overlays (lexter/overlays:make-overlay-list)))
      (lexter/overlays:add-block-cursor overlays *grid* 0 0)
      (lexter/overlays:add-glyph-cursor overlays *grid* 1 0 2 :swatch *swatch* :ink-slot 3)
      (let ((image (render :overlays overlays)))
        (is (equal '(0 0 1 1) (cell-columns image 0 0 0)))
        (is (equal '(1 1 0 0) (cell-columns image 1 0 0)))
        (is (equal '(3 3 3 3) (cell-columns image 1 0 5)))))))

(def-test spans-of-rows-redraw-those-rows-alone ()
  "Drawn by spans of rows into an image drawn before, a grid redraws the rows
of the spans and the overlays over them, and leaves the rest of the image as
it was (LEXTER-D190)."
  (with-clean-cpu-render (:cols 1 :rows 3)
    (let* ((image (render))
           (before (copy-seq (make-array (array-total-size image) :element-type '(unsigned-byte 8)
                                                                  :displaced-to image)))
           (row-0 (* *test-cell-height* 4 3)))
      (write-cell 0 0 '((:layer :glyph 1 :ink-slot 1)))
      (write-cell 0 2 '((:layer :glyph 1 :ink-slot 1)))
      (let ((overlays (lexter/overlays:make-overlay-list)))
        (lexter/overlays:add-block-cursor overlays *grid* 0 0)
        (lexter/overlays:add-block-cursor overlays *grid* 0 2)
        (render :image image :rows '((2 1)) :overlays overlays))
      (is (equalp (subseq before 0 row-0)
                  (subseq (make-array (array-total-size image) :element-type '(unsigned-byte 8)
                                                               :displaced-to image)
                          0 row-0)))
      (is (equal '(0 0 0 0) (cell-columns image 0 2 0))))))

;;; ------------------------------------------------------------
;;; Entries  (LEXTER-D190)
;;; ------------------------------------------------------------

(def-test entries-are-drawn-in-list-order ()
  "Entries are drawn in list order, so where two overlap the later is drawn
over the earlier (LEXTER-D190)."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (let ((other (lexter/grid:make-display-grid :cols 1 :rows 1 :atlas *atlas*)))
      (write-cell 0 0 '((:layer :glyph 1 :ink-slot 1)))
      (lexter/surface:put-cell other 0 0 '((:layer :glyph 1 :ink-slot 2)) :swatch *swatch*)
      (let ((image (lexter/cpu-renderer:render-entries
                    (list (lexter/cpu-renderer:make-entry *grid* *atlas*)
                          (lexter/cpu-renderer:make-entry other *atlas* :x 2))
                    *store* *palettes*)))
        (is (equal (list 6 6) (list (array-dimension image 1) (array-dimension image 0))))
        (is (equal (slot-colour 1) (pixel image 1 0)))
        (is (equal (slot-colour 2) (pixel image 2 0)))
        (is (equal (slot-colour 2) (pixel image 5 0)))))))

(def-test each-entry-has-its-own-atlas-origin-and-scale ()
  "Each entry is drawn with its own atlas, at its own origin and scale, so
that fonts of different cell sizes are drawn side by side in one image, as
the font selector will draw them; the image is made just large enough for
them, black where none is drawn (LEXTER-D189, LEXTER-D190)."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (let* ((large (make-test-atlas :fonts (list (make-test-font :cell-width 6 :cell-height 8))))
           (other (lexter/grid:make-display-grid :cols 1 :rows 1 :atlas large)))
      (write-cell 0 0 '((:layer :glyph 1 :ink-slot 1)))
      (lexter/surface:put-cell other 0 0 '((:layer :glyph 3 :ink-slot 1)) :swatch *swatch*)
      (let ((image (lexter/cpu-renderer:render-entries
                    (list (lexter/cpu-renderer:make-entry *grid* *atlas* :scale 2)
                          (lexter/cpu-renderer:make-entry other large :x 10 :y 1))
                    *store* *palettes*)))
        ;; The first: 4 by 6 pixels at scale 2; the second: 6 by 8 at 10, 1
        (is (equal (list 16 12) (list (array-dimension image 1) (array-dimension image 0))))
        (is (equal (slot-colour 1) (pixel image 7 11)))
        (is (equal '(0 0 0) (pixel image 8 0)))
        (is (equal (slot-colour 1) (pixel image 11 8)))
        (is (equal (slot-colour 0) (pixel image 12 8)))
        (is (equal '(0 0 0) (pixel image 10 0)))))))

(def-test an-entry-s-spans-redraw-its-rows-alone ()
  "An entry's spans redraw the rows they name into an image drawn before,
leaving the rest of it as it was (LEXTER-D190)."
  (with-clean-cpu-render (:cols 1 :rows 2)
    (let* ((entry (lexter/cpu-renderer:make-entry *grid* *atlas*))
           (image (lexter/cpu-renderer:render-entries (list entry) *store* *palettes*)))
      (write-cell 0 0 '((:layer :glyph 1 :ink-slot 1)))
      (write-cell 0 1 '((:layer :glyph 1 :ink-slot 1)))
      (setf (lexter/cpu-renderer:entry-rows entry) '((1 1)))
      (lexter/cpu-renderer:render-entries (list entry) *store* *palettes* :image image)
      (is (not (equal (slot-colour 1) (pixel image 0 0))))
      (is (equal (slot-colour 1) (pixel image 0 *test-cell-height*))))))

;;; ------------------------------------------------------------
;;; A compositor's frame without GL  (LEXTER-D111)
;;; ------------------------------------------------------------

(def-test a-terminal-without-a-window-is-drawn-on-the-cpu ()
  "A terminal without a window composes its screen and draws it with the CPU
renderer, in an image of its window's size: its text in its own palette slot,
a colour the host changed by OSC 4 included, and its cursor over it
(LEXTER-D111, LEXTER-D195)."
  (with-clean-windowless-terminal (:cols 3 :rows 1)
    (let ((handler (lexter/unix-term:unix-terminal-vt-handler *terminal*)))
      (lexter/vt-handler:process-output
       handler (octets (format nil "~c]4;1;rgb:00/ff/00~c" #\Esc (code-char 7)) (csi "31m") "A"))
      (let* ((image (lexter/unix-term:terminal-render-cpu *terminal*))
             (comp (lexter/unix-term:unix-terminal-compositor *terminal*))
             (atlas (lexter/panes:compositor-atlas comp))
             (position (glyph atlas #x41))
             (cursor-x *test-cell-width*))
        (is (equal (list (* 3 *test-cell-width*) *test-cell-height*)
                   (list (array-dimension image 1) (array-dimension image 0))))
        (multiple-value-bind (pixels stride offset) (lexter/atlas:glyph-pixels atlas position)
          (dotimes (y *test-cell-height*)
            (dotimes (x *test-cell-width*)
              (when (= 1 (lexter/atlas:glyph-ink pixels stride offset x y))
                (is (equal '(0 255 0) (pixel image x y)) "pixel ~d,~d of A" x y)))))
        ;; The cursor, a block over the empty cell after A, draws the
        ;; foreground there
        (is (not (equal (pixel image cursor-x 0) (pixel image (* 2 *test-cell-width*) 0))))))))

(def-test a-compositor-s-palette-store-holds-its-panes-palettes ()
  "The palette store a compositor's CPU frame reads holds the default palette
in slot 0 and each pane's palette in its slot, built from the panes when the
frame is drawn (LEXTER-D195)."
  (with-clean-windowless-terminal (:cols 3 :rows 1)
    (let* ((comp (lexter/unix-term:unix-terminal-compositor *terminal*))
           (pane (lexter/unix-term:unix-terminal-pane *terminal*))
           (slot (lexter/panes:vt-pane-drawn-palette-slot pane))
           (store (lexter/panes:compositor-palette-store comp))
           (palette (lexter/model:screen-palette (lexter/unix-term:terminal-screen *terminal*))))
      (is (plusp slot))
      (is (equalp (lexter/swatches:make-default-palette) (subseq store 0 1024)))
      (is (equalp palette (subseq store (* slot 1024) (* (1+ slot) 1024)))))))

(def-test a-compositor-s-palette-store-is-built-afresh-by-default ()
  "By default a compositor builds its palette store afresh for each frame
drawn on the CPU, so that nothing is kept between frames
(LEXTER-DRAFT-cpu-renderer-log-D3)."
  (with-clean-windowless-terminal (:cols 3 :rows 1)
    (let ((comp (lexter/unix-term:unix-terminal-compositor *terminal*)))
      (is (not (eq (lexter/panes:compositor-palette-store comp)
                   (lexter/panes:compositor-palette-store comp)))))))

(def-test a-cached-palette-store-copies-only-what-changed ()
  "Asked to cache, a compositor keeps one palette store from frame to frame,
copying a pane's palette into it only when the slot holds another owner's
palette or an older generation, as the GPU's uploads are decided; a frame
drawn with it is the frame drawn without (LEXTER-DRAFT-cpu-renderer-log-D3)."
  (with-clean-windowless-terminal (:cols 3 :rows 1)
    (let* ((comp (lexter/unix-term:unix-terminal-compositor *terminal*))
           (handler (lexter/unix-term:unix-terminal-vt-handler *terminal*))
           (slot (lexter/panes:vt-pane-drawn-palette-slot
                  (lexter/unix-term:unix-terminal-pane *terminal*)))
           (byte (+ (* slot 1024) 4)))
      (lexter/vt-handler:process-output handler (octets (csi "31m") "A"))
      (is (equalp (lexter/unix-term:terminal-render-cpu *terminal*)
                  (lexter/unix-term:terminal-render-cpu *terminal* :cache-palettes t)))
      (let ((store (lexter/panes:compositor-palette-store comp :cache t)))
        (is (eq store (lexter/panes:compositor-palette-store comp :cache t)))
        ;; An unchanged palette is not copied again: a byte written into the
        ;; kept store stays
        (setf (aref store byte) 7)
        (lexter/panes:compositor-palette-store comp :cache t)
        (is (= 7 (aref store byte)))
        ;; A palette the host changes is copied again
        (lexter/vt-handler:process-output
         handler (octets (format nil "~c]4;1;rgb:00/ff/00~c" #\Esc (code-char 7))))
        (lexter/panes:compositor-palette-store comp :cache t)
        (is (equal '(0 255 0) (coerce (subseq store byte (+ byte 3)) 'list)))))))

(def-test a-terminal-s-cpu-frame-may-be-drawn-into-an-image-it-is-given ()
  "Given an image of its window's size, a terminal's CPU frame is drawn into
that image, every pixel of it, and is the frame drawn into a fresh one, so
that a caller drawing frame after frame need allocate no image for each; an
image of another size is refused (LEXTER-D196)."
  (with-clean-windowless-terminal (:cols 3 :rows 1)
    (lexter/vt-handler:process-output (lexter/unix-term:unix-terminal-vt-handler *terminal*)
                                      (octets (csi "31m") "A"))
    (let ((fresh (lexter/unix-term:terminal-render-cpu *terminal*))
          (given (lexter/cpu-renderer:make-image (* 3 *test-cell-width*) *test-cell-height*)))
      (fill (make-array (array-total-size given) :element-type '(unsigned-byte 8)
                                                 :displaced-to given)
            200)
      (is (eq given (lexter/unix-term:terminal-render-cpu *terminal* :image given)))
      (is (equalp fresh given))
      (signals error (lexter/unix-term:terminal-render-cpu
                      *terminal* :image (lexter/cpu-renderer:make-image 1 1))))))

;;; ------------------------------------------------------------
;;; Speed  (LEXTER-D196)
;;; ------------------------------------------------------------

(defun bytes-per-frame (frames overlays image)
  "The bytes allocated, on average, by drawing *GRID* with OVERLAYS into IMAGE
FRAMES times."
  (render :image image :overlays overlays)
  (sb-ext:gc :full t)
  (let ((before (sb-ext:get-bytes-consed)))
    (dotimes (i frames)
      (render :image image :overlays overlays))
    (/ (- (sb-ext:get-bytes-consed) before) frames)))

(defun bench-scene (cols rows cursors)
  "Bytes per frame of drawing a grid of COLS by ROWS cells, each with a layer
and a mask, with CURSORS overlay instances over it, in a fresh WITH-CLEAN-CPU-
RENDER."
  (with-clean-cpu-render (:cols cols :rows rows)
    (dotimes (row rows)
      (dotimes (col cols)
        (write-cell col row '((:layer :glyph 3 :ink-slot 1)
                              (:mask :glyph 2 :operation :exclusion)))))
    (let ((overlays (lexter/overlays:make-overlay-list)))
      (dotimes (i cursors)
        (if (evenp i)
            (lexter/overlays:add-block-cursor overlays *grid* (mod i cols) (mod i rows))
            (lexter/overlays:add-glyph-cursor overlays *grid* (mod i cols) (mod i rows) 2
                                              :swatch *swatch* :ink-slot 3)))
      (bytes-per-frame 300 overlays (render)))))

(def-test drawing-allocates-nothing-for-each-cell-pixel-or-overlay ()
  "LEXTER-D196: the renderer's inner loops do not allocate. A grid of 100
cells under 20 overlay instances, each cell a layer and a mask, allocates no
more per frame than a grid of one cell under one, beyond what the region-wise
count of allocation can blur, so that nothing is allocated for each cell,
pixel, or overlay instance drawn."
  (let ((small (bench-scene 1 1 1))
        (large (bench-scene 20 5 20)))
    (is (< (- large small) 512) "~,1f bytes a frame for 100 cells and 20 overlays, ~
                                  ~,1f for 1 and 1" large small)))

;;; ------------------------------------------------------------
;;; The inline-colour format  (LEXTER-D82)
;;; ------------------------------------------------------------

(def-test an-inline-cell-is-drawn-in-its-own-colours ()
  "LEXTER-D82: a cell of the inline-colour format draws each pixel in the
colour its slot holds in the record, reading neither its swatch nor its
palette slot: the bar, the two left columns, in slot 1, and the rest in its
background slot."
  (with-clean-cpu-render (:cols 1 :rows 1)
    (lexter/grid:write-text-record *grid* 0 0 :glyph 3 :swatch *swatch* :palette-slot 1
                                   :colours (vector #x102030 #xF0C040 #x40E0A0 #x9030C0))
    (let ((image (render)))
      (dotimes (y *test-cell-height*)
        (is (equal '((240 192 64) (240 192 64) (16 32 48) (16 32 48))
                   (loop :for x :below *test-cell-width* :collect (pixel image x y))))))))

(def-test an-inline-cell-takes-the-slots-its-glyphs-choose ()
  "LEXTER-D82, LEXTER-D86: an inline-colour cell chooses its slots as a plain
cell does: reverse video's background slot 1 and ink slot 0 exchange its
colours, and a cell with no glyph is its background slot alone."
  (with-clean-cpu-render (:cols 2 :rows 1)
    (let ((colours (vector #x102030 #xF0C040 #x40E0A0 #x9030C0)))
      (lexter/grid:write-text-record *grid* 0 0 :glyph 3 :colours colours
                                     :background-slot 1 :ink-slot 0)
      (lexter/grid:write-text-record *grid* 1 0 :colours colours :background-slot 3))
    (let ((image (render)))
      (is (equal '(16 32 48) (pixel image 0 0)))
      (is (equal '(240 192 64) (pixel image 3 0)))
      (is (equal '(144 48 192) (pixel image 5 2))))))

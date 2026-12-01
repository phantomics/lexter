(in-package #:lexter/demo)

;;;; Demo entry point.
;;;;
;;;; Renders two scenes in a single GLFW window:
;;;;
;;;; Row 0  — simple path: "Hello from lexter!"  white-on-black
;;;; Row 1  — simple path: a sampling of glyph indices, colored
;;;; Row 3  — layered path demonstration (3-layer model: base + 2 overlays):
;;;;            layer 0: '#' in color slot 1 (dark-green) on slot 0 (black)
;;;;            layer 1: 'X' in color slot 2 (red) with :bg transparent
;;;;                     → red X pixels overlay the green #
;;;;
;;;; RUN-CJK-DEMO draws double-wide characters, RUN-FONT-DEMO several fonts
;;;; drawn on the CPU and shown by a presenter (LEXTER-D192), and
;;;; RUN-COLOR-DEMO 24-bit color, animated, drawn inline (LEXTER-D82).

;;; --------------------------------------------------------------------------
;;; Standard xterm 256-color palette
;;; --------------------------------------------------------------------------

;; The renderer gives palette slot 0 the default palette
;; (lexter/swatches:make-default-palette), in which the demo draws.

;;; --------------------------------------------------------------------------
;;; Grid population helpers
;;; --------------------------------------------------------------------------
;;;
;;; The demo writes the composed grid through the API (lexter/surface), by
;;; character, each at its glyph's natural width, so that wide glyphs are
;;; written as their two halves (LEXTER-D117, LEXTER-D126).

(defun demo-swatch (store s0 s1 s2 s3)
  "The global index of the swatch S0-S3 in the display table of STORE, into
   which the demo interns everything it draws, as chrome does
   (LEXTER-DRAFT-cell-model-revision-D24)."
  (intern-swatch (swatch-store-display-table store) s0 s1 s2 s3))

(defun setup-demo-grid (grid atlas store)
  "Populate GRID, whose glyphs come from ATLAS, with the demo scene, its
   swatches interned in STORE."
  (let ((cols (display-grid-cols grid))
        ;; White on black, and grey label text
        (white (demo-swatch store 0 15 0 0))
        (grey (demo-swatch store 0 7 0 0)))
    (fill-cells grid 0 0 cols (display-grid-rows grid))
    ;; Row 0: simple white-on-black text
    (put-string grid 1 0 "Hello from lexter!" :swatch white)
    ;; Row 1: color sampler, each letter A-Z on black in palette color i+1
    (loop :for i :from 0 :below (min 32 (- cols 1))
          :do (put-char grid (1+ i) 1 (code-char (+ 65 (mod i 26)))
                        :swatch (demo-swatch store 0 (1+ i) 0 0)))
    ;; Row 3: '#' in dark green over black, and 'X' in bright red over it
    ;; (slots: 0 black, 1 dark green, 2 bright red)
    (put-cell grid 1 3 '((:layer :char #\# :ink-slot 1)
                         (:layer :char #\X :ink-slot 2))
              :swatch (demo-swatch store 0 2 9 0))
    (put-string grid 2 3 "  <- layered: # + X overlay" :swatch grey)
    ;; Row 5: '@' in cyan, and 'A' in dark blue off its glyph's pixels, so that
    ;; the letter shows through it (slots: 0 black, 1 cyan, 2 dark blue)
    (put-cell grid 1 5 '((:layer :char #\@ :ink-slot 1)
                         (:layer :char #\A :selector 1 :ink-slot 2))
              :swatch (demo-swatch store 0 14 4 0))
    (put-string grid 2 5 "  <- layered: @ with A cut-out (:fg)" :swatch grey)
    ;; Row 7: the cursor glyphs
    (let ((green (demo-swatch store 0 10 0 0)))
      (put-glyph grid 1 7 (atlas-glyph-index atlas +cursor-block-glyph+) :swatch green)
      (put-glyph grid 2 7 (atlas-glyph-index atlas +cursor-underline-glyph+) :swatch green)
      (put-glyph grid 3 7 (atlas-glyph-index atlas +cursor-bar-glyph+) :swatch green)
      (put-string grid 4 7 "  <- cursor glyphs: block, underline, bar" :swatch grey))
    ;; Rows 9 and 10: text over a ruled line, as on notebook paper
    (loop :for text :in '("This is a notebook paper string display test."
                          "Another line of notebook paper.")
          :for row :from 9
          :do (loop :for char :across text
                    :for col :from 1
                    :do (put-cell grid col row `((:layer :char #\▂ :ink-slot 1)
                                                 (:layer :char ,char :ink-slot 2))
                                  :swatch (demo-swatch store 0 12 6 0))))
    ;; Row 12: text cut out of a row of bars of varying height
    (let ((text "Foreground transparency text demo.")
          (heights #(1 1 2 5 7 8 7 5 2 1))
          (bars "▁▂▃▄▅▆▇█"))
      (loop :for char :across text
            :for i :from 0
            :do (put-cell grid (+ 1 i) 12
                          `((:layer :char ,(char bars (1- (aref heights (mod i 10)))) :ink-slot 3)
                            (:layer :char ,char :selector 1 :ink-slot 2))
                          :swatch (demo-swatch store 1 12 0 24))))))

;;; --------------------------------------------------------------------------
;;; HiDPI / scaling helpers
;;; --------------------------------------------------------------------------

(defun detect-hidpi-scale ()
  "Detect a reasonable pixel scale based on primary monitor DPI.
   Returns 1 for standard displays, 2+ for HiDPI.
   Falls back to 1 if detection fails."
  ;; Try to use GLFW's content scale API (GLFW 3.3+)
  ;; Different cl-glfw3 versions may have different bindings
  (handler-case
      (let ((monitor (glfw:get-primary-monitor)))
        (when monitor
          ;; cl-glfw3's binding returns multiple values or a list
          ;; Try the multiple-value approach first
          (multiple-value-bind (xscale yscale)
              (glfw:get-monitor-content-scale monitor)
            (when (and xscale yscale)
              (return-from detect-hidpi-scale
                (max 1 (round (max xscale yscale))))))))
    (error () nil))
  ;; Fallback: return 1 (no scaling)
  1)

;;; --------------------------------------------------------------------------
;;; Entry point
;;; --------------------------------------------------------------------------

(defun run-demo (&key (font-path "../terminus-18n.pcf") (pixel-scale nil)
                      (stop-flag nil))
  "Open a GLFW window and render the demo. Press Escape or close to quit.
   PIXEL-SCALE: integer multiplier for nearest-neighbor scaling (1-16).
                If NIL, auto-detects based on monitor DPI.
   STOP-FLAG: a list whose CAR is checked each tick; NIL CAR terminates the loop."
  ;; Load font and determine window size
  (format t "~&Loading font ~a ...~%" font-path)
  (let* ((font     (load-pcf font-path))
         (cell-w   (bitmap-font-cell-width  font))
         (cell-h   (bitmap-font-cell-height font))
         (cols     50)
         (rows     20))
    (format t "~&Cell ~dx~d (native)~%" cell-w cell-h)
    ;; Initialize GLFW to detect HiDPI before creating window
    (glfw:initialize)
    (let* ((scale   (or pixel-scale (detect-hidpi-scale) 1))
           (win-w   (* cols cell-w scale))
           (win-h   (* rows cell-h scale)))
      (format t "~&Pixel scale: ~dx, window ~dx~d (~dx~d cells)~%"
              scale win-w win-h cols rows)
      (glfw:with-init-window
          (:title (format nil "lexter demo (~dx scale)" scale)
           :width win-w :height win-h
           :resizable nil
           :context-version-major 3
           :context-version-minor 3
           :opengl-profile :opengl-core-profile
           :opengl-forward-compat t)
        (gl:viewport 0 0 win-w win-h)
        ;; Build atlas, add cursor glyphs, then grid & renderer
        (let* ((atlas    (build-atlas (list font)))
               (_        (add-cursor-glyphs atlas))
               (grid     (make-display-grid :cols cols :rows rows :atlas atlas))
               (store    (make-swatch-store))
               ;; Draws in palette slot 0, the default palette
               (renderer (make-renderer atlas win-w win-h :pixel-scale scale)))
          (declare (ignore _))
          (setup-demo-grid grid atlas store)
          ;; Register key callback for Escape
          (glfw:def-key-callback quit-on-escape (window key scancode action mods)
            (declare (ignore scancode mods))
            (when (and (eq key :escape) (eq action :press))
              (glfw:set-window-should-close window t)))
          (glfw:set-key-callback 'quit-on-escape)
          ;; Main loop
          (loop :until (or (glfw:window-should-close-p)
                           (and stop-flag (not (car stop-flag))))
                :do (render-frame renderer grid store)
                    (glfw:swap-buffers)
                    (glfw:poll-events)
                    (sleep 0.1))
          (destroy-renderer renderer))))))

;;; --------------------------------------------------------------------------
;;; Color demo: 24-bit color drawn inline (LEXTER-D82)
;;; --------------------------------------------------------------------------
;;;
;;; Every color is a point on a sinusoid through RGB space: red, green, and
;;; blue each 127.5 + 127.5 sin(s + k 2pi/3), k = 0, 1, 2, which walks once
;;; round the color wheel as s goes round once. The scene is written through
;;; the API in four-slot colors, animated by the time it is given.

(defparameter *color-demo-size* '(64 22)
  "The color demo's grid, in columns and rows.")

(defparameter *color-demo-text*
  "Lexter draws every color the host sends, cell by cell. "
  "The text the color demo writes in its rainbow rows.")

(defun wave-color (s)
  "The color #xRRGGBB at S on the sinusoid through RGB space: red, green,
   and blue each 127.5 + 127.5 sin(S + k 2pi/3), for k = 0, 1, and 2."
  (flet ((c (k) (round (+ 127.5d0 (* 127.5d0 (sin (+ s (* k 2/3 pi))))))))
    (logior (ash (c 0) 16) (ash (c 1) 8) (c 2))))

(defun complement-color (color)
  "The color opposite COLOR, #xRRGGBB, each component 255 less it."
  (logxor color #xFFFFFF))

(defun %slots (background foreground)
  "The four slot colors of a cell of FOREGROUND text on BACKGROUND, as a
   swatch of text holds them: the background, the foreground twice, and
   black (LEXTER-D82)."
  (vector background foreground foreground 0))

(defun %plasma (x y time)
  "The plasma's value at pixel X, Y at TIME seconds: a sum of four sines,
   two of them along the axes, one along a diagonal, and one round a centre."
  (+ (sin (+ (/ x 6d0) time))
     (sin (- (/ y 4d0) (* 0.8d0 time)))
     (sin (+ (/ (+ x y) 8d0) (* 0.6d0 time)))
     (sin (- (/ (sqrt (+ (expt (- x 32) 2) (expt (- y 8) 2))) 5d0) time))))

(defun draw-color-demo (grid store time)
  "Write the color demo's scene into GRID, at TIME seconds, through the API
   (LEXTER-D82): rainbow text on black; text on a rainbow, in the
   complementary color; a plasma of upper half blocks, each cell two pixels,
   its foreground the upper and its background the lower; and one gradient
   twice, in the nearest of the 256 palette colors, by swatches interned in
   STORE, and in 24-bit color."
  (let* ((cols (display-grid-cols grid))
         (black #x000000)
         (label (%slots black #xA0A0A0))
         (text *color-demo-text*))
    (flet ((label (row string)
             (fill-cells grid 0 row cols 1 :colors (%slots black black))
             (put-string grid 1 row string :colors label)))
      (fill-cells grid 0 0 cols 1 :colors (%slots black black))
      (put-string grid 1 0 "Lexter: 24-bit color, drawn inline" :colors (%slots black #xFFFFFF))
      ;; Rainbow text on black
      (label 2 "Rainbow text:")
      (dotimes (x cols)
        (put-char grid x 3 (char text (mod x (length text)))
                  :colors (%slots black (wave-color (- (* 0.12d0 x) (* 2 time))))))
      ;; Text on a rainbow, in the complementary color
      (label 5 "Text on a rainbow, in the complementary color:")
      (dotimes (x cols)
        (let ((background (wave-color (+ (* 0.08d0 x) (* 1.3d0 time)))))
          (put-char grid x 6 (char text (mod (+ x 17) (length text)))
                    :colors (%slots background (complement-color background)))))
      ;; The plasma, two pixels a cell
      (label 8 "A plasma, two pixels to a cell in upper half blocks:")
      (dotimes (row 8)
        (dotimes (x cols)
          (let ((top (wave-color (+ (* 1.2d0 (%plasma x (* 2 row) time)) (* 0.5d0 time))))
                (bottom (wave-color (+ (* 1.2d0 (%plasma x (1+ (* 2 row)) time)) (* 0.5d0 time)))))
            (put-char grid x (+ 9 row) (code-char #x2580) :colors (%slots bottom top)))))
      ;; One gradient, in the palette's colors and in 24-bit color
      (label 18 "One gradient in the nearest of 256 palette colors:")
      (label 20 "And in 24-bit color, inline:")
      (dotimes (x cols)
        (let ((color (wave-color (+ (/ (* 2 pi x) cols) (* 0.4d0 time)))))
          (fill-cells grid x 19 1 1
                      :swatch (let ((index (lexter/model:rgb-to-256 (ldb (byte 8 16) color)
                                                                    (ldb (byte 8 8) color)
                                                                    (ldb (byte 8 0) color))))
                                (demo-swatch store index index index 0)))
          (fill-cells grid x 21 1 1 :colors (%slots color color)))))
    grid))

(defun run-color-demo (&key (font-path "../terminus-18n.pcf") (pixel-scale nil)
                            (stop-flag nil))
  "Open a GLFW window and draw the color demo, animated, a frame for each of
   the display's refreshes. Press Escape or close the window to quit.
   PIXEL-SCALE: integer multiplier for nearest-neighbour scaling, or NIL to
   detect it from the monitor. STOP-FLAG: a list whose CAR is checked each
   frame; a NIL CAR ends the demo."
  (format t "~&Loading font ~a ...~%" font-path)
  (let* ((font (load-pcf font-path))
         (cols (first *color-demo-size*))
         (rows (second *color-demo-size*)))
    (glfw:initialize)
    (let* ((scale (or pixel-scale (detect-hidpi-scale) 1))
           (win-w (* cols (bitmap-font-cell-width font) scale))
           (win-h (* rows (bitmap-font-cell-height font) scale)))
      (glfw:with-init-window
          (:title "lexter color demo"
           :width win-w :height win-h
           :resizable nil
           :context-version-major 3
           :context-version-minor 3
           :opengl-profile :opengl-core-profile
           :opengl-forward-compat t)
        (gl:viewport 0 0 win-w win-h)
        ;; A frame for each refresh
        (glfw:swap-interval 1)
        (let* ((atlas (build-atlas (list font)))
               (grid (make-display-grid :cols cols :rows rows :atlas atlas))
               (store (make-swatch-store))
               (renderer (make-renderer atlas win-w win-h :pixel-scale scale)))
          (glfw:def-key-callback quit-color-demo-on-escape (window key scancode action mods)
            (declare (ignore scancode mods))
            (when (and (eq key :escape) (eq action :press))
              (glfw:set-window-should-close window t)))
          (glfw:set-key-callback 'quit-color-demo-on-escape)
          (loop :until (or (glfw:window-should-close-p)
                           (and stop-flag (not (car stop-flag))))
                :do (draw-color-demo grid store (glfw:get-time))
                    (render-frame renderer grid store)
                    (glfw:swap-buffers)
                    (glfw:poll-events))
          (destroy-renderer renderer))))))

;;; --------------------------------------------------------------------------
;;; CJK demo: double-wide character rendering with zpix.bdf
;;; --------------------------------------------------------------------------

(defun run-cjk-demo (&key (font-path "../zpix.bdf") (pixel-scale nil)
                          (stop-flag nil))
  "Demo for double-wide CJK character rendering using zpix.bdf.
   Press Escape or close window to quit.
   STOP-FLAG: a list whose CAR is checked each tick; NIL CAR terminates the loop."
  (format t "~&Loading BDF font ~a ...~%" font-path)
  (let* ((font     (lexter/pcf:load-bdf font-path :cell-width 7 :cell-height 12))
         (cell-w   (bitmap-font-cell-width  font))
         (cell-h   (bitmap-font-cell-height font))
         (cols     60)
         (rows     12))
    (format t "~&Cell ~dx~d, ~d glyphs (~d wide)~%" cell-w cell-h
            (bitmap-font-glyph-count font)
            (if (bitmap-font-wide-glyphs font)
                (hash-table-count (bitmap-font-wide-glyphs font))
                0))
    (glfw:initialize)
    (let* ((scale   (or pixel-scale 2))
           (win-w   (* cols cell-w scale))
           (win-h   (* rows cell-h scale)))
      (format t "~&Pixel scale: ~dx, window ~dx~d (~dx~d cells)~%"
              scale win-w win-h cols rows)
      (glfw:with-init-window
          (:title "lexter CJK demo"
           :width win-w :height win-h
           :resizable nil
           :context-version-major 3
           :context-version-minor 3
           :opengl-profile :opengl-core-profile
           :opengl-forward-compat t)
        (gl:viewport 0 0 win-w win-h)
        (let* ((atlas    (build-atlas (list font)))
               (_        (add-cursor-glyphs atlas))
               (grid     (make-display-grid :cols cols :rows rows :atlas atlas))
               (store    (make-swatch-store))
               ;; Draws in palette slot 0, the default palette
               (renderer (make-renderer atlas win-w win-h :pixel-scale scale))
               (white    (demo-swatch store 0 15 0 0))
               (yellow   (demo-swatch store 0 11 0 0))
               (cyan     (demo-swatch store 0 14 0 0))
               (green    (demo-swatch store 0 10 0 0)))
          (declare (ignore _))
          ;; Row 0: ASCII text (narrow)
          (put-string grid 1 0 "Hello from lexter!" :swatch white)
          ;; Row 2: CJK text (wide characters)
          (put-string grid 1 2 "新たなる世界" :swatch yellow)
          ;; Row 4: mixed narrow + wide
          (put-string grid 1 4 "CJK: 新たなる世界 (new world)" :swatch cyan)
          ;; Row 6: more CJK
          (put-string grid 1 6 "漢字テスト" :swatch green)
          ;; Row 8: ASCII for comparison
          (put-string grid 1 8 "ABCDEFGHIJKLMNOPQRSTUVWXYZ" :swatch white)
          ;; Key callback
          (glfw:def-key-callback quit-on-escape (window key scancode action mods)
            (declare (ignore scancode mods))
            (when (and (eq key :escape) (eq action :press))
              (glfw:set-window-should-close window t)))
          (glfw:set-key-callback 'quit-on-escape)
          ;; Main loop
          (loop :until (or (glfw:window-should-close-p)
                           (and stop-flag (not (car stop-flag))))
                :do (render-frame renderer grid store)
                    (glfw:swap-buffers)
                    (glfw:poll-events)
                    (sleep 0.1))
          (destroy-renderer renderer))))))

;;; --------------------------------------------------------------------------
;;; Fonts drawn on the CPU (LEXTER-D192)
;;; --------------------------------------------------------------------------
;;;
;;; The font selector's path (LEXTER-0030): several fonts, each packed into an
;;; atlas of its own with no GL (LEXTER-D189), a sample of each written
;;; through the API into a grid in its atlas, and beside it a label in the
;;; main font, drawn by the CPU renderer as entries of one image, each at its
;;; own origin and pixel scale (LEXTER-D190). A presenter uploads the image as
;;; a texture and blits it to the window. The list of fonts scrolls beneath a
;;; title bar and above a footer, which are drawn after it, so that a row
;;; scrolled under either is covered by it, with no clip of its own
;;; (LEXTER-O92).

(defparameter *sample-lines*
  '("The quick brown fox jumps over the lazy dog."
    "0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
    "┌─┬─┐ ░▒▓█ ▁▂▃▄▅▆▇ àéîõü ß ñ € £ ¥"
    "新たなる世界 漢字 ΑΒΓ АБВ")
  "The lines of each font's sample.")

(defparameter *sample-inks* '(15 7 14 11)
  "The palette color each line of a sample is drawn in.")

(defparameter *sample-cols* 46 "The columns of a sample's grid.")

(defparameter *label-cols* 24 "The columns of a label's grid, in the main font.")

(defparameter *enlarge-below* 14
  "A font whose cells are fewer pixels tall than this is drawn at scale 2.")

(defstruct (font-row (:constructor %make-font-row))
  "One font of a font list: its name, its atlas, the scale it is drawn at,
   the grids of its label, in the main font, and of its sample, in its own,
   and its top and height in the list's pixels."
  name atlas scale label sample (top 0) (height 0))

(defstruct (font-list (:constructor %make-font-list))
  "Fonts shown as rows of a list that scrolls beneath a title bar and above a
   footer, each a grid of one row in the main font, drawn by the CPU renderer
   into an image of WIDTH by HEIGHT. The list's rows lie between the image
   rows LIST-TOP and LIST-BOTTOM, and CONTENT-HEIGHT is the height of them
   all."
  main-atlas store palettes rows title footer footer-swatch
  (width 0) (height 0) (list-top 0) (list-bottom 0) (content-height 0)
  (label-x 0) (sample-x 0))

(defun %row-gap (list)
  (floor (atlas-cell-height (font-list-main-atlas list)) 2))

(defun make-font-list (main-font fonts &key (height 600) (atlas-cols 256))
  "A font list of FONTS, each a list of a name and a BITMAP-FONT, or a list of
   them for a chain (LEXTER-DRAFT-multi-scale-fonts-D1), labelled in
   MAIN-FONT, for an image HEIGHT pixels tall and as wide as its widest row.
   Each font is packed into an atlas of its own, with ATLAS-COLS columns, and
   drawn at scale 2 when its cells are fewer than *ENLARGE-BELOW* pixels
   tall. Needs no GL."
  (let* ((store (make-swatch-store))
         (main-atlas (pack-atlas (list main-font) :cols atlas-cols))
         (mw (atlas-cell-width main-atlas))
         (mh (atlas-cell-height main-atlas))
         (gap (floor mh 2))
         (name-swatch (demo-swatch store 0 15 0 0))
         (detail-swatch (demo-swatch store 0 7 0 0))
         (line-swatches (mapcar (lambda (ink) (demo-swatch store 0 ink 0 0)) *sample-inks*))
         (label-x mw)
         (sample-x (+ label-x (* (1+ *label-cols*) mw)))
         (top 0)
         (rows (loop :for (name font) :in fonts
                     :collect
                     (let* ((atlas (pack-atlas (if (listp font) font (list font))
                                               :cols atlas-cols))
                            (cw (atlas-cell-width atlas))
                            (ch (atlas-cell-height atlas))
                            (scale (if (< ch *enlarge-below*) 2 1))
                            (label (make-display-grid :cols *label-cols* :rows 2 :atlas main-atlas))
                            (sample (make-display-grid :cols *sample-cols*
                                                       :rows (length *sample-lines*)
                                                       :atlas atlas))
                            (row-height (max (* 2 mh) (* (length *sample-lines*) ch scale))))
                       (put-string label 0 0 name :swatch name-swatch)
                       (put-string label 0 1 (format nil "~dx~d, scale ~d" cw ch scale)
                                   :swatch detail-swatch)
                       (loop :for line :in *sample-lines*
                             :for swatch :in line-swatches
                             :for r :from 0
                             :do (put-string sample 0 r line :swatch swatch))
                       (prog1 (%make-font-row :name name :atlas atlas :scale scale
                                              :label label :sample sample
                                              :top top :height row-height)
                         (incf top (+ row-height gap))))))
         (width (+ sample-x mw
                   (reduce #'max rows :initial-value 0
                                      :key (lambda (row)
                                             (* *sample-cols*
                                                (atlas-cell-width (font-row-atlas row))
                                                (font-row-scale row))))))
         (bar-cols (ceiling width mw))
         (title (make-display-grid :cols bar-cols :rows 1 :atlas main-atlas))
         (footer (make-display-grid :cols bar-cols :rows 1 :atlas main-atlas))
         (title-swatch (demo-swatch store 4 15 0 0)))
    (fill-cells title 0 0 bar-cols 1 :swatch title-swatch)
    (put-string title 1 0 "Fonts drawn on the CPU    Up, Down, PgUp, PgDn, Home, End, wheel: scroll    Esc: quit"
                :swatch title-swatch)
    (%make-font-list :main-atlas main-atlas :store store
                     :palettes (lexter/cpu-renderer:make-palette-store)
                     :rows rows :title title :footer footer
                     :footer-swatch (demo-swatch store 8 0 0 0)
                     :width width :height height
                     :list-top mh :list-bottom (- height mh)
                     :content-height (+ top gap)
                     :label-x label-x :sample-x sample-x)))

(defun font-list-max-scroll (list)
  "The furthest LIST scrolls, in pixels: its rows' height beyond its area."
  (max 0 (- (font-list-content-height list)
            (- (font-list-list-bottom list) (font-list-list-top list)))))

(defun font-list-scrolled (list scroll request)
  "The scroll of LIST, from SCROLL, after REQUEST: (:LINES N) scrolls by N
   lines of the main font, (:PAGES N) by N of the list's area less a line,
   :HOME to the top, and :END to the bottom; within 0 and the furthest."
  (let ((line (atlas-cell-height (font-list-main-atlas list)))
        (page (- (font-list-list-bottom list) (font-list-list-top list)
                 (atlas-cell-height (font-list-main-atlas list)))))
    (max 0 (min (font-list-max-scroll list)
                (cond ((eq request :home) 0)
                      ((eq request :end) (font-list-max-scroll list))
                      ((eq (first request) :lines) (+ scroll (* line (second request))))
                      ((eq (first request) :pages) (+ scroll (* page (second request))))
                      (t scroll))))))

(defun font-list-entries (list scroll)
  "The entries that draw LIST scrolled by SCROLL pixels (LEXTER-D190): for
   each row in view, wholly or in part, its label and its sample, and then
   the title bar and the footer, drawn over any row scrolled beneath them,
   so that no row needs a clip of its own (LEXTER-O92). The footer is
   rewritten to say which rows are in view."
  (let* ((main (font-list-main-atlas list))
         (top (font-list-list-top list))
         (bottom (font-list-list-bottom list))
         (rows (font-list-rows list))
         (first nil) (last nil)
         (entries '()))
    (loop :for row :in rows
          :for i :from 1
          :for y := (- (+ top (%row-gap list) (font-row-top row)) scroll)
          :when (and (< y bottom) (> (+ y (font-row-height row)) top))
            :do (setf first (or first i) last i)
                (push (lexter/cpu-renderer:make-entry (font-row-label row) main
                                                      :x (font-list-label-x list) :y y)
                      entries)
                (push (lexter/cpu-renderer:make-entry (font-row-sample row) (font-row-atlas row)
                                                      :x (font-list-sample-x list) :y y
                                                      :scale (font-row-scale row))
                      entries))
    (let ((footer (font-list-footer list))
          (swatch (font-list-footer-swatch list)))
      (fill-cells footer 0 0 (display-grid-cols footer) 1 :swatch swatch)
      (put-string footer 1 0 (if first
                                 (format nil "Fonts ~d to ~d of ~d, scrolled ~d of ~d pixels"
                                         first last (length rows) scroll
                                         (font-list-max-scroll list))
                                 (format nil "No fonts in view, of ~d" (length rows)))
                  :swatch swatch))
    (append (nreverse entries)
            (list (lexter/cpu-renderer:make-entry (font-list-title list) main)
                  (lexter/cpu-renderer:make-entry (font-list-footer list) main
                                                  :y (font-list-list-bottom list))))))

(defun render-font-list (list scroll &optional image)
  "Draw LIST scrolled by SCROLL pixels with the CPU renderer into IMAGE, made
   black first, or into a fresh image of LIST's size, and return the image
   (LEXTER-D194)."
  (let ((image (or image (lexter/cpu-renderer:make-image (font-list-width list)
                                                         (font-list-height list)))))
    (fill (sb-ext:array-storage-vector image) 0)
    (lexter/cpu-renderer:render-entries (font-list-entries list scroll)
                                        (font-list-store list) (font-list-palettes list)
                                        :image image)))

;;; The presenter
;;; --------------------------------------------------------------------------
;;;
;;; An image reaches the window as a texture attached to a framebuffer, which
;;; is blitted to the window's, nearest-neighbour, with its rows reversed, as
;;; the image's row 0 is its top and GL's is its bottom. It draws nothing of
;;; its own, so that it does not become a second renderer (LEXTER-0030).

(defstruct (presenter (:constructor %make-presenter))
  "A texture of WIDTH by HEIGHT pixels and the framebuffer it is attached to."
  texture framebuffer (width 0) (height 0))

(defun make-presenter (width height)
  "A presenter for images of WIDTH by HEIGHT pixels. Needs a current GL
   context."
  (let ((texture (first (gl:gen-textures 1)))
        (framebuffer (first (gl:gen-framebuffers 1))))
    (gl:bind-texture :texture-2d texture)
    (gl:tex-parameter :texture-2d :texture-min-filter :nearest)
    (gl:tex-parameter :texture-2d :texture-mag-filter :nearest)
    (gl:tex-image-2d :texture-2d 0 :rgba8 width height 0 :rgb :unsigned-byte
                     (cffi:null-pointer))
    (gl:bind-texture :texture-2d 0)
    (gl:bind-framebuffer :framebuffer framebuffer)
    (gl:framebuffer-texture-2d :framebuffer :color-attachment0 :texture-2d texture 0)
    (let ((status (gl:check-framebuffer-status :framebuffer)))
      (gl:bind-framebuffer :framebuffer 0)
      (unless (member status '(:framebuffer-complete :framebuffer-complete-oes))
        (error "The presenter's framebuffer is incomplete: ~a" status)))
    (%make-presenter :texture texture :framebuffer framebuffer :width width :height height)))

(defun presenter-upload (presenter image)
  "Copy IMAGE, of PRESENTER's size, into its texture. Needs its GL context."
  (let ((width (presenter-width presenter))
        (height (presenter-height presenter)))
    (unless (equal (array-dimensions image) (list height width 3))
      (error "An image of ~d by ~d pixels, for a presenter of ~d by ~d."
             (array-dimension image 1) (array-dimension image 0) width height))
    (gl:bind-texture :texture-2d (presenter-texture presenter))
    (gl:pixel-store :unpack-alignment 1)
    (cffi:with-pointer-to-vector-data (pixels (sb-ext:array-storage-vector image))
      (gl:tex-sub-image-2d :texture-2d 0 0 0 width height :rgb :unsigned-byte pixels))
    (gl:bind-texture :texture-2d 0)))

(defun present (presenter target-height &key (framebuffer 0) (scale 1))
  "Show PRESENTER's image at the top left of FRAMEBUFFER, by default the
   window's, TARGET-HEIGHT pixels tall, each of the image's pixels SCALE
   pixels square, and the rest of it black. Needs its GL context."
  (gl:bind-framebuffer :draw-framebuffer framebuffer)
  (gl:clear-color 0 0 0 1)
  (gl:clear :color-buffer-bit)
  (gl:bind-framebuffer :read-framebuffer (presenter-framebuffer presenter))
  (%gl:blit-framebuffer 0 0 (presenter-width presenter) (presenter-height presenter)
                        0 target-height
                        (* scale (presenter-width presenter))
                        (- target-height (* scale (presenter-height presenter)))
                        :color-buffer-bit :nearest)
  (gl:bind-framebuffer :framebuffer 0))

(defun destroy-presenter (presenter)
  "Free PRESENTER's texture and framebuffer. Needs its GL context."
  (gl:delete-framebuffers (list (presenter-framebuffer presenter)))
  (gl:delete-textures (list (presenter-texture presenter))))

;;; The window
;;; --------------------------------------------------------------------------

(defun %font-path (directory name)
  "The namestring of the font file NAME in DIRECTORY, a directory's pathname
   or namestring, with or without its final slash."
  (namestring (merge-pathnames name (uiop:ensure-directory-pathname directory))))

(defun get-demo-fonts (&key (main-path (asdf:system-relative-pathname :lexter "../")))
  "The fonts RUN-FONT-DEMO shows by default, in the directory MAIN-PATH, by
   default the one that holds the repository: a name, a path, or a list of
   paths for a chain of fonts, whose fonts of smaller cells are enlarged to
   the first's (LEXTER-DRAFT-multi-scale-fonts-D1), and the keys to load it
   with: the cell size to load a BDF font at, when its bounding box is not its
   cell, or :VGA-9 for a raw DOS font shown 9 pixels wide."
  (flet ((font (name file &rest keys)
           (list* name (if (listp file)
                           (mapcar (lambda (f) (%font-path main-path f)) file)
                           (%font-path main-path file))
                  keys)))
    (list (font "Terminus 18" "terminus-18n.pcf")
          (font "Terminus 18 bold" "terminus-18b.pcf")
          (font "Unifont 17" "unifont-17.0.04.pcf.gz")
          (font "Terminus 32 + Unifont 2x"
                '("terminus-font-4.49.1/ter-u32n.bdf" "unifont-17.0.04.pcf.gz"))
          (font "Misc Fixed 10x20" "10x20.pcf")
          (font "Cozette" "cozette.pcf")
          (font "Dina 10 bold" "dina-10-bold.pcf")
          (font "Haxor Narrow 15" "haxor-narrow-15.pcf")
          (font "Toshiba Satellite 8x14" "oldschool_toshibasat8x14-13.pcf")
          (font "IGS VGA 8x16, DOS" "dosfonts/IGSVGA8.F16")
          (font "Sperry HI 9x16, DOS" "dosfonts/SPERRYHI.F16" :vga-9 t)
          (font "Toshiba Sat. 8x8, DOS" "dosfonts/TOSH-SAT.F08")
          (font "Cherry 13 bold" "cherry-13-bold.bdf")
          (font "zpix" "zpix.bdf" :cell-width 7 :cell-height 12))))

(defun %load-font (path &rest keys)
  (apply #'lexter/pcf:load-font path keys))

(defvar *font-demo-requests* '()
  "The scrolls asked for since the font demo last drew, latest first, as
   FONT-LIST-SCROLLED takes them.")

(glfw:def-key-callback font-demo-key (window key scancode action mods)
  (declare (ignore scancode mods))
  (when (member action '(:press :repeat))
    (let ((request (case key
                     (:up '(:lines -1)) (:down '(:lines 1))
                     (:page-up '(:pages -1)) (:page-down '(:pages 1))
                     (:home :home) (:end :end))))
      (cond ((eq key :escape) (glfw:set-window-should-close window t))
            (request (push request *font-demo-requests*))))))

(glfw:def-scroll-callback font-demo-scroll (window x y)
  (declare (ignore window x))
  (push (list :lines (* -3 (round y))) *font-demo-requests*))

(defun run-font-demo (&key (main-path (asdf:system-relative-pathname :lexter "../"))
                           ;; fonts are sought just outside the repo's directory by default
                        (height 600)
                        (main-font (%font-path main-path "terminus-18n.pcf"))
                        (fonts (get-demo-fonts :main-path main-path))
                        pixel-scale stop-flag)
  "Open a window showing FONTS, each a list of a name, a path or a list of
   paths for a chain, and the keys to load it with, as a list of samples
   labelled in MAIN-FONT, drawn on the
   CPU into an image HEIGHT pixels tall and shown by the presenter, each of
   its pixels PIXEL-SCALE pixels square, by default as the monitor's DPI
   suggests (LEXTER-D192). A font that will not load is passed over. The
   list scrolls with the arrow, page, Home, and End keys and the mouse
   wheel; Escape or closing the window quits. STOP-FLAG: a list whose CAR is
   checked each tick; NIL CAR ends the loop."
  (let* ((main (%load-font main-font))
         (loaded (loop :for (name path . keys) :in fonts
                       :for font := (handler-case
                                        (if (listp path)
                                            (mapcar (lambda (p)
                                                      (format t "~&Loading ~a ...~%" p)
                                                      (%load-font p))
                                                    path)
                                            (progn (format t "~&Loading ~a ...~%" path)
                                                   (apply #'%load-font path keys)))
                                      (error (e) (format t "~&Passing over ~a: ~a~%" path e) nil))
                       :when font :collect (list name font)))
         (list (make-font-list main loaded :height height))
         (width (font-list-width list))
         (*font-demo-requests* '()))
    (sb-int:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
      (glfw:initialize)
      (let ((scale (or pixel-scale (detect-hidpi-scale) 1)))
        (format t "~&~d fonts in an image of ~dx~d, shown at scale ~d~%"
                (length loaded) width height scale)
        (glfw:with-init-window (:title "lexter: fonts drawn on the CPU"
                                :width (* scale width) :height (* scale height)
                                :resizable nil
                                :context-version-major 3 :context-version-minor 3
                                :opengl-profile :opengl-core-profile
                                :opengl-forward-compat t)
          (glfw:set-key-callback 'font-demo-key)
          (glfw:set-scroll-callback 'font-demo-scroll)
          (let ((presenter (make-presenter width height))
                (image (lexter/cpu-renderer:make-image width height))
                (scroll 0)
                (drawn nil))
            (unwind-protect
                 (loop :until (or (glfw:window-should-close-p)
                                  (and stop-flag (not (car stop-flag))))
                       :do (when *font-demo-requests*
                             (let ((next (reduce (lambda (s request)
                                                   (font-list-scrolled list s request))
                                                 (reverse *font-demo-requests*)
                                                 :initial-value scroll)))
                               (setf *font-demo-requests* '())
                               (unless (= next scroll)
                                 (setf scroll next drawn nil))))
                           (unless drawn
                             (render-font-list list scroll image)
                             (presenter-upload presenter image)
                             (setf drawn t))
                           (present presenter (second (glfw:get-framebuffer-size)) :scale scale)
                           (glfw:swap-buffers)
                           (glfw:poll-events)
                           (sleep 0.016))
              (destroy-presenter presenter))))))))

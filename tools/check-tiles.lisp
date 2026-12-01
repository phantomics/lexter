;;;; Check the tile demo's scene on both renderers (LEXTER-DRAFT-glyph-tiles-D7)
;;;;
;;;; Draws the scene of RUN-TILE-DEMO, the map sample_fantasy of Kenney's
;;;; 1-Bit Pack, with a block cursor over a tile, drawn as the outlined block,
;;;; and one over text, in each font chain of *CHAINS*: on the GPU, in a
;;;; hidden window, read back from the offscreen target, and with the CPU
;;;; renderer. The two images must be equal. The pack is sought at
;;;; ../../fonts/Kenney1Bit/ from the repository, and the fonts beside it, as
;;;; the demos seek them.
;;;;
;;;;   sbcl --load tools/check-tiles.lisp

(ql:quickload '(:lexter/tile-sheets :lexter/test) :silent t)

(defpackage #:lexter-check-tiles
  (:use #:cl))

(in-package #:lexter-check-tiles)

(defparameter *chains*
  '(("../unifont-17.0.04.pcf.gz")
    ("../terminus-font-4.49.1/ter-u32n.bdf" "../unifont-17.0.04.pcf.gz"))
  "The font chains the scene is drawn in, each a list of font paths.")

(defparameter *pack* (asdf:system-relative-pathname :lexter "../../fonts/Kenney1Bit/"))

(defun load-font (path)
  (if (search ".bdf" path :test #'char-equal)
      (lexter/pcf:load-bdf path)
      (lexter/pcf:load-pcf path)))

(defun scene (fonts)
  "The tile demo's scene in FONTS: its atlas, packed with 256 columns, its
   grid, and its overlays, a cursor over a tile and one over text."
  (multiple-value-bind (mw mh ids)
      (lexter/tile-sheets:read-tile-map (merge-pathnames "Tilemap/sample_fantasy.tmx" *pack*))
    (multiple-value-bind (sheet colors)
        (lexter/tile-sheets:read-tile-sheet
         (namestring (merge-pathnames "Tilemap/tileset_legacy.png" *pack*)) :spacing 1)
      (multiple-value-bind (set index) (lexter/tile-sheets:map-tile-set sheet colors ids 16 16)
        (let* ((atlas (lexter/atlas:pack-atlas fonts :cols 256 :tile-sets (list set)))
               (layout (lexter/atlas:atlas-tile-layout atlas set))
               (tw (lexter/atlas:tile-layout-cols layout))
               (th (lexter/atlas:tile-layout-rows layout))
               (grid (lexter/grid:make-display-grid :cols (* mw tw) :rows (+ 2 (* mh th))
                                                    :atlas atlas))
               (overlays (lexter/overlays:make-overlay-list)))
          (lexter/tile-sheets:draw-tile-demo grid set index ids mw mh)
          (lexter/overlays:add-cursor overlays grid (* 25 tw) (* 13 th) :block)
          (lexter/overlays:add-cursor overlays grid 10 (1+ (* mh th)) :block)
          (assert (lexter/overlays:tile-cell-p grid (* 25 tw) (* 13 th)))
          (values atlas grid overlays))))))

(defun check (paths)
  "Draw the scene in the chain PATHS on both renderers and report whether the
   images are equal; return true when they are."
  (let ((fonts (mapcar #'load-font paths)))
    (multiple-value-bind (atlas grid overlays) (scene fonts)
      (let* ((w (* (lexter/grid:display-grid-cols grid) (lexter/atlas:atlas-cell-width atlas)))
             (h (* (lexter/grid:display-grid-rows grid) (lexter/atlas:atlas-cell-height atlas)))
             (store (lexter/swatches:make-swatch-store))
             (cpu (lexter/cpu-renderer:render-grid (lexter/cpu-renderer:make-image w h) grid atlas
                                                   store (lexter/cpu-renderer:make-palette-store)
                                                   :overlays overlays))
             (window (glfw:create-window :title "check-tiles" :width w :height h :visible nil
                                         :context-version-major 3 :context-version-minor 3
                                         :opengl-profile :opengl-core-profile
                                         :opengl-forward-compat t)))
        (unwind-protect
             (progn
               (glfw:make-context-current window)
               (format t "~&Renderer: ~a~%" (gl:get-string :renderer))
               (lexter/atlas:upload-atlas atlas)
               (let ((rs (lexter/renderer:make-renderer atlas w h)))
                 (lexter/renderer:enable-offscreen rs)
                 (lexter/renderer:render-frame rs grid store :overlays overlays)
                 (let* ((gpu (lexter/renderer:capture-pixels rs))
                        (same (equalp gpu cpu)))
                   (format t "~&~{~a~^+~} ~dx~d: GPU #x~16,'0X, CPU #x~16,'0X: ~:[DIFFER~;equal~]~%"
                           (mapcar #'pathname-name paths) w h
                           (lexter/test:fnv1a-64 gpu) (lexter/test:fnv1a-64 cpu) same)
                   (lexter/renderer:destroy-renderer rs)
                   same)))
          (glfw:destroy-window window))))))

(glfw:initialize)
(let ((all (sb-int:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
             (every #'identity (mapcar #'check *chains*)))))
  (glfw:terminate)
  (format t "~&~:[The renderers differ.~;The tile scene matches on the GPU and the CPU renderer.~]~%"
          all)
  (uiop:quit (if all 0 1)))

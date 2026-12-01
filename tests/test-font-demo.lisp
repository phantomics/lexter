;;;; tests/test-font-demo.lisp — The font list the demo draws on the CPU.
;;;;
;;;; Pure: fonts built in memory, each packed into an atlas of its own, drawn
;;;; by the CPU renderer into images with no GL (LEXTER-D192). The main font
;;;; is the in-memory font, of cells 4 by 6; the samples alternate it, drawn
;;;; enlarged, with a font of cells 6 by 14, drawn at its own size. The
;;;; presenter, which needs GL, is checked by the rig's CHECK-PRESENTER.

(in-package #:lexter-tests)
(in-suite font-demo)

(defvar *font-list* nil "The font list WITH-CLEAN-FONT-LIST makes.")

(defmacro with-clean-font-list ((&key (fonts 6) (height 80)) &body body)
  "Run BODY with *FONT-LIST* bound to a fresh font list of FONTS fonts,
labelled in the in-memory font, for an image HEIGHT pixels tall: the fonts
alternate the in-memory font, of cells 4 by 6, and one of cells 6 by 14."
  `(let ((*font-list*
           (lexter/demo:make-font-list
            (make-test-font)
            (loop :for i :below ,fonts
                  :collect (list (format nil "F~d" i)
                                 (if (evenp i)
                                     (make-test-font)
                                     (make-test-font :cell-width 6 :cell-height 14))))
            :height ,height :atlas-cols 16)))
     ,@body))

(defun list-entries (scroll)
  "The entries of *FONT-LIST* scrolled by SCROLL, less the title bar and the
footer, which are its last two."
  (butlast (lexter/demo:font-list-entries *font-list* scroll) 2))

(def-test each-font-is-drawn-in-its-own-atlas-beside-a-label-in-the-main-font ()
  "LEXTER-D192: each font of the list is packed into an atlas of its own, in
which its sample is written, and is drawn beside a label in the main font's
atlas, the label to the left of the sample."
  (with-clean-font-list (:height 400)
    (let ((main (lexter/demo:font-list-main-atlas *font-list*))
          (rows (lexter/demo:font-list-rows *font-list*)))
      (is (= 6 (length rows)))
      (is (= 6 (length (remove-duplicates (mapcar #'lexter/demo:font-row-atlas rows)))))
      (loop :for (label sample) :on (list-entries 0) :by #'cddr
            :for row :in rows
            :do (is (eq main (lexter/cpu-renderer:entry-atlas label)))
                (is (eq (lexter/demo:font-row-atlas row) (lexter/cpu-renderer:entry-atlas sample)))
                (is (not (eq main (lexter/cpu-renderer:entry-atlas sample))))
                (is (eq (lexter/demo:font-row-sample row) (lexter/cpu-renderer:entry-grid sample)))
                (is (eq main (lexter/grid:display-grid-atlas (lexter/demo:font-row-label row))))
                (is (<= (lexter/cpu-renderer:entry-right label)
                        (lexter/cpu-renderer:entry-x sample)))))))

(def-test a-font-of-small-cells-is-enlarged ()
  "LEXTER-D190, LEXTER-D192: a font whose cells are fewer than
*ENLARGE-BELOW* pixels tall is drawn at scale 2, and a larger one at its own
size; the labels, in the main font, at their own."
  (with-clean-font-list ()
    (is (equal '(2 1 2 1 2 1) (mapcar #'lexter/demo:font-row-scale
                                      (lexter/demo:font-list-rows *font-list*))))
    (loop :for (label sample) :on (list-entries 0) :by #'cddr
          :for row :in (lexter/demo:font-list-rows *font-list*)
          :do (is (= 1 (lexter/cpu-renderer:entry-scale label)))
              (is (= (lexter/demo:font-row-scale row) (lexter/cpu-renderer:entry-scale sample))))))

(def-test the-rows-of-the-list-do-not-overlap ()
  "LEXTER-D192: the list's rows lie one beneath another, a label and its
sample at the row's top, and each row beneath the taller of the two above
it, so that no sample is drawn over another's; the image is as wide as the
widest row."
  (with-clean-font-list (:height 400)
    (let ((entries (list-entries 0)))
      (loop :for (label sample next-label) :on entries :by #'cddr
            :do (is (= (lexter/cpu-renderer:entry-y label) (lexter/cpu-renderer:entry-y sample)))
                (when next-label
                  (is (<= (max (lexter/cpu-renderer:entry-bottom label)
                               (lexter/cpu-renderer:entry-bottom sample))
                          (lexter/cpu-renderer:entry-y next-label)))))
      (is (= (lexter/demo:font-list-width *font-list*)
             (+ (reduce #'max entries :key #'lexter/cpu-renderer:entry-right)
                *test-cell-width*))))))

(def-test the-list-scrolls-beneath-a-title-bar-and-a-footer-drawn-over-it ()
  "LEXTER-O92: scrolled, the list's rows move up by the scroll, and the title
bar and the footer, drawn after them, cover any row scrolled beneath them,
so that the bar's pixels are those of the list unscrolled, with no clip of
the rows' own."
  (with-clean-font-list ()
    (let* ((scroll 9)
           (before (list-entries 0))
           (after (list-entries scroll))
           (top (lexter/demo:font-list-list-top *font-list*))
           (width (lexter/demo:font-list-width *font-list*))
           (still (lexter/demo:render-font-list *font-list* 0))
           (scrolled (lexter/demo:render-font-list *font-list* scroll)))
      (is (equal (mapcar (lambda (e) (- (lexter/cpu-renderer:entry-y e) scroll))
                         (subseq before 0 (length after)))
                 (mapcar #'lexter/cpu-renderer:entry-y after)))
      ;; The first row now lies partly beneath the title bar
      (is (< (lexter/cpu-renderer:entry-y (first after)) top))
      (is (equal (list (lexter/demo:font-list-title *font-list*)
                       (lexter/demo:font-list-footer *font-list*))
                 (mapcar #'lexter/cpu-renderer:entry-grid
                         (last (lexter/demo:font-list-entries *font-list* scroll) 2))))
      (dotimes (y top)
        (dotimes (x width)
          (unless (equal (pixel still x y) (pixel scrolled x y))
            (fail "Pixel ~d,~d of the title bar is ~s scrolled, ~s unscrolled"
                  x y (pixel scrolled x y) (pixel still x y))
            (return-from %test-the-list-scrolls-beneath-a-title-bar-and-a-footer-drawn-over-it))))
      (is (not (equalp still scrolled))))))

(def-test a-row-wholly-out-of-view-is-not-drawn ()
  "LEXTER-D192: only the rows lying wholly or partly between the title bar
and the footer are given entries."
  (with-clean-font-list (:height 60)
    (let ((top (lexter/demo:font-list-list-top *font-list*))
          (bottom (lexter/demo:font-list-list-bottom *font-list*))
          (entries (list-entries 0)))
      (is (< (length entries) 12))
      (is (plusp (length entries)))
      (dolist (entry entries)
        (is (< (lexter/cpu-renderer:entry-y entry) bottom))
        (is (> (lexter/cpu-renderer:entry-bottom entry) top))))))

(def-test scrolling-stops-at-the-list-s-ends ()
  "LEXTER-D192: the list scrolls by lines of the main font and by pages, to
its top and to its end, and no further than its rows reach beyond its area."
  (with-clean-font-list ()
    (let ((max (lexter/demo:font-list-max-scroll *font-list*)))
      (is (plusp max))
      (is (= 0 (lexter/demo:font-list-scrolled *font-list* 0 '(:lines -3))))
      (is (= *test-cell-height* (lexter/demo:font-list-scrolled *font-list* 0 '(:lines 1))))
      (is (= max (lexter/demo:font-list-scrolled *font-list* 0 '(:lines 1000))))
      (is (= max (lexter/demo:font-list-scrolled *font-list* 0 :end)))
      (is (= 0 (lexter/demo:font-list-scrolled *font-list* max :home)))
      (is (< 0 (lexter/demo:font-list-scrolled *font-list* 0 '(:pages 1)) (1+ max))))))

(def-test a-font-list-drawn-again-into-its-image-is-the-image-drawn-afresh ()
  "LEXTER-D194: drawn into the image of an earlier frame, a font list makes
it black first, so that a row scrolled away leaves nothing of itself in the
gaps between rows; the image is the one drawn afresh."
  (with-clean-font-list ()
    (let ((image (lexter/demo:render-font-list *font-list* 0)))
      (lexter/demo:render-font-list *font-list* 13 image)
      (is (equalp (lexter/demo:render-font-list *font-list* 13) image)))))

;;; ------------------------------------------------------------
;;; The color demo  (LEXTER-D82)
;;; ------------------------------------------------------------

(def-test the-color-wave-walks-round-the-color-wheel ()
  "LEXTER-D82: the color demo's colors lie on a sinusoid through RGB space,
red, green, and blue a third of a turn apart: at a quarter turn red is at
its top, 255, and green and blue a quarter of the way up, 64; at 0 red is at
its middle; and a color's complement is each component's opposite."
  (is (= #xFF4040 (lexter/demo:wave-color (/ pi 2))))
  (is (= #x80EE11 (lexter/demo:wave-color 0)))
  (is (= #x7F11EE (lexter/demo:complement-color (lexter/demo:wave-color 0)))))

(def-test the-color-demo-draws-in-inline-colors ()
  "LEXTER-D82: the color demo writes its scene through the API in 24-bit
color, in records of the inline-color format: the rainbow text in the
wave's color on black, and the gradient's 24-bit row in the wave's color;
and the gradient's comparison row in the palette, through a swatch."
  (destructuring-bind (cols rows) lexter/demo:*color-demo-size*
    (let ((grid (lexter/grid:make-display-grid :cols cols :rows rows :atlas (make-test-atlas)))
          (store (lexter/swatches:make-swatch-store)))
      (lexter/demo:draw-color-demo grid store 0d0)
      (is (eq :inline-colors (grid-cell-format grid 0 3)))
      (is (equal (list 0 (lexter/demo:wave-color 0) (lexter/demo:wave-color 0) 0)
                 (grid-cell-inline-colors grid 0 3)))
      (is (eq :inline-colors (grid-cell-format grid 5 12)))
      (is (eq :plain (grid-cell-format grid 0 19)))
      (is (= (lexter/demo:wave-color 0) (first (grid-cell-inline-colors grid 0 21)))))))

(def-test a-chain-of-fonts-is-one-row-of-the-font-list ()
  "LEXTER-DRAFT-multi-scale-fonts-D1: an entry of the font list that is a
chain of fonts is packed into one atlas, of the first font's cells, the
second font's glyphs enlarged to them."
  (let* ((chain (list (make-test-font :narrow '(#x41) :wide '() :cell-width 8 :cell-height 12)
                      (make-test-font)))
         (list (lexter/demo:make-font-list (make-test-font) (list (list "Chain" chain))
                                           :height 400 :atlas-cols 16))
         (atlas (lexter/demo:font-row-atlas (first (lexter/demo:font-list-rows list)))))
    (is (= 8 (lexter/atlas:atlas-cell-width atlas)))
    (is (= 12 (lexter/atlas:atlas-cell-height atlas)))
    (is (equalp (scaled-test-pixels #x42 4 6 2)
                (lexter/atlas:glyph-pixels atlas (glyph atlas #x42))))))

;;;; tests/test-style-freeing.lisp — Freeing the styles no cell uses, when a
;;;; style table is full (LEXTER-DRAFT-style-freeing).
;;;;
;;;; Pure: screens and tables in memory, with no GL. Tables are made with small
;;;; limits, so that a few cells fill them (LEXTER-DRAFT-style-freeing-D4).
;;;; The time of a sweep at the full size, and its effect on a stream, are
;;;; measured by tools/bench-frames.lisp (LEXTER-DRAFT-style-freeing-D5).

(in-package #:lexter-tests)
(in-suite model)

(defun red-style (n &key bold)
  "A style whose foreground is the 24-bit colour N, bold when BOLD."
  (lexter/model:make-style :foreground (lexter/model:rgb-colour 200 0 n) :bold bold))

(defun limited-screen (limit &key (cols 4) (rows 2) (scrollback t))
  "A screen of COLS by ROWS whose style table holds LIMIT styles at most."
  (lexter/model:make-screen :cols cols :rows rows :scrollback-enabled scrollback
                            :styles (lexter/model:make-style-table :limit limit)))

(defun forget-given-ids (styles &optional (id 0))
  "Make the ids STYLES gave out last, which its sweeps keep, all ID, a style
that a cell names or style 0, so that a test states which ids are in use by
its cells alone."
  (fill (lexter/model::style-table-kept styles) id))

(defun write-in (screen col row style)
  "Write A at COL, ROW of SCREEN in STYLE, a style interned in its table.
Returns the style's id."
  (let ((id (lexter/model:intern-style (lexter/model:screen-styles screen) style)))
    (lexter/model:write-char-at screen col row 65 :style id)
    id))

(def-test a-full-table-frees-the-styles-no-cell-uses ()
  "LEXTER-DRAFT-style-freeing-D1: a full table, asked for a new style, frees
the styles that no cell names and gives the new style a freed id; a style
that a cell names keeps its id and its meaning."
  (let* ((screen (limited-screen 8))
         (styles (lexter/model:screen-styles screen))
         (kept (write-in screen 0 0 (red-style 1))))
    (loop :for n :from 2 :to 7 :do (write-in screen 1 0 (red-style n)))
    (lexter/model:write-char-at screen 1 0 32 :style 0)
    (forget-given-ids styles)
    (let ((new (lexter/model:intern-style styles (red-style 8))))
      (is (= 1 (lexter/model:style-table-sweeps styles)))
      (is (= 6 (lexter/model:style-table-freed styles)))
      (is (not (member new (list 0 kept))))
      (is (equalp (red-style 8) (lexter/model:table-style styles new)))
      (is (= kept (lexter/model:cell-style screen 0 0)))
      (is (equalp (red-style 1) (lexter/model:table-style styles kept)))
      (is (= 3 (lexter/model:style-table-count styles))))))

(def-test style-0-is-never-freed ()
  "LEXTER-DRAFT-style-freeing-D1: the default style, which blank cells name,
is kept by every sweep, though no cell names it."
  (let* ((screen (limited-screen 4 :cols 3 :rows 1 :scrollback nil))
         (styles (lexter/model:screen-styles screen)))
    (loop :for col :below 3
          :do (write-in screen col 0 (red-style (1+ col))))
    (forget-given-ids styles (lexter/model:cell-style screen 0 0))
    (lexter/model:sweep-styles styles)
    (is (equalp (lexter/model:make-style) (lexter/model:table-style styles 0)))
    (is (= 0 (lexter/model:intern-style styles (lexter/model:make-style))))))

(def-test a-sweep-keeps-the-styles-of-history-and-the-alternate-screen ()
  "LEXTER-DRAFT-style-freeing-D1, LEXTER-DRAFT-style-freeing-D2: a sweep
marks the cells of every screen that shares the table, the alternate screen
among them, and of their history, so that styles named there alone are
kept."
  (with-clean-terminal (:cols 4 :rows 2)
    (let ((styles (lexter/model:screen-styles *screen*)))
      (setf (lexter/model:style-table-limit styles) 8)
      (feed (csi "38;2;1;1;1m") "A" (csi "0m"))
      (let ((history-id (lexter/model:cell-style *screen* 0 0)))
        (lexter/model:scroll-up *screen*)
        (lexter/model:scroll-up *screen*)
        (feed (csi "?1049h") (csi "38;2;2;2;2m") "B" (csi "0m"))
        (let ((alt-id (lexter/model:cell-style
                       (lexter/vt-handler:vt-handler-screen *handler*) 0 0)))
          (forget-given-ids styles)
          (lexter/model:sweep-styles styles)
          (is (equalp (lexter/model:make-style :foreground (lexter/model:rgb-colour 1 1 1))
                      (lexter/model:table-style styles history-id)))
          (is (equalp (lexter/model:make-style :foreground (lexter/model:rgb-colour 2 2 2))
                      (lexter/model:table-style styles alt-id))))))))

(def-test freeing-styles-changes-no-record ()
  "LEXTER-DRAFT-style-freeing Goal 2: a sweep renumbers no style in use, so
the records built from the cells after it are those built before."
  (with-clean-terminal (:cols 4 :rows 2)
    (let ((styles (lexter/model:screen-styles *screen*)))
      (setf (lexter/model:style-table-limit styles) 16)
      (feed (csi "1;31m") "ab" (csi "0;38;2;9;8;7;44m") "cd" (csi "0;4m") "e" (csi "0m"))
      (flush)
      (let ((before (copy-seq (lexter/grid:display-grid-records *grid*))))
        (dotimes (n 20)
          (lexter/model:intern-style styles (red-style n)))
        (is (plusp (lexter/model:style-table-sweeps styles)))
        (lexter/model:mark-screen-dirty *screen*)
        (flush)
        (is (equalp before (lexter/grid:display-grid-records *grid*)))))))

(def-test the-handler-interns-its-style-again-after-a-sweep ()
  "LEXTER-DRAFT-style-freeing-D3: the handler's id of its current style,
which an erase may leave in no cell, is interned again once a sweep has run,
so that text written after the sweep is in the handler's style, not in a
style given the freed id."
  (with-clean-terminal (:cols 4 :rows 2)
    (let ((styles (lexter/model:screen-styles *screen*)))
      (setf (lexter/model:style-table-limit styles) 8)
      (feed (csi "1;38;2;5;5;5m") "A" (csi "2J"))
      (forget-given-ids styles)
      (dotimes (n 12)
        (lexter/model:intern-style styles (red-style n)))
      (is (plusp (lexter/model:style-table-sweeps styles)))
      (feed "B")
      (is (equalp (lexter/model:make-style :foreground (lexter/model:rgb-colour 5 5 5) :bold t)
                  (lexter/model:table-style styles (lexter/model:cell-style *screen* 1 0)))))))

(def-test a-sweep-keeps-the-ids-given-out-last ()
  "LEXTER-DRAFT-style-freeing-D3: an id the table has just given out, which
no cell names yet, is kept by a sweep that a further intern runs, so that the
caller that asked for it writes the style it asked for."
  (let* ((screen (limited-screen 4))
         (styles (lexter/model:screen-styles screen))
         (given (lexter/model:intern-style styles (red-style 1))))
    (lexter/model:intern-style styles (red-style 2))
    (lexter/model:intern-style styles (red-style 3))
    (lexter/model:intern-style styles (red-style 4))
    (is (= 1 (lexter/model:style-table-sweeps styles)))
    (is (equalp (red-style 1) (lexter/model:table-style styles given)))))

(def-test a-freed-style-s-caches-are-cleared ()
  "LEXTER-DRAFT-style-freeing-D3: a sweep forgets an erased style that names
a freed id, and a freed id given out again has no swatch, erased style, or
colours of the style it held."
  (let* ((screen (limited-screen 8))
         (styles (lexter/model:screen-styles screen))
         (bold (write-in screen 0 0 (red-style 1 :bold t)))
         (erased (lexter/model:erased-style styles bold)))
    (forget-given-ids styles)
    (lexter/model:sweep-styles styles)
    (is (null (aref (lexter/model::style-table-styles styles) erased)))
    (is (= -1 (aref (lexter/model::style-table-erased styles) bold)))
    (is (equalp (red-style 1) (lexter/model:table-style
                               styles (lexter/model:erased-style styles bold))))
    (let ((reused (lexter/model:intern-style styles (red-style 2 :bold t))))
      (is (= -1 (aref (lexter/model::style-table-swatches styles) reused)))
      (is (null (aref (lexter/model::style-table-colours styles) reused))))))

(def-test a-sweep-that-frees-little-delays-the-next ()
  "LEXTER-DRAFT-style-freeing-O1: a sweep that frees fewer than a sixteenth
of the table's limit is followed by no other until as many new styles have
been asked for; meanwhile a full table gives style 0."
  (let* ((screen (limited-screen 64 :cols 8 :rows 8 :scrollback nil))
         (styles (lexter/model:screen-styles screen)))
    (loop :for i :from 1 :below 64
          :do (write-in screen (mod i 8) (floor i 8) (red-style i)))
    (lexter/model:write-char-at screen 1 0 32 :style 0)
    (lexter/model:write-char-at screen 2 0 32 :style 0)
    (forget-given-ids styles)
    (is (/= 0 (lexter/model:intern-style styles (red-style 100))))
    (is (= 1 (lexter/model:style-table-sweeps styles)))
    (is (= 2 (lexter/model:style-table-freed styles)))
    (is (/= 0 (lexter/model:intern-style styles (red-style 101))))
    (is (= 0 (lexter/model:intern-style styles (red-style 102))))
    (is (= 0 (lexter/model:intern-style styles (red-style 103))))
    (is (= 1 (lexter/model:style-table-sweeps styles)))
    (is (= 2 (lexter/model:style-table-refused styles)))
    (lexter/model:intern-style styles (red-style 104))
    (is (= 2 (lexter/model:style-table-sweeps styles)))))

(def-test a-table-full-in-earnest-gives-style-0 ()
  "LEXTER-DRAFT-style-freeing-O2: when every style is in use, a sweep frees
nothing, and the new style is refused and given style 0, counted as refused."
  (let* ((screen (limited-screen 4))
         (styles (lexter/model:screen-styles screen)))
    (write-in screen 0 0 (red-style 1))
    (write-in screen 1 0 (red-style 2))
    (write-in screen 2 0 (red-style 3))
    (forget-given-ids styles)
    (is (= 0 (lexter/model:intern-style styles (red-style 4))))
    (is (= 1 (lexter/model:style-table-refused styles)))
    (is (= 4 (lexter/model:style-table-count styles)))))

(def-test a-3270-screen-forgets-its-ids-after-a-sweep ()
  "LEXTER-DRAFT-style-freeing-D3: a TN3270 screen's ids of its fields'
attributes are forgotten once a sweep of its table has run, and interned
again, so that a field is never drawn in a style given a freed id."
  (let* ((screen (lexter/tn3270:make-tn3270-screen :cols 4 :rows 1))
         (styles (lexter/model:screen-styles (lexter/tn3270::screen-model screen)))
         (id (lexter/tn3270::%style-id screen 0 2 0)))
    (is (<= 2 (hash-table-count (lexter/tn3270::screen-style-ids screen))))
    (forget-given-ids styles)
    (lexter/model:sweep-styles styles)
    (let ((again (lexter/tn3270::%style-id screen 0 2 0)))
      (is (= 1 (hash-table-count (lexter/tn3270::screen-style-ids screen))))
      (is (equalp (lexter/model:table-style styles again)
                  (lexter/model:make-style
                   :foreground (lexter/model:palette-colour (lexter/tn3270::map-3270-color 2)))))
      (is (integerp id)))))

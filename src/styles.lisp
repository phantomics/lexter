(in-package #:lexter/model)

;;;; Styles
;;;;
;;;; A style holds the attributes in which a terminal wrote text, as the host
;;;; sent them: three colours, each the default, a palette index, or a 24-bit
;;;; value, and bold, the lines, reverse video, blink, and invisible as flags
;;;; (LEXTER-D118, LEXTER-D125). Each text cell names its style by a 16-bit
;;;; id, from a table that a terminal's primary and alternate screens share.
;;;; Presentation rules, such as bold-as-bright, are applied from the
;;;; terminal's settings when rows are built, never when a cell is written.

;;; --------------------------------------------------------------------------
;;; Colours
;;; --------------------------------------------------------------------------
;;;
;;; A colour is an integer: bits 24-25 say what it is, 0 the default, 1 a
;;; palette index, 2 a 24-bit value; bits 0-23 hold the index or the value.

(deftype colour () '(unsigned-byte 26))

(defconstant +default-colour+ 0
  "The default colour, as SGR 39 and 49 select it.")

(declaim (inline palette-colour rgb-colour colour-palette-index))

(defun palette-colour (index)
  "The colour of palette entry INDEX, 0-255."
  (logior #x1000000 index))

(defun rgb-colour (red green blue)
  "The 24-bit colour RED, GREEN, BLUE, each 0-255."
  (logior #x2000000 (ash red 16) (ash green 8) blue))

(defun colour-palette-index (colour)
  "The palette index COLOUR names, or NIL when it is the default or 24-bit."
  (and (= (ldb (byte 2 24) colour) 1) (ldb (byte 8 0) colour)))

(defun colour-rgb (colour)
  "The red, green, and blue of a 24-bit COLOUR, or NIL when it is not one."
  (when (= (ldb (byte 2 24) colour) 2)
    (values (ldb (byte 8 16) colour) (ldb (byte 8 8) colour) (ldb (byte 8 0) colour))))

(defun rgb-to-256 (r g b)
  "Convert 24-bit RGB, each component 0-255, to the nearest xterm 256-colour
   index, which is always 16-255 (LEXTER-D68)."
  ;; Check if it's a grayscale value
  (if (and (= r g) (= g b))
      (cond
        ((< r 8) 16)        ; black
        ((> r 248) 231)     ; white
        ;; The greyscale ramp, 232-255, whose last entry is 238
        (t (min 255 (+ 232 (floor (- r 8) 10)))))
      ;; Map to 6x6x6 color cube
      (let ((ri (floor r 51))
            (gi (floor g 51))
            (bi (floor b 51)))
        (+ 16 (* 36 ri) (* 6 gi) bi))))

;;; --------------------------------------------------------------------------
;;; Styles
;;; --------------------------------------------------------------------------

(defstruct (style (:copier copy-style))
  "The attributes of text as the host sent them. An interned style is never
   changed: a new one is made with COPY-STYLE and interned in its turn."
  (foreground       +default-colour+ :type colour)
  (background       +default-colour+ :type colour)
  ;; The SGR 58 colour of lines, the default being the foreground's
  (underline-colour +default-colour+ :type colour)
  (bold          nil :type boolean)
  (underline     nil :type boolean)
  ;; The line style, 0 the single line; others are LEXTER-O48
  (line-style    0   :type (unsigned-byte 3))
  (strikethrough nil :type boolean)
  (overline      nil :type boolean)
  (reverse       nil :type boolean)
  (blink         nil :type boolean)
  (invisible     nil :type boolean))

(defconstant +max-styles+ 65536
  "The most styles a table holds: as many as a 16-bit style id names.")

(defconstant +kept-style-ids+ 4
  "How many of the ids a table gave out last a sweep keeps, so that an id
   given out is not freed before the call that asked for it has written it
   (LEXTER-DRAFT-style-freeing-D3).")

(defstruct (style-table (:constructor %make-style-table))
  "A terminal's styles, by id, shared by its screens, with the terminal's
   presentation settings and the swatch each style is drawn in under them."
  ;; Each id's style, or NIL for an id freed and not yet given out again
  (styles  (make-array 16 :adjustable t :fill-pointer 0) :type vector)
  (index   (make-hash-table :test 'equalp) :type hash-table)
  ;; The global swatch of each style under the settings, or -1 until built
  (swatches (make-array 16 :element-type 'fixnum :adjustable t :fill-pointer 0)
   :type vector)
  ;; The id of the style that keeps only each style's colours, or -1
  (erased (make-array 16 :element-type 'fixnum :adjustable t :fill-pointer 0)
   :type vector)
  ;; The colours of the slots of each style that holds a 24-bit colour, drawn
  ;; in the inline-colour format, as a vector of four colours #xRRGGBB under
  ;; the settings and the palette; :PLAIN for a style that holds none; NIL
  ;; until built (LEXTER-D82)
  (colours (make-array 16 :adjustable t :fill-pointer 0) :type vector)
  ;; How many times a new style was refused, the table being full, and given
  ;; style 0 (LEXTER-D169)
  (refused 0 :type fixnum)
  ;; Freeing (LEXTER-DRAFT-style-freeing): the most styles the table holds;
  ;; the ids freed and not given out again; the screens whose text cells name
  ;; its styles; the sweeps made, the styles they freed, and each one's time
  ;; in milliseconds, the latest first; the new styles still to be asked for
  ;; before the next sweep may run; and the ids given out last
  (limit +max-styles+ :type (integer 1 #.+max-styles+))
  (free '() :type list)
  (screens '() :type list)
  (sweeps 0 :type fixnum)
  (freed 0 :type fixnum)
  (sweep-times '() :type list)
  (sweep-wait 0 :type fixnum)
  (kept (make-array +kept-style-ids+ :initial-element 0) :type simple-vector)
  (%bold-as-bright nil :type boolean))

(defun make-style-table (&key bold-as-bright (limit +max-styles+))
  "Make a style table whose style 0 is the default: default colours and no
   attributes, the style of every blank cell. BOLD-AS-BRIGHT is the
   terminal's setting of that presentation rule (LEXTER-D125). LIMIT is the
   most styles it holds, as many as a 16-bit id names unless a test asks for
   fewer (LEXTER-DRAFT-style-freeing-D4)."
  (let ((table (%make-style-table :%bold-as-bright bold-as-bright :limit limit)))
    (intern-style table (make-style))
    table))

(defun style-table-count (table)
  "How many styles TABLE holds: its ids, but those freed."
  (- (fill-pointer (style-table-styles table)) (length (style-table-free table))))

(defun style-table-sweep-ms (table)
  "The time of each sweep TABLE made, in milliseconds, the first first."
  (reverse (style-table-sweep-times table)))

(defun register-style-screen (table screen)
  "Make SCREEN one of the screens whose text cells name TABLE's styles, which
   a sweep marks (LEXTER-DRAFT-style-freeing-D2). Returns SCREEN."
  (pushnew screen (style-table-screens table) :test #'eq)
  screen)

(defun keep-style-id (table id)
  "Note that TABLE gave out ID, so that the sweeps keep it until more ids are
   given out (LEXTER-DRAFT-style-freeing-D3). Returns ID."
  (let ((kept (style-table-kept table)))
    (unless (= id (svref kept 0))
      (replace kept kept :start1 1 :end2 (1- +kept-style-ids+))
      (setf (svref kept 0) id)))
  id)

(defun %new-style-id (table)
  "An id for a new style of TABLE: a freed one, a new one below its limit, or
   one a sweep frees, when the last sweep's rule lets one run
   (LEXTER-DRAFT-style-freeing-O1); NIL when there is none."
  (when (plusp (style-table-sweep-wait table))
    (decf (style-table-sweep-wait table)))
  (let ((styles (style-table-styles table)))
    (cond ((style-table-free table)
           (pop (style-table-free table)))
          ((< (fill-pointer styles) (style-table-limit table))
           (vector-push-extend nil styles)
           (vector-push-extend -1 (style-table-swatches table))
           (vector-push-extend -1 (style-table-erased table))
           (vector-push-extend nil (style-table-colours table))
           (1- (fill-pointer styles)))
          ((zerop (style-table-sweep-wait table))
           (sweep-styles table)
           (pop (style-table-free table))))))

(defun intern-style (table style)
  "The id of STYLE in TABLE, interning it if it is new. A full table sweeps
   the styles no cell uses (SWEEP-STYLES), as its rule lets it; a table full
   still interns nothing and gives style 0, the default (LEXTER-D169,
   LEXTER-DRAFT-style-freeing-O2)."
  (keep-style-id
   table
   (or (gethash style (style-table-index table))
       (let ((id (%new-style-id table)))
         (if (null id)
             (progn (incf (style-table-refused table)) 0)
             (progn
               (setf (aref (style-table-styles table) id) style
                     (aref (style-table-swatches table) id) -1
                     (aref (style-table-erased table) id) -1
                     (aref (style-table-colours table) id) nil
                     (gethash style (style-table-index table)) id)
               id))))))

(defun table-style (table id)
  "The style whose id in TABLE is ID; for an id freed, which no cell names,
   the default style."
  (or (aref (style-table-styles table) id)
      (aref (style-table-styles table) 0)))

(defun sweep-styles (table)
  "Free the styles of TABLE that no text cell of its screens names, on a
   screen or in its history, but style 0 and the ids it gave out last, without
   renumbering those kept (LEXTER-DRAFT-style-freeing-D1,
   LEXTER-DRAFT-style-freeing-D3): each freed style leaves the index, its
   caches are cleared, and its id is put on the free list; an erased style
   that names a freed id is forgotten. The count of sweeps moves, so that
   the holders of ids outside the cells intern their styles again. A sweep
   that frees fewer than a sixteenth of the limit is followed by no other
   until as many new styles have been asked for
   (LEXTER-DRAFT-style-freeing-O1). Returns the number freed."
  (let* ((start (lexter/frame-stats:now-ns))
         (styles (style-table-styles table))
         (count (fill-pointer styles))
         (marks (make-array count :element-type 'bit :initial-element 0))
         (erased (style-table-erased table))
         (freed 0))
    (setf (sbit marks 0) 1)
    (loop :for id :across (style-table-kept table)
          :when (< id count) :do (setf (sbit marks id) 1))
    (dolist (screen (style-table-screens table))
      (mark-screen-styles screen marks))
    (dotimes (id count)
      (when (and (zerop (sbit marks id)) (aref styles id))
        (remhash (aref styles id) (style-table-index table))
        (setf (aref styles id) nil
              (aref (style-table-swatches table) id) -1
              (aref erased id) -1
              (aref (style-table-colours table) id) nil)
        (push id (style-table-free table))
        (incf freed)))
    (dotimes (id count)
      (let ((target (aref erased id)))
        (when (and (>= target 0) (null (aref styles target)))
          (setf (aref erased id) -1))))
    (incf (style-table-sweeps table))
    (incf (style-table-freed table) freed)
    (push (/ (- (lexter/frame-stats:now-ns) start) 1d6) (style-table-sweep-times table))
    (let ((enough (max 1 (floor (style-table-limit table) 16))))
      (setf (style-table-sweep-wait table) (if (< freed enough) enough 0)))
    freed))

(defun style-table-bold-as-bright (table)
  "True when TABLE's terminal draws bold text of palette colours 0-7 in colours
   8-15."
  (style-table-%bold-as-bright table))

(defun (setf style-table-bold-as-bright) (value table)
  "Set the bold-as-bright rule of TABLE's terminal. Its screens' rows must be
   built again to draw under it."
  (unless (eq (and value t) (style-table-%bold-as-bright table))
    (setf (style-table-%bold-as-bright table) (and value t))
    (fill (style-table-swatches table) -1)
    (forget-style-colours table))
  value)

(defun erased-style (table id)
  "The id of the style in which a cell of style ID is erased: its foreground
   and background, and no other attributes, as the first edition's erase kept
   a cell's swatch and cleared its attributes."
  (let ((cached (aref (style-table-erased table) id)))
    (if (>= cached 0)
        (keep-style-id table cached)
        (let ((style (table-style table id)))
          (setf (aref (style-table-erased table) id)
                (intern-style table (make-style :foreground (style-foreground style)
                                                :background (style-background style))))))))

;;; --------------------------------------------------------------------------
;;; Presentation
;;; --------------------------------------------------------------------------

(defun %drawn-index (colour default)
  "The palette index COLOUR is drawn in: DEFAULT for the default colour, and
   the nearest entry of the 256-colour palette for a 24-bit colour, which a
   style's swatch holds only where the inline-colour format is not written
   (LEXTER-D125, LEXTER-D82)."
  (or (colour-palette-index colour)
      (multiple-value-bind (r g b) (colour-rgb colour)
        (if r (rgb-to-256 r g b) default))))

(defun %foreground-index (styles style)
  "The palette index in which the foreground of STYLE, of the table STYLES,
   is drawn when it is not 24-bit: the default foreground as entry 7, and a
   bold style's palette colours 0-7 brightened to 8-15 when the terminal
   draws bold as bright, but never the default foreground (LEXTER-D125)."
  (let* ((colour (style-foreground style))
         (index (%drawn-index colour 7)))
    (if (and (style-table-%bold-as-bright styles)
             (style-bold style)
             (colour-palette-index colour)
             (<= 0 index 7))
        (+ index 8)
        index)))

(defun forget-style-colours (styles)
  "Forget the colours built for the styles of STYLES, a style table, so that
   they are built again under a changed palette or setting (LEXTER-D82)."
  (fill (style-table-colours styles) nil)
  styles)

(defun style-inline-colours (styles id palette)
  "The colours of the four slots in which text of style ID of STYLES is drawn,
   as a vector of colours #xRRGGBB, when the style holds a 24-bit foreground
   or background, so that its cells are of the inline-colour format; NIL when
   it holds neither (LEXTER-D82). The slots are those of a style's swatch:
   the background, the foreground twice, and palette entry 0; a colour that
   is not 24-bit is read from PALETTE, the terminal's, under its settings, as
   STYLE-SWATCH chooses its entry. Each style's colours are kept until the
   palette or the settings change (FORGET-STYLE-COLOURS)."
  (let ((cached (aref (style-table-colours styles) id)))
    (cond ((eq cached :plain) nil)
          (cached cached)
          (t
           (let* ((style (table-style styles id))
                  (fg (style-foreground style))
                  (bg (style-background style)))
             (setf (aref (style-table-colours styles) id)
                   (if (or (colour-rgb fg) (colour-rgb bg))
                       (flet ((rgb (colour index)
                                (multiple-value-bind (r g b) (colour-rgb colour)
                                  (if r
                                      (logior (ash r 16) (ash g 8) b)
                                      (multiple-value-bind (r g b) (read-palette-texel palette index)
                                        (logior (ash r 16) (ash g 8) b))))))
                         (let ((fg (rgb fg (%foreground-index styles style)))
                               (bg (rgb bg (%drawn-index bg 0))))
                           (vector bg fg fg (rgb +default-colour+ 0))))
                       :plain))
             (style-inline-colours styles id palette))))))

(defun style-swatch (styles swatches id palette)
  "The global swatch, from SWATCHES, in which text of style ID of STYLES is
   drawn under its terminal's settings: its background and foreground, the
   foreground of a bold style brightened from palette colours 0-7 to 8-15
   when the terminal draws bold as bright, but never the default foreground
   (LEXTER-D125). A full swatch table gives its nearest swatch, as drawn in
   PALETTE. Each style's swatch is kept until the settings change."
  (let ((cached (aref (style-table-swatches styles) id)))
    (if (>= cached 0)
        cached
        (let* ((style (table-style styles id))
               (fg (%foreground-index styles style))
               (bg (%drawn-index (style-background style) 0)))
          (setf (aref (style-table-swatches styles) id)
                (intern-swatch swatches bg fg fg 0 palette))))))

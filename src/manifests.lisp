;;;; src/manifests.lisp — Lexter's binary formats, declared as SpecOps manifests.
;;;;
;;;; The record of the cell-model architecture (LEXTER-0016, The Record), the
;;;; text cell (LEXTER-D127), the texels of the swatch and palette stores
;;;; (LEXTER-D109), and the overlay instance (LEXTER-D93), each declared once as a manifest in 8-bit units,
;;;; little-endian, so that an array holds the bytes the architecture defines on
;;;; any host (LEXTER-D130). The accessors below are the only readers and
;;;; writers of these formats (LEXTER-D104, LEXTER-D129): they hide that a
;;;; record array is a simple array of bytes, 32 to a record, row by row.
;;;;
;;;; Reserved bits are written as constant digits of the manifests' masques, so
;;;; that a full read checks them. The invariants that span fields, which
;;;; manifests do not express, are checked by RECORD-INVARIANT-VIOLATIONS and
;;;; HALF-PAIR-VIOLATIONS.

(in-package #:lexter/manifests)

;;; --------------------------------------------------------------------------
;;; Sizes and values
;;; --------------------------------------------------------------------------

(defconstant +record-bytes+ 32
  "Bytes in one record: eight 32-bit words.")

(defconstant +plain-glyph-words+ 6
  "Glyph words in a record of the plain format, words 2-7.")

(defconstant +inline-glyph-words+ 3
  "Glyph words in a record of the inline-color format, words 2-4
   (LEXTER-D82).")

(defconstant +text-cell-bytes+ 8
  "Bytes in one text cell: a content word, a style id, and flags.")

(defconstant +texel-bytes+ 4
  "Bytes in one texel of the swatch or palette store, RGBA8UI.")

(defconstant +overlay-bytes+ 48
  "Bytes in one overlay instance: a record, then its placement, words 8-11
   (LEXTER-D93).")

(defconstant +continuation-marker+ #xFFFFFFFF
  "The content word of a text cell that the character before it covers: a value
   beyond Unicode, and beyond the names 0x110000 + k of the generated glyphs
   (LEXTER-D119, LEXTER-D89).")

(defenum record-format nil :plain 0 :void 1 :inline-colors 2 :effect 3 :tiles 4)

(defenum mask-operation nil :union 0 :intersection 1 :exclusion 2 :mask-less-coverage 3)

(defenum overlay-unit nil :cells 0 :pixels 1)

;;; --------------------------------------------------------------------------
;;; The record
;;; --------------------------------------------------------------------------

;; A glyph word: a 24-bit atlas position, then the settings byte of a layer or
;; of a mask (LEXTER-D84). Bit 24, the selector, is the first of either.
(defmanifest glyph-layer (:unit 8 :endian :little)
  (:glyph (:u 3) :default 0)
  (masque "b:00000iis" (s :selector :u :default 0) (i :ink-slot :u :default 0)))

(defmanifest glyph-mask (:unit 8 :endian :little)
  (:glyph (:u 3) :default 0)
  (masque "b:00rrroos" (s :selector :u :default 0)
          (o :operation :u :default :union :enumerate-by mask-operation)
          (r :reach :u :default 0)))

;; The plain format. Word 0: the format, the glyph count and type bits, the
;; drawing flags, and no parameters (LEXTER-D81, LEXTER-D83); word 1: the
;; swatch, the palette slot, and the background slot, with no color
;; parameters (LEXTER-D87); words 2-7: glyph 0, always a layer, then glyphs
;; 1-5, each a layer or a mask as its type bit says (LEXTER-D85).
(defmanifest plain-record (:unit 8 :endian :little)
  0
  (masque "b:edcbannn" (n :glyph-count :u :default 0)
          (a :type-1 :u :default 0) (b :type-2 :u :default 0) (c :type-3 :u :default 0)
          (d :type-4 :u :default 0) (e :type-5 :u :default 0))
  (masque "b:00mllkrw" (w :wide :u :default 0) (r :right-half :u :default 0)
          (k :blink :u :default 0) (l :line-size :u :default 0)
          (m :magnified-half :u :default 0))
  0
  (:swatch :u16 :default 0)
  (:palette-slot :u8 :default 0)
  (masque "b:000000gg" (g :background-slot :u :default 0))
  (manifest :g0 glyph-layer)
  (:g1 (:case :type-1 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (:g2 (:case :type-2 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (:g3 (:case :type-3 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (:g4 (:case :type-4 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (:g5 (:case :type-5 (0 (manifest glyph-layer)) (1 (manifest glyph-mask)))))

;; A color of an inline-color record's payload: red, green, and blue, a
;; byte each, in that order (LEXTER-D82).
(defmanifest inline-color (:unit 8 :endian :little)
  (:red :u8 :default 0) (:green :u8 :default 0) (:blue :u8 :default 0))

;; The inline-color format (LEXTER-D82). Words 0 and 1 as the plain format's,
;; but that the format byte is 2 and only glyphs 1 and 2 have type bits; words
;; 2-4: glyph 0, always a layer, then glyphs 1 and 2; bytes 20-31: the colors
;; of slots 0-3, which the record's pixels take in place of its swatch's.
(defmanifest inline-record (:unit 8 :endian :little)
  2
  (masque "b:000bannn" (n :glyph-count :u :default 0)
          (a :type-1 :u :default 0) (b :type-2 :u :default 0))
  (masque "b:00mllkrw" (w :wide :u :default 0) (r :right-half :u :default 0)
          (k :blink :u :default 0) (l :line-size :u :default 0)
          (m :magnified-half :u :default 0))
  0
  (:swatch :u16 :default 0)
  (:palette-slot :u8 :default 0)
  (masque "b:000000gg" (g :background-slot :u :default 0))
  (manifest :g0 glyph-layer)
  (:g1 (:case :type-1 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (:g2 (:case :type-2 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (manifest :c0 inline-color)
  (manifest :c1 inline-color)
  (manifest :c2 inline-color)
  (manifest :c3 inline-color))

;; A tile field of a tile record's word 5: the tile's index in the tile texture,
;; 0 for no tile, and its horizontal and vertical flips (LEXTER-D91).
(defmanifest tile-field (:unit 8 :endian :little)
  (masque "b:vhiiiiiiiiiiiiii" (i :tile :u :default 0) (h :flip-h :u :default 0)
          (v :flip-v :u :default 0)))

;; The tile format (LEXTER-D91, LEXTER-D95). Word 0: format 4, the glyph count
;; (0-3) and the type bits of glyphs 1 and 2; the drawing flags, which apply
;; to the glyphs, and bit 23, the top tile drawn above them; the top tile's
;; transparency field and the two tiles' color offsets, in whole swatches.
;; Word 1: the header word, the swatch of the glyph layers, the palette slot,
;; the background slot, and the color cycles of swatches A-B and C-D and the
;; grouping bit. Words 2-4: glyph words, as in any glyph format. Word 5: the
;; bottom tile and the top tile. Words 6-7: swatches A-D, the sixteen colors
;; the tiles' values reach.
(defmanifest tile-record (:unit 8 :endian :little)
  4
  (masque "b:000bannn" (n :glyph-count :u :default 0)
          (a :type-1 :u :default 0) (b :type-2 :u :default 0))
  (masque "b:t0mllkrw" (w :wide :u :default 0) (r :right-half :u :default 0)
          (k :blink :u :default 0) (l :line-size :u :default 0)
          (m :magnified-half :u :default 0) (t :top-above :u :default 0))
  (masque "b:oopp00tt" (t :transparency :u :default 0) (p :bottom-offset :u :default 0)
          (o :top-offset :u :default 0))
  (:swatch :u16 :default 0)
  (:palette-slot :u8 :default 0)
  (masque "b:0ybbaagg" (g :background-slot :u :default 0) (a :cycle-a :u :default 0)
          (b :cycle-b :u :default 0) (y :grouping :u :default 0))
  (manifest :g0 glyph-layer)
  (:g1 (:case :type-1 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (:g2 (:case :type-2 (0 (manifest glyph-layer)) (1 (manifest glyph-mask))))
  (manifest :bottom tile-field)
  (manifest :top tile-field)
  (:swatch-a :u16 :default 0)
  (:swatch-b :u16 :default 0)
  (:swatch-c :u16 :default 0)
  (:swatch-d :u16 :default 0))

;; The first eight bytes, which every format reads alike but for its structure
;; and parameters (LEXTER-D81, LEXTER-D87). Bits 22-23 are FORMAT-FLAGS: common
;; flags are allocated from bit 22 upwards, and a format may claim bits from 23
;; downwards, as tiles claim bit 23.
(defmanifest record-common (:unit 8 :endian :little)
  (:format :u8 :default :plain :enumerate-by record-format)
  (:structure :u8 :default 0)
  (masque "b:ffmllkrw" (w :wide :u :default 0) (r :right-half :u :default 0)
          (k :blink :u :default 0) (l :line-size :u :default 0)
          (m :magnified-half :u :default 0) (f :format-flags :u :default 0))
  (:parameters :u8 :default 0)
  (:swatch :u16 :default 0)
  (:palette-slot :u8 :default 0)
  (masque "b:ccccccgg" (g :background-slot :u :default 0)
          (c :color-parameters :u :default 0)))

;;; --------------------------------------------------------------------------
;;; The text cell
;;; --------------------------------------------------------------------------

;; A content word, a codepoint or the continuation marker; the style id; and
;; the flags: the wide bit, which holds the width the writing path decided,
;; and the flag of a cell that holds more codepoints than its first
;; (LEXTER-D127, LEXTER-D117).
(defmanifest text-cell (:unit 8 :endian :little)
  (:content :u32 :default 0)
  (:style :u16 :default 0)
  (masque "b:00000000000000cw" (w :wide :u :default 0) (c :cluster :u :default 0)))

;; What a terminal keeps beside each row of its text grid and its history:
;; whether autowrap carried the row's text on to the next, the OSC 133 zone at
;; its start (0 none, 1 prompt, 2 input, 3 output), and the DEC line size (0
;; single, 1 double width, 2 and 3 the top and bottom of double height)
;; (LEXTER-D119). Renderers never read it.
(defmanifest terminal-row (:unit 8 :endian :little)
  (masque "b:000llppw" (w :soft-wrap :u :default 0) (p :prompt-kind :u :default 0)
          (l :line-size :u :default 0)))

;;; --------------------------------------------------------------------------
;;; The overlay instance
;;; --------------------------------------------------------------------------

;; Words 8-11 of an overlay instance, after its record (LEXTER-D93): the
;; position, x and y signed, in cells or in the font's pixels (LEXTER-D146);
;; the flags, the unit of the position and whether the instance draws its
;; background; and two reserved words.
(defmanifest overlay-placement (:unit 8 :endian :little)
  (:x :s16 :default 0)
  (:y :s16 :default 0)
  (masque "b:000000000000000000000000000000bu"
          (u :unit :u :default :cells :enumerate-by overlay-unit)
          (b :draws-background :u :default 0))
  (4 . 0)
  (4 . 0))

;;; --------------------------------------------------------------------------
;;; The texels
;;; --------------------------------------------------------------------------

;; A swatch: four palette indices, by convention the background in slot 0 and
;; the foreground in slot 1 (LEXTER-0016, Palettes and Swatches).
(defmanifest swatch-texel (:unit 8 :endian :little)
  (:slot-0 :u8 :default 0) (:slot-1 :u8 :default 0)
  (:slot-2 :u8 :default 0) (:slot-3 :u8 :default 0))

(defmanifest palette-texel (:unit 8 :endian :little)
  (:red :u8 :default 0) (:green :u8 :default 0) (:blue :u8 :default 0)
  (:alpha :u8 :default 255))

;;; --------------------------------------------------------------------------
;;; Record arrays
;;; --------------------------------------------------------------------------

(deftype record-array ()
  "An array of records, 32 bytes each, row by row (LEXTER-D129)."
  '(simple-array (unsigned-byte 8) (*)))

(defun make-record-array (count)
  "A fresh array of COUNT records, each a record of zeros: a blank plain cell
   in global swatch 0, palette slot 0, and background slot 0 (LEXTER-D83)."
  (make-array (* count +record-bytes+) :element-type '(unsigned-byte 8)
                                       :initial-element 0))

(defun record-array-count (records)
  "The number of records RECORDS holds."
  (floor (length records) +record-bytes+))

(declaim (inline %record-start))
(defun %record-start (index)
  (* index +record-bytes+))

(defmacro write-plain-record (records index &rest fields)
  "Write record INDEX of RECORDS as a plain record of FIELDS, the fields and
   values of the PLAIN-RECORD manifest; a field not given takes its default,
   zero. A glyph word's value is a literal list of its fields, as
   :G0 (:GLYPH g :INK-SLOT 1)."
  `(marshal plain-record ,records (:at (%record-start ,index)) ,@fields))

(defmacro patch-plain-record (records index &rest fields)
  "Write only FIELDS into record INDEX of RECORDS, a plain record, leaving its
   other fields as they are (LEXTER-D84). A field of a glyph word is named by a
   path, as (:G0 :INK-SLOT); a glyph word's form is the one its type bit gives,
   in FIELDS or else in the record."
  `(marshal plain-record ,records (:at (%record-start ,index) :patch t) ,@fields))

(defmacro read-plain-record (records index &rest keys)
  "Read record INDEX of RECORDS as a plain record: the values of KEYS, fields
   or paths of the PLAIN-RECORD manifest, or with no KEYS the whole record as a
   plist. The constants and reserved bits of what is read are checked."
  `(unmarshal plain-record ,records (:at (%record-start ,index)) ,@keys))

(defmacro write-inline-record (records index &rest fields)
  "Write record INDEX of RECORDS as an inline-color record of FIELDS, the
   fields and values of the INLINE-RECORD manifest; a field not given takes
   its default, zero. A color's value is a literal list of its fields, as
   :C1 (:RED r :GREEN g :BLUE b)."
  `(marshal inline-record ,records (:at (%record-start ,index)) ,@fields))

(defmacro patch-inline-record (records index &rest fields)
  "Write only FIELDS into record INDEX of RECORDS, an inline-color record,
   leaving its other fields as they are."
  `(marshal inline-record ,records (:at (%record-start ,index) :patch t) ,@fields))

(defmacro read-inline-record (records index &rest keys)
  "Read record INDEX of RECORDS as an inline-color record: the values of
   KEYS, fields or paths of the INLINE-RECORD manifest, or with no KEYS the
   whole record as a plist. The constants and reserved bits of what is read
   are checked."
  `(unmarshal inline-record ,records (:at (%record-start ,index)) ,@keys))

(defmacro read-inline-record* (records index &rest keys)
  "As READ-INLINE-RECORD, but unchecked, for the paths that draw
   (LEXTER-D130)."
  `(unmarshal inline-record ,records (:at (%record-start ,index) :check nil) ,@keys))

(defmacro write-tile-record (records index &rest fields)
  "Write record INDEX of RECORDS as a tile record of FIELDS, the fields and
   values of the TILE-RECORD manifest; a field not given takes its default,
   zero. A tile field's value is a literal list of its fields, as
   :BOTTOM (:TILE n :FLIP-H 1)."
  `(marshal tile-record ,records (:at (%record-start ,index)) ,@fields))

(defmacro patch-tile-record (records index &rest fields)
  "Write only FIELDS into record INDEX of RECORDS, a tile record, leaving its
   other fields as they are."
  `(marshal tile-record ,records (:at (%record-start ,index) :patch t) ,@fields))

(defmacro read-tile-record (records index &rest keys)
  "Read record INDEX of RECORDS as a tile record: the values of KEYS, fields
   or paths of the TILE-RECORD manifest, or with no KEYS the whole record as a
   plist. The constants and reserved bits of what is read are checked."
  `(unmarshal tile-record ,records (:at (%record-start ,index)) ,@keys))

(defmacro read-tile-record* (records index &rest keys)
  "As READ-TILE-RECORD, but unchecked, for the paths that draw (LEXTER-D130)."
  `(unmarshal tile-record ,records (:at (%record-start ,index) :check nil) ,@keys))

(defmacro read-record-common (records index &rest keys)
  "Read the values of KEYS, fields of the RECORD-COMMON manifest, from the
   first eight bytes of record INDEX of RECORDS, whatever its format."
  `(unmarshal record-common ,records (:at (%record-start ,index)) ,@keys))

(defmacro patch-record-common (records index &rest fields)
  "Write only FIELDS of the RECORD-COMMON manifest into record INDEX of
   RECORDS, whatever its format, leaving the rest of the record as it is."
  `(marshal record-common ,records (:at (%record-start ,index) :patch t) ,@fields))

(defmacro read-plain-record* (records index &rest keys)
  "As READ-PLAIN-RECORD, but unchecked: the constants and reserved bits of
   what is read are not checked, as the paths that draw read a record
   (LEXTER-D130)."
  `(unmarshal plain-record ,records (:at (%record-start ,index) :check nil) ,@keys))

(defmacro read-record-common* (records index &rest keys)
  "As READ-RECORD-COMMON, but unchecked, for the paths that draw (LEXTER-D130)."
  `(unmarshal record-common ,records (:at (%record-start ,index) :check nil) ,@keys))

(defun record-format (records index)
  "The format of record INDEX of RECORDS: a keyword of RECORD-FORMAT, or the
   integer of a format byte that names none (LEXTER-D82)."
  (read-record-common records index :format))

(defun glyph-format-p (format)
  "True when FORMAT, a keyword of RECORD-FORMAT, is a glyph format that is
   built: plain, inline colors, or tiles (LEXTER-D82, LEXTER-D91)."
  (member format '(:plain :inline-colors :tiles)))

(defun format-glyph-words (format)
  "The glyph words of a record of FORMAT, a glyph format that is built."
  (ecase format
    (:plain +plain-glyph-words+)
    ((:inline-colors :tiles) +inline-glyph-words+)))

(defun inline-colors-of (records index)
  "The colors of slots 0-3 of record INDEX of RECORDS, an inline-color
   record, each as an integer #xRRGGBB."
  (flet ((rgb (r g b) (logior (ash r 16) (ash g 8) b)))
    (multiple-value-bind (r0 g0 b0 r1 g1 b1 r2 g2 b2 r3 g3 b3)
        (read-inline-record* records index (:c0 :red) (:c0 :green) (:c0 :blue)
                             (:c1 :red) (:c1 :green) (:c1 :blue)
                             (:c2 :red) (:c2 :green) (:c2 :blue)
                             (:c3 :red) (:c3 :green) (:c3 :blue))
      (values (rgb r0 g0 b0) (rgb r1 g1 b1) (rgb r2 g2 b2) (rgb r3 g3 b3)))))

(defun records-cycle-p (records)
  "True when any record of RECORDS is of the tile format with a color cycle:
   its cycle fields or its grouping bit, bits 26-30 of its header word, not
   all zero (LEXTER-D95)."
  (declare (type (simple-array (unsigned-byte 8) (*)) records))
  (loop :for start :from 0 :below (length records) :by +record-bytes+
        :thereis (and (= 4 (aref records start))
                      (plusp (ldb (byte 5 2) (aref records (+ start 7)))))))

(defun copy-records (from from-index to to-index count)
  "Copy COUNT records of FROM, from record FROM-INDEX, into TO at TO-INDEX."
  (replace to from :start1 (%record-start to-index)
                   :start2 (%record-start from-index)
                   :end2 (%record-start (+ from-index count))))

(defun clear-records (records start count)
  "Make COUNT records of RECORDS, from record START, records of zeros."
  (fill records 0 :start (%record-start start) :end (%record-start (+ start count))))

;;; --------------------------------------------------------------------------
;;; Glyph words by number
;;; --------------------------------------------------------------------------

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun %glyph-key (n)
    (intern (format nil "G~D" n) :keyword)))

(defmacro %case-glyph-word (i (key &key (from 0) (words '+plain-glyph-words+)) form)
  "FORM for glyph word I of a record, known when the code runs, with KEY
   standing in FORM for the word's field, :G0 onwards, for the format's
   WORDS glyph words; from glyph FROM, as 1 for a field only a mask has,
   since glyph 0 is always a layer."
  `(ecase ,i
     ,@(loop :for n :from from :below (symbol-value words)
             :collect `(,n ,(subst (%glyph-key n) key form)))))

(defmacro %by-glyph-format ((records index i key &key (from 0)) plain-form inline-form)
  "PLAIN-FORM or INLINE-FORM, as record INDEX of RECORDS is a plain or an
   inline-color record, for its glyph word I, KEY standing for the word's
   field as in %CASE-GLYPH-WORD. A tile record's glyph words are read as
   INLINE-FORM is, its reader in place of the inline-color record's: words
   2-4 hold glyphs 0-2 in all three formats that have three."
  `(case (record-format ,records ,index)
     (:inline-colors
      (%case-glyph-word ,i (,key :from ,from :words +inline-glyph-words+) ,inline-form))
     (:tiles
      (%case-glyph-word ,i (,key :from ,from :words +inline-glyph-words+)
        ,(%tile-form inline-form)))
     (t (%case-glyph-word ,i (,key :from ,from) ,plain-form))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun %tile-form (form)
    "FORM, an inline-color record's reader or patcher, made the tile record's."
    (sublis '((read-inline-record . read-tile-record)
              (patch-inline-record . patch-tile-record)
              (read-inline-record* . read-tile-record*))
            form)))

(defun record-glyph (records index i)
  "The atlas position of glyph I of record INDEX of RECORDS, a record of a
   glyph format."
  (%by-glyph-format (records index i word)
    (read-plain-record records index (word :glyph))
    (read-inline-record records index (word :glyph))))

(defun (setf record-glyph) (glyph records index i)
  (%by-glyph-format (records index i word)
    (patch-plain-record records index (word :glyph) glyph)
    (patch-inline-record records index (word :glyph) glyph))
  glyph)

(defun record-ink-slot (records index i)
  "The ink slot of glyph I of record INDEX of RECORDS, a record of a glyph
   format; glyph I must be a layer, as a mask has none."
  (%by-glyph-format (records index i word)
    (read-plain-record records index (word :ink-slot))
    (read-inline-record records index (word :ink-slot))))

(defun (setf record-ink-slot) (slot records index i)
  (%by-glyph-format (records index i word)
    (patch-plain-record records index (word :ink-slot) slot)
    (patch-inline-record records index (word :ink-slot) slot))
  slot)

(defun record-selector (records index i)
  "The selector of glyph I of record INDEX of RECORDS, a record of a glyph
   format: 0 when its glyph's inked pixels cover, or cut, and 1 when its
   uninked pixels do."
  (%by-glyph-format (records index i word)
    (read-plain-record records index (word :selector))
    (read-inline-record records index (word :selector))))

(defun (setf record-selector) (selector records index i)
  (%by-glyph-format (records index i word)
    (patch-plain-record records index (word :selector) selector)
    (patch-inline-record records index (word :selector) selector))
  selector)

(defun record-mask (records index i)
  "The operation and the reach field of glyph I of record INDEX of RECORDS, a
   record of a glyph format; glyph I must be a mask, as glyph 0 never is."
  (%by-glyph-format (records index i word :from 1)
    (read-plain-record records index (word :operation) (word :reach))
    (read-inline-record records index (word :operation) (word :reach))))

(defun read-glyph-word* (records index i mask-p &optional (format :plain))
  "The fields of glyph word I of record INDEX of RECORDS, a record of FORMAT,
   a glyph format, read unchecked, for the paths that draw (LEXTER-D130): for
   a layer, MASK-P false, its atlas position, selector, and ink slot; for a
   mask, its atlas position, selector, operation, and reach field."
  (case format
    (:inline-colors
      (if mask-p
          (%case-glyph-word i (word :from 1 :words +inline-glyph-words+)
            (read-inline-record* records index (word :glyph) (word :selector)
                                 (word :operation) (word :reach)))
          (%case-glyph-word i (word :words +inline-glyph-words+)
            (read-inline-record* records index (word :glyph) (word :selector) (word :ink-slot)))))
    (:tiles
      (if mask-p
          (%case-glyph-word i (word :from 1 :words +inline-glyph-words+)
            (read-tile-record* records index (word :glyph) (word :selector)
                               (word :operation) (word :reach)))
          (%case-glyph-word i (word :words +inline-glyph-words+)
            (read-tile-record* records index (word :glyph) (word :selector) (word :ink-slot)))))
    (t
      (if mask-p
          (%case-glyph-word i (word :from 1)
            (read-plain-record* records index (word :glyph) (word :selector)
                                (word :operation) (word :reach)))
          (%case-glyph-word i (word)
            (read-plain-record* records index (word :glyph) (word :selector) (word :ink-slot)))))))

(defun record-type-bits (records index)
  "The glyph count of record INDEX of RECORDS, a record of a glyph format, and
   its type bits as an integer whose bit I-1 is set when glyph I is a mask."
  (%type-bits records index))

(defun %type-bits (records index)
  "The glyph count of record INDEX of RECORDS, and its type bits as an integer
   whose bit I-1 is set when glyph I is a mask: byte 1 of every glyph format
   (LEXTER-D83)."
  (let ((structure (read-record-common* records index :structure)))
    (values (ldb (byte 3 0) structure) (ldb (byte 5 3) structure))))

(defun record-layer-p (records index i)
  "True when glyph I of record INDEX of RECORDS, a record of a glyph format,
   is a layer: glyph 0 always, and another when its type bit is 0
   (LEXTER-D83)."
  (or (zerop i)
      (not (logbitp (1- i) (nth-value 1 (%type-bits records index))))))

(defun record-topmost-layer (records index)
  "The number of the last layer among the glyphs in use of record INDEX of
   RECORDS, a record of a glyph format, the one whose ink slot a covered
   pixel takes when every layer covers it; or NIL when it has no glyphs, or
   is of a format that has none."
  (let ((format (record-format records index)))
    (when (glyph-format-p format)
      (multiple-value-bind (n types) (%type-bits records index)
        (loop :for i :from (1- (min n (format-glyph-words format))) :downto 0
              :when (or (zerop i) (not (logbitp (1- i) types)))
                :return i)))))

;;; --------------------------------------------------------------------------
;;; Invariants that span fields
;;; --------------------------------------------------------------------------

(defun record-invariant-violations (records index)
  "The invariants that record INDEX of RECORDS breaks, as a list of keywords,
   empty when it keeps them all (LEXTER-0016, Invariants of a record):
   :FORMAT, a format other than plain, inline colors, or tiles, the only ones
   built;
   :RESERVED-BITS, a reserved bit set; :GLYPH-COUNT, more glyphs than the
   format's glyph words; :UNUSED-TYPE-BITS and :UNUSED-GLYPH-WORDS, a type bit
   or a glyph word in use beyond the glyph count; :REACH, a mask that reaches
   more layers than lie before it; :RIGHT-HALF, a right-half bit without the
   wide bit; :MAGNIFIED-HALF, a magnified half without a line size; and, in a
   tile record, :TILE-FLIPS, tile 0, no tile, with a flip bit set
   (LEXTER-D91). An inline-color record's payload is wholly defined, and has
   nothing to break."
  (let ((format (record-format records index)))
    (unless (glyph-format-p format)
      (return-from record-invariant-violations (list :format)))
    (let ((violations '())
          (start (%record-start index))
          (words (format-glyph-words format)))
      (handler-case (ecase format
                      (:plain (read-plain-record records index))
                      (:inline-colors (read-inline-record records index))
                      (:tiles (read-tile-record records index)))
        (manifest-check-failed ()
          (push :reserved-bits violations)))
      (when (eq format :tiles)
        (multiple-value-bind (bottom bottom-h bottom-v top top-h top-v)
            (read-tile-record* records index (:bottom :tile) (:bottom :flip-h) (:bottom :flip-v)
                               (:top :tile) (:top :flip-h) (:top :flip-v))
          (when (or (and (zerop bottom) (plusp (+ bottom-h bottom-v)))
                    (and (zerop top) (plusp (+ top-h top-v))))
            (push :tile-flips violations))))
      (multiple-value-bind (n types) (%type-bits records index)
        (when (> n words)
          (push :glyph-count violations))
        (let ((n (min n words))
              (layers 0))
          (when (plusp (ldb (byte 5 (max 0 (1- n))) types))
            (push :unused-type-bits violations))
          (loop :for i :from n :below words
                :for word := (+ start 8 (* 4 i))
                :unless (every #'zerop (subseq records word (+ word 4)))
                  :do (push :unused-glyph-words violations)
                      (return))
          (dotimes (i n)
            (if (or (zerop i) (not (logbitp (1- i) types)))
                (incf layers)
                (let ((reach (ldb (byte 3 3) (aref records (+ start 8 (* 4 i) 3)))))
                  (when (> (1+ reach) layers)
                    (push :reach violations)))))))
      (multiple-value-bind (wide right-half line-size magnified-half)
          (unmarshal record-common records (:at start :check nil)
                     :wide :right-half :line-size :magnified-half)
        (when (and (= right-half 1) (= wide 0))
          (push :right-half violations))
        (when (and (= magnified-half 1) (= line-size 0))
          (push :magnified-half violations)))
      (nreverse violations))))

(defun half-pair-violations (records left &key (wide-first-column-p (constantly nil)))
  "The invariants that records LEFT and LEFT + 1 of RECORDS, the two halves of
   a double-width glyph, break, as a list of keywords (LEXTER-D126): :LEFT-HALF
   or :RIGHT-HALF, a half without the wide bit, or with the wrong right-half
   bit; :STRUCTURE, halves of different glyph counts or type bits; and
   :COLUMNS, a glyph word of the left half naming the first column of a wide
   glyph, by WIDE-FIRST-COLUMN-P of its atlas position, where the same word of
   the right half does not name the second."
  (let ((violations '()))
    (multiple-value-bind (wide right-half structure)
        (read-record-common records left :wide :right-half :structure)
      (unless (and (= wide 1) (= right-half 0))
        (push :left-half violations))
      (multiple-value-bind (wide right-half right-structure)
          (read-record-common records (1+ left) :wide :right-half :structure)
        (unless (and (= wide 1) (= right-half 1))
          (push :right-half violations))
        (if (/= structure right-structure)
            (push :structure violations)
            (dotimes (i (min (ldb (byte 3 0) structure)
                             (let ((format (record-format records left)))
                               (if (glyph-format-p format) (format-glyph-words format) 0))))
              (let ((glyph (record-glyph records left i)))
                (when (and (funcall wide-first-column-p glyph)
                           (/= (record-glyph records (1+ left) i) (1+ glyph)))
                  (push :columns violations)
                  (return)))))))
    (nreverse violations)))

;;; --------------------------------------------------------------------------
;;; Checks in debugging builds
;;; --------------------------------------------------------------------------

(defvar *check-records* #+lexter-debug t #-lexter-debug nil
  "True in debugging builds, those compiled with the :LEXTER-DEBUG feature:
   the API then asserts the invariants of every record it writes
   (LEXTER-D130). A test may bind it to check the records of a build without
   the feature.")

(defun check-record (records index &key pair (wide-first-column-p (constantly nil)))
  "Signal an error naming the invariants that record INDEX of RECORDS breaks,
   and, when PAIR, that it and the record after it break as the two halves of
   a double-width glyph, by WIDE-FIRST-COLUMN-P as HALF-PAIR-VIOLATIONS takes
   it. Return INDEX when they keep them all."
  (let ((violations (append (record-invariant-violations records index)
                            (and pair
                                 (append (record-invariant-violations records (1+ index))
                                         (half-pair-violations
                                          records index
                                          :wide-first-column-p wide-first-column-p))))))
    (when violations
      (error "Record ~d breaks the invariants of a record: ~{~(~a~)~^, ~}."
             index violations))
    index))

;;; --------------------------------------------------------------------------
;;; Text cells
;;; --------------------------------------------------------------------------

(deftype text-array ()
  "An array of text cells, 8 bytes each, row by row (LEXTER-D127)."
  '(simple-array (unsigned-byte 8) (*)))

(defun make-text-array (count)
  "A fresh array of COUNT text cells, each of zeros."
  (make-array (* count +text-cell-bytes+) :element-type '(unsigned-byte 8)
                                          :initial-element 0))

(defun text-array-count (cells)
  "The number of text cells CELLS holds."
  (floor (length cells) +text-cell-bytes+))

(declaim (inline %text-cell-start))
(defun %text-cell-start (index)
  (* index +text-cell-bytes+))

(defmacro write-text-cell (cells index &rest fields)
  "Write text cell INDEX of CELLS from FIELDS, the fields and values of the
   TEXT-CELL manifest; a field not given takes its default, zero."
  `(marshal text-cell ,cells (:at (%text-cell-start ,index)) ,@fields))

(defmacro patch-text-cell (cells index &rest fields)
  "Write only FIELDS into text cell INDEX of CELLS."
  `(marshal text-cell ,cells (:at (%text-cell-start ,index) :patch t) ,@fields))

(defmacro read-text-cell (cells index &rest keys)
  "Read the values of KEYS, fields of the TEXT-CELL manifest, from text cell
   INDEX of CELLS, or with no KEYS the whole cell as a plist."
  `(unmarshal text-cell ,cells (:at (%text-cell-start ,index)) ,@keys))

(defun text-cell-continuation-p (cells index)
  "True when text cell INDEX of CELLS is covered by the character before it."
  (= (read-text-cell cells index :content) +continuation-marker+))

(defun copy-text-cells (from from-index to to-index count)
  "Copy COUNT text cells of FROM, from cell FROM-INDEX, into TO at TO-INDEX."
  (replace to from :start1 (%text-cell-start to-index)
                   :start2 (%text-cell-start from-index)
                   :end2 (%text-cell-start (+ from-index count))))

(defun clear-text-cells (cells start count)
  "Make COUNT text cells of CELLS, from cell START, cells of zeros: empty, in
   style 0."
  (fill cells 0 :start (%text-cell-start start) :end (%text-cell-start (+ start count))))

;;; --------------------------------------------------------------------------
;;; Terminal rows
;;; --------------------------------------------------------------------------

(defun make-terminal-row-array (count)
  "A fresh array of COUNT terminal rows, each of zeros: not wrapped, in no
   prompt zone, and of single size."
  (make-array count :element-type '(unsigned-byte 8) :initial-element 0))

(defmacro write-terminal-row (rows index &rest fields)
  "Write terminal row INDEX of ROWS from FIELDS, the fields and values of the
   TERMINAL-ROW manifest; a field not given takes its default, zero."
  `(marshal terminal-row ,rows (:at ,index) ,@fields))

(defmacro patch-terminal-row (rows index &rest fields)
  "Write only FIELDS into terminal row INDEX of ROWS."
  `(marshal terminal-row ,rows (:at ,index :patch t) ,@fields))

(defmacro read-terminal-row (rows index &rest keys)
  "Read the values of KEYS, fields of the TERMINAL-ROW manifest, from terminal
   row INDEX of ROWS."
  `(unmarshal terminal-row ,rows (:at ,index) ,@keys))

;;; --------------------------------------------------------------------------
;;; Texels
;;; --------------------------------------------------------------------------

(declaim (inline write-swatch-texel read-swatch-texel
                 write-palette-texel read-palette-texel))

(defun write-swatch-texel (bytes index s0 s1 s2 s3)
  "Write swatch INDEX of BYTES, a swatch store's data, with the palette
   indices S0-S3 of its four slots."
  (declare (type (simple-array (unsigned-byte 8) (*)) bytes))
  (marshal swatch-texel bytes (:at (* index +texel-bytes+))
           :slot-0 s0 :slot-1 s1 :slot-2 s2 :slot-3 s3)
  (values))

(defun read-swatch-texel (bytes index)
  "The palette indices of the four slots of swatch INDEX of BYTES."
  (declare (type (simple-array (unsigned-byte 8) (*)) bytes))
  (unmarshal swatch-texel bytes (:at (* index +texel-bytes+))
             :slot-0 :slot-1 :slot-2 :slot-3))

(defun write-palette-texel (bytes index red green blue &optional (alpha 255))
  "Write entry INDEX of BYTES, a palette, with the color RED, GREEN, BLUE,
   and ALPHA."
  (declare (type (simple-array (unsigned-byte 8) (*)) bytes))
  (marshal palette-texel bytes (:at (* index +texel-bytes+))
           :red red :green green :blue blue :alpha alpha)
  (values))

(defun read-palette-texel (bytes index)
  "The red, green, blue, and alpha bytes of entry INDEX of BYTES, a palette."
  (declare (type (simple-array (unsigned-byte 8) (*)) bytes))
  (unmarshal palette-texel bytes (:at (* index +texel-bytes+))
             :red :green :blue :alpha))

;;; --------------------------------------------------------------------------
;;; Overlay arrays
;;; --------------------------------------------------------------------------
;;;
;;; An overlay array holds instances of 48 bytes, each a record followed by its
;;; placement (LEXTER-D93), as the overlay pass reads them. The record of an
;;; instance is read and written with the record manifests at the instance's
;;; offset; code that takes a record array and an index reads it through a
;;; copy, OVERLAY-RECORD.

(deftype overlay-array ()
  "An array of overlay instances, 48 bytes each, in drawing order."
  '(simple-array (unsigned-byte 8) (*)))

(declaim (inline %overlay-start %placement-start))
(defun %overlay-start (index)
  (* index +overlay-bytes+))

(defun %placement-start (index)
  (+ (%overlay-start index) +record-bytes+))

(defun make-overlay-array (count)
  "A fresh array of COUNT overlay instances, each of zeros: a record of zeros
   placed at cell 0, 0, drawing no background."
  (make-array (* count +overlay-bytes+) :element-type '(unsigned-byte 8)
                                        :initial-element 0))

(defun overlay-array-count (instances)
  "The number of overlay instances INSTANCES holds."
  (floor (length instances) +overlay-bytes+))

(defmacro write-overlay-placement (instances index &rest fields)
  "Write the placement of overlay instance INDEX of INSTANCES with FIELDS, the
   fields of the OVERLAY-PLACEMENT manifest; a field not given takes its
   default."
  `(marshal overlay-placement ,instances (:at (%placement-start ,index)) ,@fields))

(defmacro read-overlay-placement (instances index &rest keys)
  "Read the values of KEYS, fields of the OVERLAY-PLACEMENT manifest, from the
   placement of overlay instance INDEX of INSTANCES, or with no KEYS the whole
   placement as a plist. Its reserved bits and words are checked."
  `(unmarshal overlay-placement ,instances (:at (%placement-start ,index)) ,@keys))

(defun copy-record-to-overlay (records index instances overlay-index)
  "Copy record INDEX of RECORDS into the record of overlay instance
   OVERLAY-INDEX of INSTANCES, leaving its placement as it is."
  (replace instances records
           :start1 (%overlay-start overlay-index)
           :start2 (%record-start index)
           :end2 (%record-start (1+ index)))
  overlay-index)

(defun overlay-record (instances index &optional (into (make-record-array 1)))
  "The record of overlay instance INDEX of INSTANCES, copied into record 0 of
   INTO, a record array, which is returned, so that the record accessors read
   it."
  (replace into instances :start2 (%overlay-start index)
                          :end2 (%placement-start index))
  into)

(defun overlay-invariant-violations (instances index)
  "The invariants that overlay instance INDEX of INSTANCES breaks, as a list
   of keywords: those of its record, as RECORD-INVARIANT-VIOLATIONS gives
   them, and :PLACEMENT-RESERVED, a reserved bit or word of its placement
   set."
  (append (record-invariant-violations (overlay-record instances index) 0)
          (handler-case (progn (read-overlay-placement instances index) '())
            (manifest-check-failed () (list :placement-reserved)))))

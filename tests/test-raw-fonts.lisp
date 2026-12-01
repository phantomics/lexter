;;;; tests/test-raw-fonts.lisp — Raw DOS fonts.
;;;;
;;;; Pure: fonts built in memory as the bytes of a raw DOS font, .F08, .F14,
;;;; or .F16, with no header, read by PARSE-RAW-FONT, and one written to a
;;;; temporary file and loaded by its extension. They cover
;;;; LEXTER-DRAFT-dos-fonts: the glyphs' byte order and height, the VGA's ninth
;;;; column, the code page, the ascent, and the choice of loader.

(in-package #:lexter-tests)
(in-suite raw-fonts)

(defun raw-font-octets (height glyphs)
  "The bytes of a raw font of HEIGHT rows a glyph, every glyph blank but those
of GLYPHS, an alist of bytes and lists of their rows' bytes."
  (let ((octets (make-array (* 256 height) :element-type '(unsigned-byte 8) :initial-element 0)))
    (loop :for (glyph . rows) :in glyphs
          :do (replace octets rows :start1 (* glyph height)))
    octets))

(defun raw-glyph-rows (font codepoint)
  "The rows of FONT's glyph for CODEPOINT, each a string of # for an inked
pixel and . for a blank one."
  (let* ((width (lexter/pcf:bitmap-font-cell-width font))
         (pixels (aref (lexter/pcf:bitmap-font-bitmaps font)
                       (gethash codepoint (lexter/pcf:bitmap-font-encoding font)))))
    (loop :for row :below (lexter/pcf:bitmap-font-cell-height font)
          :collect (coerce (loop :for col :below width
                                 :collect (if (plusp (aref pixels (+ (* row width) col))) #\# #\.))
                           'string))))

(def-test a-raw-font-is-256-glyphs-of-a-byte-a-row-high-bit-left ()
  "LEXTER-DRAFT-dos-fonts: a raw font's bytes are 256 glyphs in order, each a
byte for each of its rows, the high bit its leftmost pixel; it is 8 pixels
wide, and as high as its length divided by 256."
  (let ((font (lexter/pcf:parse-raw-font
               (raw-font-octets 3 '((#x41 #b10000001 #b01000000 #b00000011))))))
    (is (= 8 (lexter/pcf:bitmap-font-cell-width font)))
    (is (= 3 (lexter/pcf:bitmap-font-cell-height font)))
    (is (= 256 (lexter/pcf:bitmap-font-glyph-count font)))
    (is (equal '("#......#" ".#......" "......##") (raw-glyph-rows font #x41)))))

(def-test a-raw-font-of-another-length-is-refused ()
  "LEXTER-DRAFT-dos-fonts: bytes that are not 256 glyphs of 1 to 32 rows each
are not a raw font."
  (dolist (size (list 0 255 (1+ (* 256 16)) (* 256 33)))
    (signals error (lexter/pcf:parse-raw-font
                    (make-array size :element-type '(unsigned-byte 8) :initial-element 0)))))

(def-test the-vga-s-ninth-column-continues-only-line-graphics ()
  "LEXTER-DRAFT-dos-fonts: a raw font loaded 9 pixels wide has the eighth
column copied to the ninth for bytes 0xC0-0xDF, its line graphics, and the
ninth column blank for every other byte."
  (let ((font (lexter/pcf:parse-raw-font
               (raw-font-octets 2 '((#xC4 #xFF #x01) (#xDF #x0F #x00)
                                    (#xBF #xFF #x01) (#xE0 #xFF #x01)))
               :vga-9 t)))
    (is (= 9 (lexter/pcf:bitmap-font-cell-width font)))
    (is (equal '("#########" ".......##") (raw-glyph-rows font #x2500)))
    (is (equal '("....#####" ".........") (raw-glyph-rows font #x2580)))
    (is (equal '("########." ".......#.") (raw-glyph-rows font #x2510)))
    (is (equal '("########." ".......#.") (raw-glyph-rows font #x03B1)))))

(def-test a-raw-font-s-bytes-are-mapped-by-its-code-page ()
  "LEXTER-DRAFT-dos-fonts: each byte's glyph is drawn for the codepoint the
code page gives it, by default code page 437's, so that byte 1 is the white
smiling face and byte 0xC4 the light horizontal line; a byte the table maps
to 0 has no codepoint, and another table maps the bytes as it says."
  (let ((font (lexter/pcf:parse-raw-font (raw-font-octets 1 '()))))
    (is (= 1 (gethash #x263A (lexter/pcf:bitmap-font-encoding font))))
    (is (= #xC4 (gethash #x2500 (lexter/pcf:bitmap-font-encoding font))))
    (is (= 255 (hash-table-count (lexter/pcf:bitmap-font-encoding font))))
    (is (null (gethash 0 (lexter/pcf:bitmap-font-encoding font)))))
  (let* ((table (let ((a (make-array 256 :element-type '(unsigned-byte 32))))
                  (dotimes (i 256 a) (setf (aref a i) (+ #x400 i)))))
         (font (lexter/pcf:parse-raw-font (raw-font-octets 1 '()) :encoding-table table)))
    (is (= 0 (gethash #x400 (lexter/pcf:bitmap-font-encoding font))))
    (is (= 256 (hash-table-count (lexter/pcf:bitmap-font-encoding font))))))

(def-test a-raw-font-s-ascent-is-one-past-its-h ()
  "LEXTER-DRAFT-dos-fonts: a raw font, which has no metrics, takes as its
ascent one past the last inked row of its H, byte 0x48, or its height less 2
when its H has no ink."
  (is (= 5 (lexter/pcf:bitmap-font-ascent
            (lexter/pcf:parse-raw-font
             (raw-font-octets 8 '((#x48 #x66 #x66 #x7E #x66 #x66 0 0 0)))))))
  (is (= 6 (lexter/pcf:bitmap-font-ascent (lexter/pcf:parse-raw-font (raw-font-octets 8 '()))))))

(def-test a-raw-font-packs-into-an-atlas-at-its-codepoints ()
  "LEXTER-DRAFT-dos-fonts: a raw font packed into an atlas gives each
codepoint of its code page the glyph of its byte."
  (let* ((font (lexter/pcf:parse-raw-font (raw-font-octets 2 '((#xC4 #xFF #x00)))))
         (atlas (lexter/atlas:pack-atlas (list font) :cols 16)))
    (is (= 8 (lexter/atlas:atlas-cell-width atlas)))
    (is (equalp (aref (lexter/pcf:bitmap-font-bitmaps font) #xC4)
                (lexter/atlas:glyph-pixels atlas (glyph atlas #x2500))))))

(def-test a-font-is-loaded-by-its-extension ()
  "LEXTER-DRAFT-dos-fonts: a path whose extension is .F and digits, gzipped
or not, names a raw DOS font, and LOAD-FONT loads one written to a file as
such, with the keys it is given; .pcf and .bdf name the other formats."
  (dolist (path '("VGA8.F16" "tosh-sat.f08" "dir/EGA.F14.gz" "#p/x/Y.F16"))
    (is-true (lexter/pcf:raw-font-path-p path) "~a" path))
  (dolist (path '("terminus.pcf" "zpix.bdf" "unifont.pcf.gz" "X.F" "X.FON" "F16"))
    (is-false (lexter/pcf:raw-font-path-p path) "~a" path))
  (uiop:with-temporary-file (:stream out :pathname path :type "F16" :direction :output
                             :element-type '(unsigned-byte 8))
    (write-sequence (raw-font-octets 16 '((#xC4 0 0 0 0 0 0 0 0 #xFF))) out)
    (finish-output out)
    (let ((font (lexter/pcf:load-font path :vga-9 t)))
      (is (= 9 (lexter/pcf:bitmap-font-cell-width font)))
      (is (= 16 (lexter/pcf:bitmap-font-cell-height font)))
      (is (equal "#########" (nth 8 (raw-glyph-rows font #x2500)))))))

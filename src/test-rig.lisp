;;;; Screenshot-based test rig for Lexter.
;;;;
;;;; Two phases:
;;;;
;;;;   Authoring (interactive, one-time): on a live recording terminal, capture
;;;;   the raw host->terminal byte stream and the rendered pixels, then write the
;;;;   bytes to a framed ".ptyb" blob and print its 64-bit pixel checksum.
;;;;
;;;;   Testing (automated, deterministic): build a single headless terminal from
;;;;   a durable config, replay each blob through it, capture pixels, and assert
;;;;   the checksum matches an inline literal. Lexter's bitmap-font + nearest
;;;;   sampling renderer is pixel-deterministic, so exact-checksum comparison is
;;;;   sound (unlike vector-font terminals, which need tolerance comparison).
;;;;
;;;;   Beside each pixel checksum, a fixture has a cell checksum: of the
;;;;   composed grid's records, normalised, and the palettes they draw in
;;;;   (LEXTER-D108). It needs no GL, so a terminal without a window computes
;;;;   it on any machine; a changed cell checksum places a failure before the
;;;;   renderer, a changed pixel checksum alone in or after it.
;;;;
;;;; Blob format (".ptyb"):
;;;;   bytes 0-3  magic  "PTYB" (#x50 #x54 #x59 #x42)
;;;;   byte  4    version (currently 1)
;;;;   bytes 5-8  payload length, big-endian u32
;;;;   bytes 9..  payload (the raw recorded byte stream)

(defpackage #:lexter/test
  (:use #:cl #:lexter/unix-term #:lexter/vt-handler)
  (:export ;; Checksum
           #:fnv1a-64
           #:cell-checksum
           #:terminal-cell-checksum
           ;; Blob API
           #:write-blob
           #:read-blob
           #:default-blob-writer
           ;; Authoring
           #:dump-terminal
           #:print-terminal-config
           ;; Testing
           #:with-terminal-test-config
           #:test-pixels
           #:test-cells
           #:replay-blob
           #:replay-cells
           #:renderer-description
           #:*test-terminal*
           ;; The GPU's stores
           #:check-gpu-stores
           #:check-integer-texture-buffers
           ;; Glyph pixels without GL (LEXTER-0030)
           #:check-glyph-pixels
           ;; The GPU against the CPU renderer (LEXTER-D130, LEXTER-D191)
           #:first-difference
           #:check-record-drawing
           ;; The demo's presenter (LEXTER-D192)
           #:check-presenter))

(in-package #:lexter/test)

;;; --------------------------------------------------------------------------
;;; Pixel checksum (FNV-1a, 64-bit)
;;; --------------------------------------------------------------------------

(defconstant +fnv64-offset+ 14695981039346656037)
(defconstant +fnv64-prime+  1099511628211)
(defconstant +u64-mask+     #xFFFFFFFFFFFFFFFF)

(defun fnv1a-64 (pixels)
  "Compute a deterministic 64-bit FNV-1a hash over the bytes of PIXELS, an
   (unsigned-byte 8) array of any rank (e.g. the (H W 3) result of
   TERMINAL-CAPTURE). Chosen over SXHASH for cross-implementation stability and
   over crypto hashes for speed; any pixel difference flips the result."
  (let ((hash +fnv64-offset+)
        (flat (make-array (array-total-size pixels)
                          :element-type '(unsigned-byte 8)
                          :displaced-to pixels)))
    (declare (type (unsigned-byte 64) hash))
    (loop :for b :across flat
          :do (setf hash (logand (* (logxor hash b) +fnv64-prime+) +u64-mask+)))
    hash))

;;; --------------------------------------------------------------------------
;;; Cell checksum (LEXTER-D108)
;;; --------------------------------------------------------------------------

(defun %plain-glyph-fields (word)
  "The fields of WORD, a glyph word's plist, as integers: its atlas position,
   its selector, and its ink slot, or its operation and reach."
  (list* (getf word :glyph) (getf word :selector)
         (if (getf word :operation)
             (list (position (getf word :operation)
                             '(:union :intersection :exclusion :mask-less-coverage))
                   (getf word :reach))
             (list (getf word :ink-slot)))))

(defun %record-fields (records index store)
  "The fields of record INDEX of RECORDS that its format defines, as a list of
   integers, read without their reserved bits: the format byte, the drawing
   flags, the palette and background slots, the four palette indices its
   swatch resolves to in STORE in place of the swatch, and for the plain and
   inline-colour formats the glyphs in use, with the type bits of those
   alone, and for the inline-colour format its four colours (LEXTER-D82)."
  (let* ((start (* index lexter/manifests:+record-bytes+))
         (common (specops:unmarshal lexter/manifests::record-common records
                                    (:at start :check nil)))
         ;; The format byte, the record's first in every format (LEXTER-D81)
         (fields (list (aref records start)
                       (getf common :wide) (getf common :right-half) (getf common :blink)
                       (getf common :line-size) (getf common :magnified-half)
                       (getf common :palette-slot) (getf common :background-slot))))
    (setf fields (append fields (multiple-value-list
                                 (lexter/swatches:store-swatch store (getf common :swatch)))))
    (if (eq (getf common :format) :plain)
        (let* ((plain (specops:unmarshal lexter/manifests::plain-record records
                                         (:at start :check nil)))
               (n (min (getf plain :glyph-count) lexter/manifests:+plain-glyph-words+)))
          (append fields
                  (list n)
                  (loop :for i :from 1 :below n
                        :collect (getf plain (intern (format nil "TYPE-~d" i) :keyword)))
                  (loop :for i :below n
                        :append (%plain-glyph-fields
                                 (getf plain (intern (format nil "G~d" i) :keyword))))))
        (if (eq (getf common :format) :inline-colours)
            ;; The glyphs in use, and the four colours of the payload
            ;; (LEXTER-D82)
            (let* ((record (specops:unmarshal lexter/manifests::inline-record records
                                              (:at start :check nil)))
                   (n (min (getf record :glyph-count) lexter/manifests:+inline-glyph-words+)))
              (append fields
                      (list n)
                      (loop :for i :from 1 :below n
                            :collect (getf record (intern (format nil "TYPE-~d" i) :keyword)))
                      (loop :for i :below n
                            :append (%plain-glyph-fields
                                     (getf record (intern (format nil "G~d" i) :keyword))))
                      (multiple-value-list
                       (lexter/manifests:inline-colours-of records index))))
            ;; No other format is built: its structure and parameters, as they are
            (append fields (list (getf common :structure) (getf common :parameters)
                                 (getf common :format-flags) (getf common :colour-parameters)))))))

(defun cell-checksum (grid store palettes
                      &key (palette-slots lexter/swatches:+default-palette-slots+) overlays)
  "A 64-bit FNV-1a checksum of GRID's records, normalised, the instances of
   OVERLAYS, an overlay list drawn over it, and the palettes they draw in
   (LEXTER-D108). Each record contributes the fields its format
   defines, so reserved bits, unused glyph words, and the type bits beyond
   the glyph count count as zero, and its swatch the four palette indices it
   resolves to in STORE, so the order of interning does not count. Glyphs
   stay atlas positions. Then the overlay list contributes its count, and each
   instance its record's fields, normalised as a record's, and its placement:
   its position, its unit, and whether it draws its background. Then each
   palette slot a record or an instance draws in, a slot
   beyond the PALETTE-SLOTS of the store being slot 0, contributes its number
   and the palette PALETTES, an alist of slots and palettes, gives it, or a
   mark that it has none. Every integer is hashed as four little-endian
   bytes."
  (let ((hash +fnv64-offset+)
        (records (lexter/grid:display-grid-records grid))
        (slots '()))
    (declare (type (unsigned-byte 64) hash))
    (flet ((add (n)
             (dotimes (k 4)
               (setf hash (logand (* (logxor hash (ldb (byte 8 (* 8 k)) n)) +fnv64-prime+)
                                  +u64-mask+)))))
      (add (lexter/grid:display-grid-cols grid))
      (add (lexter/grid:display-grid-rows grid))
      (flet ((add-record (records index)
               (let ((slot (lexter/manifests:read-record-common records index :palette-slot)))
                 (pushnew (if (< slot palette-slots) slot 0) slots))
               (mapc #'add (%record-fields records index store))))
        (dotimes (index (lexter/manifests:record-array-count records))
          (add-record records index))
        (let ((count (if overlays (lexter/overlays:overlay-list-count overlays) 0))
              (copy (lexter/manifests:make-record-array 1)))
          (add count)
          (dotimes (i count)
            (let ((instances (lexter/overlays:overlay-list-instances overlays)))
              (add-record (lexter/manifests:overlay-record instances i copy) 0)
              (destructuring-bind (&key (x 0) (y 0) (unit :cells) (draws-background 0))
                  (lexter/manifests:read-overlay-placement instances i)
                (add (ldb (byte 32 0) x))
                (add (ldb (byte 32 0) y))
                (add (if (eq unit :cells) 0 1))
                (add draws-background))))))
      (dolist (slot (sort slots #'<))
        (add slot)
        (let ((palette (cdr (assoc slot palettes))))
          (add (if palette 1 0))
          (when palette
            (loop :for b :across palette :do (add b))))))
    hash))

(defun terminal-cell-checksum (term)
  "The cell checksum of TERM's composed grid, in its compositor's swatch store
   and palettes (CELL-CHECKSUM). Run after composing, as capture does."
  (let ((comp (unix-terminal-compositor term)))
    (cell-checksum (lexter/panes:compositor-display comp)
                   (lexter/panes:compositor-swatch-store comp)
                   (lexter/panes:compositor-palettes comp)
                   :palette-slots (lexter/swatches:palette-slot-count
                                   (lexter/panes:compositor-palette-slots comp))
                   :overlays (lexter/panes:compositor-overlays comp))))

;;; --------------------------------------------------------------------------
;;; Blob framing
;;; --------------------------------------------------------------------------

(defparameter +blob-magic+ #(#x50 #x54 #x59 #x42) "ASCII \"PTYB\".")
(defparameter +blob-version+ 1)

(defun %frame-blob (payload)
  "Return a fresh (unsigned-byte 8) vector: magic + version + length + PAYLOAD."
  (let* ((n   (length payload))
         (out (make-array (+ 9 n) :element-type '(unsigned-byte 8))))
    (replace out +blob-magic+)
    (setf (aref out 4) +blob-version+
          (aref out 5) (ldb (byte 8 24) n)
          (aref out 6) (ldb (byte 8 16) n)
          (aref out 7) (ldb (byte 8 8) n)
          (aref out 8) (ldb (byte 8 0) n))
    (replace out payload :start1 9)
    out))

(defun %unframe-blob (raw source)
  "Validate the framed RAW bytes and return the payload. SOURCE names the origin
   for error messages."
  (when (< (length raw) 9)
    (error "Blob ~a is truncated (~d bytes, need >= 9)." source (length raw)))
  (unless (loop :for i :below 4 :always (= (aref raw i) (aref +blob-magic+ i)))
    (error "Blob ~a has a bad magic header (expected PTYB)." source))
  (let ((version (aref raw 4)))
    (unless (= version +blob-version+)
      (error "Blob ~a has unsupported version ~d (expected ~d)."
             source version +blob-version+)))
  (let ((len (logior (ash (aref raw 5) 24) (ash (aref raw 6) 16)
                     (ash (aref raw 7) 8)  (aref raw 8))))
    (unless (= (length raw) (+ 9 len))
      (error "Blob ~a length mismatch: header says ~d payload bytes, file has ~d."
             source len (- (length raw) 9)))
    (subseq raw 9)))

(defun default-blob-writer (bytes &key name checksum)
  "Default blob handler: write a framed \"<NAME>.ptyb\" file holding BYTES.
   Returns the pathname string. CHECKSUM is accepted (and ignored) so custom
   handlers may share this signature."
  (declare (ignore checksum))
  (let ((path (format nil "~a.ptyb" name))
        (framed (%frame-blob bytes)))
    (with-open-file (s path :direction :output
                           :element-type '(unsigned-byte 8)
                           :if-exists :supersede
                           :if-does-not-exist :create)
      (write-sequence framed s))
    path))

(defun write-blob (bytes path)
  "Write BYTES as a framed .ptyb blob to PATH. Returns PATH."
  (with-open-file (s path :direction :output
                         :element-type '(unsigned-byte 8)
                         :if-exists :supersede
                         :if-does-not-exist :create)
    (write-sequence (%frame-blob bytes) s))
  path)

(defun read-blob (path)
  "Read the framed .ptyb blob at PATH and return its payload as a simple
   (unsigned-byte 8) vector. Signals an error on a bad/truncated frame."
  (with-open-file (s path :direction :input :element-type '(unsigned-byte 8))
    (let ((raw (make-array (file-length s) :element-type '(unsigned-byte 8))))
      (read-sequence raw s)
      (%unframe-blob raw path))))

;;; --------------------------------------------------------------------------
;;; Authoring
;;; --------------------------------------------------------------------------

(defun print-terminal-config (term &optional (stream *standard-output*))
  "Print TERM's durable test config as a paste-ready plist for the head of a
   WITH-TERMINAL-TEST-CONFIG form. Returns the config plist."
  (let ((cfg (terminal-config-plist term)))
    (format stream "~&~s~%" cfg)
    cfg))

(defun %pixel-dims (pixels)
  "Return (values height width channels) for an (H W C) capture array."
  (values (array-dimension pixels 0)
          (array-dimension pixels 1)
          (if (= (array-rank pixels) 3) (array-dimension pixels 2) 1)))

(defun dump-terminal (term &key name
                                (blob-handler #'default-blob-writer)
                                pixel-fn)
  "Finish a recording on TERM and emit a test fixture.

   Stops recording to obtain the raw byte stream, captures the current screen,
   computes its FNV-1a-64 pixel checksum, hands the bytes to BLOB-HANDLER (which
   defaults to writing \"<NAME>.ptyb\"), and prints \"<blob>  #x<checksum>\" so
   the line can be pasted into a TEST-PIXELS form.

   BLOB-HANDLER is called as (funcall blob-handler bytes :name NAME
   :checksum CHECKSUM) and should return an identifier (e.g. the path).

   PIXEL-FN, if supplied, is called on the raw capture for side effects such as
   writing a reference PNG:
     (funcall pixel-fn pixels :width W :height H :channels C
                              :checksum CHECKSUM :name NAME :config PLIST)
   Define it with &key &allow-other-keys so future arguments stay compatible.

   Returns (values checksum blob-id)."
  (let ((bytes (terminal-stop-recording term)))
    (unless bytes
      (error "DUMP-TERMINAL: TERM was not recording (call TERMINAL-START-RECORDING first)."))
    (let* ((pixels   (terminal-capture term))
           (checksum (fnv1a-64 pixels))
           (blob-id  (funcall blob-handler bytes :name name :checksum checksum)))
      (when pixel-fn
        (multiple-value-bind (h w c) (%pixel-dims pixels)
          (funcall pixel-fn pixels
                   :width w :height h :channels c
                   :checksum checksum :name name
                   :config (terminal-config-plist term))))
      (format t "~&~a  #x~16,'0X~%" blob-id checksum)
      (values checksum blob-id))))

;;; --------------------------------------------------------------------------
;;; Testing
;;; --------------------------------------------------------------------------

(defvar *test-terminal* nil
  "The headless replay terminal bound within WITH-TERMINAL-TEST-CONFIG.")

(defun replay-blob (term bytes)
  "Reset TERM to a blank screen, replay the raw BYTES through its VT handler,
   and return the rendered capture as an (H W 3) (unsigned-byte 8) array."
  (terminal-reset term)
  (process-output (unix-terminal-vt-handler term) bytes)
  (terminal-capture term))

(defun replay-cells (term bytes)
  "Reset TERM to a blank screen, replay the raw BYTES through its VT handler,
   compose its grid, and return the cell checksum (LEXTER-D108). Needs no GL,
   so TERM may have no window."
  (terminal-reset term)
  (process-output (unix-terminal-vt-handler term) bytes)
  (terminal-compose term)
  (terminal-cell-checksum term))

(defun call-with-terminal-test-config (thunk &key font-path fonts cols rows
                                                  cell-width cell-height
                                                  pixel-scale atlas-cols (window t))
  "Functional core of WITH-TERMINAL-TEST-CONFIG. Builds one headless (:NO-PTY)
   terminal from the config, binds *TEST-TERMINAL* to it for the dynamic
   extent of THUNK, and tears everything down afterwards. With WINDOW, it has
   a hidden window and owns the GLFW lifecycle; without, it has no window and
   no GL context, and computes cell checksums alone. Floating-point traps are
   masked throughout, as Mesa's llvmpipe needs (LEXTER-D112)."
  (sb-int:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
    (when window
      (glfw:initialize))
    (let ((term (make-terminal nil
                               :no-pty t :visible nil
                               :font-path (or font-path "../terminus-18n.pcf")
                               :fonts fonts
                               :cols cols :rows rows
                               :pixel-scale (or pixel-scale 1)
                               :atlas-cols atlas-cols)))
      (unwind-protect
           (progn
             (if window
                 (gui-initialize term)
                 (terminal-initialize-windowless term))
             ;; The font determines cell dimensions; if the config declared them,
             ;; verify they match so a font swap can't silently shift the geometry.
             (let ((cfg (terminal-config-plist term)))
               (when (and cell-width (/= cell-width (getf cfg :cell-width)))
                 (warn "Test config :CELL-WIDTH ~d disagrees with loaded font ~d."
                       cell-width (getf cfg :cell-width)))
               (when (and cell-height (/= cell-height (getf cfg :cell-height)))
                 (warn "Test config :CELL-HEIGHT ~d disagrees with loaded font ~d."
                       cell-height (getf cfg :cell-height))))
             (let ((*test-terminal* term))
               (funcall thunk)))
        (gui-destroy term)
        (when window
          (glfw:terminate))))))

(defmacro with-terminal-test-config ((&key font-path fonts (cols 80) (rows 24)
                                           cell-width cell-height (pixel-scale 1)
                                           atlas-cols (window t))
                                     &body body)
  "Establish a headless replay terminal from a durable config and run BODY (a
   series of TEST-PIXELS or TEST-CELLS forms) against it. The terminal is built
   once and reused across all enclosed forms (each resets the screen first).
   ATLAS-COLS fixes the atlas's column count, so that the cell checksum does
   not depend on the GPU (LEXTER-D108). With WINDOW NIL the terminal has no
   window, needs no display, and runs TEST-CELLS alone.

   Example:
     (with-terminal-test-config (:font-path \"unifont-17.0.04.pcf.gz\"
                                 :cols 80 :rows 24 :atlas-cols 256
                                 :cell-width 8 :cell-height 16 :pixel-scale 1)
       (test-pixels \"./1044.ptyb\" #xAABBCCDDEEFF0011)
       (test-pixels \"./1051.ptyb\" #x1122334455667788))"
  `(call-with-terminal-test-config
    (lambda () ,@body)
    :font-path ,font-path :fonts ,fonts
    :cols ,cols :rows ,rows
    :cell-width ,cell-width :cell-height ,cell-height
    :pixel-scale ,pixel-scale :atlas-cols ,atlas-cols :window ,window))

(defun test-pixels (blob-path expected &key cells on-mismatch)
  "Replay the .ptyb blob at BLOB-PATH through *TEST-TERMINAL* and assert its
   pixel checksum equals EXPECTED, and, when CELLS is given, that the cell
   checksum of the grid it drew equals CELLS (LEXTER-D108). Silent on success
   (returns T); signals an error on mismatch.

   ON-MISMATCH, if supplied, is called before the error with the actual capture
   using the same keyword signature as DUMP-TERMINAL's PIXEL-FN (e.g. to write
   an actual-<name>.png for diffing)."
  (unless *test-terminal*
    (error "TEST-PIXELS called outside WITH-TERMINAL-TEST-CONFIG."))
  (let* ((bytes  (read-blob blob-path))
         (pixels (replay-blob *test-terminal* bytes))
         (actual (fnv1a-64 pixels)))
    (when cells
      (let ((actual-cells (terminal-cell-checksum *test-terminal*)))
        (unless (= actual-cells cells)
          (error "TEST-PIXELS: the drawn grid of ~a has the wrong cell checksum:~%  ~
                  expected #x~16,'0X~%  actual   #x~16,'0X"
                 blob-path cells actual-cells))))
    (unless (= actual expected)
      (when on-mismatch
        (multiple-value-bind (h w c) (%pixel-dims pixels)
          (funcall on-mismatch pixels
                   :width w :height h :channels c
                   :checksum actual :name blob-path
                   :config (terminal-config-plist *test-terminal*))))
      (error "TEST-PIXELS mismatch for ~a:~%  expected #x~16,'0X~%  actual   #x~16,'0X"
             blob-path expected actual))
    t))

(defun test-cells (blob-path expected)
  "Replay the .ptyb blob at BLOB-PATH through *TEST-TERMINAL*, which may have
   no window, and assert its cell checksum equals EXPECTED (LEXTER-D108).
   Silent on success (returns T); signals an error on mismatch."
  (unless *test-terminal*
    (error "TEST-CELLS called outside WITH-TERMINAL-TEST-CONFIG."))
  (let ((actual (replay-cells *test-terminal* (read-blob blob-path))))
    (unless (= actual expected)
      (error "TEST-CELLS mismatch for ~a:~%  expected #x~16,'0X~%  actual   #x~16,'0X"
             blob-path expected actual))
    t))

(defun renderer-description (&optional (term *test-terminal*))
  "The GL renderer and version strings of TERM's context, which name the
   driver its pixel checksums were taken on (LEXTER-D112)."
  (glfw:make-context-current (unix-terminal-window term))
  (values (gl:get-string :renderer) (gl:get-string :version)))

;;; --------------------------------------------------------------------------
;;; The GPU's stores against their sources (LEXTER-D106)
;;; --------------------------------------------------------------------------

(defun %read-texels (buffer first count)
  "Read COUNT RGBA8UI texels from BUFFER from texel FIRST, as bytes."
  (let ((out (make-array (* count 4) :element-type '(unsigned-byte 8))))
    (gl:bind-buffer :texture-buffer buffer)
    (cffi:with-pointer-to-vector-data (ptr out)
      (%gl:get-buffer-sub-data :texture-buffer (* first 4) (* count 4) ptr))
    (gl:bind-buffer :texture-buffer 0)
    out))

(defun check-gpu-stores (&optional (term *test-terminal*))
  "Compare what TERM's renderer last uploaded with its sources: every swatch
   that a table of the compositor's store holds with the swatch store on the
   GPU, palette slot 0 with the default palette, and the slot the terminal's
   pane draws in with its active screen's palette. Run after a capture, which
   uploads; needs TERM's GL context, so it runs in the test rig's hidden
   window, not in the headless suite. Returns the number of swatches compared,
   or signals an error naming the first that differs."
  (let* ((comp (unix-terminal-compositor term))
         (rs (lexter/panes:compositor-renderer comp))
         (store (lexter/panes:compositor-swatch-store comp))
         (compared 0))
    (glfw:make-context-current (lexter/panes:compositor-window comp))
    (dotimes (r lexter/swatches:+store-ranges+)
      (let ((table (lexter/swatches:range-owner store r)))
        (when table
          (let* ((base (* r lexter/swatches:+range-size+))
                 (k (position r (lexter/swatches:swatch-table-ranges table)))
                 (used (max 0 (min lexter/swatches:+range-size+
                                   (- (lexter/swatches:swatch-table-count table)
                                      (* k lexter/swatches:+range-size+)))))
                 (gpu (%read-texels (lexter/renderer::render-state-swatch-buffer rs)
                                    base used)))
            (dotimes (i used)
              (let ((want (multiple-value-list
                           (lexter/swatches:table-swatch table (+ base i))))
                    (got (coerce (subseq gpu (* i 4) (* (1+ i) 4)) 'list)))
                (unless (equal want got)
                  (error "Swatch ~d: the table holds ~s, the GPU ~s." (+ base i) want got))
                (incf compared)))))))
    (flet ((check-palette (slot palette what)
             (let ((gpu (%read-texels (lexter/renderer::render-state-palette-buffer rs)
                                      (* slot lexter/swatches:+palette-entries+)
                                      lexter/swatches:+palette-entries+)))
               (unless (equalp gpu palette)
                 (error "Palette slot ~d differs from ~a." slot what)))))
      (check-palette 0 (lexter/swatches:make-default-palette) "the default palette")
      (let ((screen (terminal-screen term)))
        (check-palette (lexter/panes:vt-pane-drawn-palette-slot (unix-terminal-pane term))
                       (lexter/model:screen-palette screen)
                       "the terminal's palette")))
    compared))

;;; --------------------------------------------------------------------------
;;; Integer texture buffers (LEXTER-D109)
;;; --------------------------------------------------------------------------

(defparameter +tbo-check-vert+
  "#version 330 core
void main() {
    vec2 p = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1));
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
")

(defparameter +tbo-check-frag+
  "#version 330 core
uniform usamplerBuffer u_store;
out vec4 frag_color;
void main() {
    uvec4 v = texelFetch(u_store, int(gl_FragCoord.x));
    frag_color = vec4(v) / 255.0;
}
")

(defun check-integer-texture-buffers (&key (texels 256))
  "Confirm that cl-opengl can create and fill a GL_RGBA8UI texture buffer, and
   that a shader reads it through usamplerBuffer with texelFetch, as the swatch
   and palette stores require (LEXTER-D109). Draws TEXELS pixels in a hidden
   window, one texel to a pixel, and compares what is read back with what was
   uploaded. Owns the GLFW lifecycle. Returns T, or signals an error naming the
   first texel that differs."
  (glfw:initialize)
  (unwind-protect
       (let ((win (glfw:create-window :title "tbo check" :width texels :height 1
                                      :visible nil
                                      :context-version-major 3
                                      :context-version-minor 3
                                      :opengl-profile :opengl-core-profile
                                      :opengl-forward-compat t))
             (data (make-array (* texels 4) :element-type '(unsigned-byte 8))))
         (dotimes (i (length data))
           (setf (aref data i) (mod (* 37 (1+ i)) 256)))
         (unwind-protect
              (let ((buf (first (gl:gen-buffers 1)))
                    (tex (first (gl:gen-textures 1)))
                    (fbo (first (gl:gen-framebuffers 1)))
                    (target (first (gl:gen-textures 1)))
                    (vao (first (gl:gen-vertex-arrays 1)))
                    (prog (lexter/renderer::%link-program +tbo-check-vert+
                                                          +tbo-check-frag+)))
                ;; The store: an ordinary buffer object seen as RGBA8UI texels
                (gl:bind-buffer :texture-buffer buf)
                (cffi:with-pointer-to-vector-data (ptr data)
                  (%gl:buffer-data :texture-buffer (length data) ptr :static-draw))
                (gl:bind-buffer :texture-buffer 0)
                (gl:active-texture :texture0)
                (gl:bind-texture :texture-buffer tex)
                (%gl:tex-buffer :texture-buffer :rgba8ui buf)
                ;; An RGBA8 target to draw into and read back
                (gl:bind-texture :texture-2d target)
                (gl:tex-image-2d :texture-2d 0 :rgba8 texels 1 0 :rgba :unsigned-byte
                                 (cffi:null-pointer))
                (gl:bind-framebuffer :framebuffer fbo)
                (gl:framebuffer-texture-2d :framebuffer :color-attachment0 :texture-2d
                                           target 0)
                (gl:viewport 0 0 texels 1)
                (gl:use-program prog)
                (gl:uniformi (gl:get-uniform-location prog "u_store") 0)
                (gl:bind-texture :texture-buffer tex)
                (gl:bind-vertex-array vao)
                (gl:disable :blend)
                (%gl:draw-arrays :triangle-strip 0 4)
                (gl:pixel-store :pack-alignment 1)
                (gl:read-buffer :color-attachment0)
                (let ((got (gl:read-pixels 0 0 texels 1 :rgba :unsigned-byte)))
                  (gl:bind-framebuffer :framebuffer 0)
                  (gl:delete-program prog)
                  (gl:delete-vertex-arrays (list vao))
                  (gl:delete-framebuffers (list fbo))
                  (gl:delete-textures (list tex target))
                  (gl:delete-buffers (list buf))
                  (dotimes (i (length data) t)
                    (unless (= (aref got i) (aref data i))
                      (error "Texel ~d, byte ~d: uploaded ~d, read back ~d."
                             (floor i 4) (mod i 4) (aref data i) (aref got i))))))
           (glfw:destroy-window win)))
    (glfw:terminate)))

;;; --------------------------------------------------------------------------
;;; Glyph pixels without GL (LEXTER-0030)
;;; --------------------------------------------------------------------------

(defun check-glyph-pixels (atlas)
  "Compare, for every cell of ATLAS's texture, the ink the GPU samples there
   with the ink the CPU renderer reads from the packing for that atlas
   position (LEXTER/ATLAS:GLYPH-PIXELS, LEXTER-D189): positions holding a
   glyph, the second columns of wide glyphs, and positions holding none.
   Needs no GL. Returns the number of pixels compared, or signals an error
   naming the first that differs."
  (multiple-value-bind (tex tex-w tex-h) (lexter/atlas::%atlas-texture-data atlas)
    (let* ((cw (lexter/atlas:atlas-cell-width atlas))
           (ch (lexter/atlas:atlas-cell-height atlas))
           (cols (lexter/atlas:atlas-cols atlas))
           (rows (floor tex-h ch))
           (compared 0))
      (dotimes (position (* cols rows) compared)
        (multiple-value-bind (pixels stride offset) (lexter/atlas:glyph-pixels atlas position)
          (let ((left (* (mod position cols) cw))
                (top (* (floor position cols) ch)))
            (dotimes (y ch)
              (dotimes (x cw)
                (let ((gpu (if (> (aref tex (+ (* (+ top y) tex-w) left x)) 127) 1 0))
                      (cpu (lexter/atlas:glyph-ink pixels stride offset x y)))
                  (unless (= gpu cpu)
                    (error "Atlas position ~d, pixel ~d,~d: the texture has ~d, the ~
                            packing ~d." position x y gpu cpu))
                  (incf compared))))))))))

;;; --------------------------------------------------------------------------
;;; The GPU against the CPU renderer (LEXTER-D130, LEXTER-D191)
;;; --------------------------------------------------------------------------
;;;
;;; The renderer's fragment shader is written by hand from the architecture's
;;; tables. The CPU renderer follows the same procedure, Drawing a Pixel in
;;; LEXTER-0016, in Lisp, reading each record through its manifests rather
;;; than by the shader's arithmetic on its words, and CHECK-RECORD-DRAWING
;;; compares the two images of a grid of records the manifests and the API
;;; wrote, with an overlay list over them (LEXTER-D93). The CPU renderer grew
;;; from the reference this check used until Phase 5 (LEXTER-D111).

(defun %record-drawing-grid (grid table)
  "Write GRID, whose glyphs come from its atlas, with records that exercise the
   procedure of Drawing a Pixel, their swatches interned in TABLE."
  (let ((a (lexter/swatches:intern-swatch table 0 15 9 12))
        (b (lexter/swatches:intern-swatch table 4 11 10 13))
        (records (lexter/grid:display-grid-records grid))
        (col 0))
    (flet ((next () (prog1 col (incf col)))
           (glyph (char) (lexter/surface:char-glyph grid char)))
      ;; The worked records of LEXTER-0016, and further cases
      (lexter/surface:put-char grid (next) 0 #\g :swatch a)
      (lexter/surface:put-char grid (next) 0 #\g :swatch a :ink-slot 0 :background-slot 1)
      (lexter/surface:put-char grid (next) 0 #\g :swatch a :underline t)
      (lexter/surface:put-cell grid (next) 0 `((:layer :glyph 9 :ink-slot 2)
                                               (:layer :char #\g :ink-slot 1)
                                               (:mask :glyph 10 :operation :union))
                               :swatch b)
      (lexter/surface:put-cell grid (next) 0 `((:layer :char #\| :ink-slot 1)
                                               (:mask :char #\▆ :operation :intersection)
                                               (:mask :char #\▂ :selector 1 :operation :intersection))
                               :swatch a)
      (lexter/surface:put-cell grid (next) 0 `((:layer :glyph 9 :ink-slot 2)
                                               (:layer :char #\g :ink-slot 1)
                                               (:mask :char #\▌ :operation :intersection :reach 1))
                               :swatch b)
      (lexter/surface:put-cell grid (next) 0 `((:layer :glyph 9 :ink-slot 2)
                                               (:layer :char #\g :ink-slot 1))
                               :swatch b :blink t)
      (lexter/surface:put-cell grid (next) 0 `((:layer :char #\O :ink-slot 3)
                                               (:mask :char #\X :operation :exclusion))
                               :swatch b :background-slot 2)
      (lexter/surface:put-cell grid (next) 0 `((:layer :char #\O :ink-slot 3)
                                               (:mask :char #\X :operation :mask-less-coverage))
                               :swatch b)
      (lexter/surface:put-cell grid (next) 0 `((:layer :char #\A :selector 1 :ink-slot 2)
                                               (:layer :char #\B :ink-slot 3))
                               :swatch a :background-slot 1)
      (lexter/surface:fill-cells grid (next) 0 1 1 :swatch b :background-slot 2)
      ;; A wide glyph's two halves, and a narrow glyph over it in both
      (lexter/surface:put-cell grid col 0 `((:layer :char ,(code-char #x4E00) :ink-slot 1)
                                            (:layer :char #\_ :ink-slot 2))
                               :swatch b)
      (incf col 2)
      ;; The bottom of a double-height line, the right of its two cells
      (let ((index (lexter/grid:cell-index grid (next) 0)))
        (lexter/manifests:write-plain-record records index
          :glyph-count 1 :line-size 3 :magnified-half 1 :swatch a
          :g0 (:glyph (glyph #\W) :ink-slot 1)))
      ;; A format the renderer does not draw, in its background slot
      (let ((index (lexter/grid:cell-index grid (next) 0)))
        (lexter/manifests:write-plain-record records index :swatch b :background-slot 3)
        (lexter/manifests:patch-record-common records index :format :tiles))
      ;; Row 1: palette slots: the custom palette in slot 1, and a slot beyond
      ;; the store, which draws in slot 0
      (loop :for (slot c) :in '((1 0) (1 1) (200 2) (0 3))
            :do (lexter/surface:put-char grid c 1 #\g :swatch a)
                (lexter/manifests:patch-record-common
                 records (lexter/grid:cell-index grid c 1) :palette-slot slot))
      ;; Row 1, from column 5: the inline-colour format (LEXTER-D82), its
      ;; slots' colours its own: text underlined; reversed and blinking; three
      ;; glyph words, the most it holds; no glyph, in slot 3; the two halves
      ;; of a wide glyph; and a letter for the glyph cursor
      (let ((colours (vector #x102030 #xF0C040 #x40E0A0 #x9030C0)))
        (lexter/grid:write-text-record grid 5 1 :glyph (glyph #\g) :colours colours
                                       :underline-glyph (lexter/atlas:line-glyph-position 0 1))
        (lexter/grid:write-text-record grid 6 1 :glyph (glyph #\R) :colours colours
                                       :background-slot 1 :ink-slot 0 :blink t)
        (lexter/manifests:write-inline-record records (lexter/grid:cell-index grid 7 1)
          :glyph-count 3 :type-1 1 :background-slot 0
          :g0 (:glyph (glyph #\O) :ink-slot 3)
          :g1 (:glyph (glyph #\X) :operation :exclusion)
          :g2 (:glyph (glyph #\_) :ink-slot 2)
          :c0 (:red #x10 :green #x20 :blue #x30) :c1 (:red #xF0 :green #xC0 :blue #x40)
          :c2 (:red #x40 :green #xE0 :blue #xA0) :c3 (:red #x90 :green #x30 :blue #xC0))
        (lexter/grid:write-text-record grid 8 1 :colours colours :background-slot 3)
        (lexter/grid:write-text-record grid 10 1 :glyph (glyph (code-char #x4E00))
                                       :colours colours :wide t)
        (lexter/grid:write-text-record grid 11 1 :glyph (1+ (glyph (code-char #x4E00)))
                                       :colours colours :wide t :right-half t)
        (lexter/grid:write-text-record grid 12 1 :glyph (glyph #\Q) :colours colours
                                       :ink-slot 2))
      ;; Row 2: text through the API
      (lexter/surface:put-string grid 0 2 "Hello, record." :swatch a))
    (values a b)))

(defun %record-drawing-overlays (grid overlays a b)
  "Add to OVERLAYS instances over GRID, as %RECORD-DRAWING-GRID wrote it with
   swatches A and B, that exercise the overlay pass (LEXTER-D93): block
   cursors, glyph cursors, instances placed in pixels with and without their
   background, instances over one another, a highlight, and instances past
   the grid's edges."
  (let* ((atlas (lexter/grid:display-grid-atlas grid))
         (records (lexter/grid:display-grid-records grid))
         (cols (lexter/grid:display-grid-cols grid))
         (rows (lexter/grid:display-grid-rows grid))
         (cw (lexter/atlas:atlas-cell-width atlas))
         (ch (lexter/atlas:atlas-cell-height atlas)))
    (flet ((index (col row) (lexter/grid:cell-index grid col row))
           (glyph (style) (lexter/overlays:cursor-glyph style)))
      ;; Block cursors: the worked record over the underlined g, the two halves
      ;; of the wide glyph, and a blinking cell
      (lexter/overlays:add-block-cursor overlays grid 2 0)
      (lexter/overlays:add-block-cursor overlays grid 12 0)
      (lexter/overlays:add-block-cursor overlays grid 6 0)
      (lexter/overlays:add-block-cursor overlays grid 5 2)
      ;; Glyph cursors, drawing no background: the hollow block in palette
      ;; slot 1, the underline over text, and the bar over an empty cell
      (lexter/overlays:add-glyph-cursor overlays grid 1 1 (glyph :hollow) :swatch a :ink-slot 1)
      (lexter/overlays:add-glyph-cursor overlays grid 2 2 (glyph :underline) :swatch b :ink-slot 2)
      (lexter/overlays:add-glyph-cursor overlays grid 4 1 (glyph :bar) :swatch a :ink-slot 1)
      ;; Placed in the font's pixels: a cell of three glyphs with its
      ;; background, across four cells; and the g without its background,
      ;; partly past the left edge
      (lexter/overlays:add-record-overlay overlays records (index 3 0) (+ (* 7 cw) 3) (+ ch 5)
                                          :unit :pixels :draws-background t)
      (lexter/overlays:add-record-overlay overlays records (index 0 0) -3 (+ (* 2 ch) 2)
                                          :unit :pixels)
      ;; One over another: a block cursor, then an underline cursor over it
      (lexter/overlays:add-record-overlay overlays records (index 9 0) 9 1 :draws-background t)
      (lexter/overlays:add-glyph-cursor overlays grid 9 1 (glyph :underline) :swatch b :ink-slot 3)
      ;; A highlight, a fill in swatch B under the text in its own colours,
      ;; across the end of row 1 and the start of row 2
      (lexter/overlays:add-highlight overlays grid 14 1 3 2 :swatch b)
      ;; Over the inline-colour cells of row 1 (LEXTER-D82): a block cursor,
      ;; the hollow block's halves over the wide glyph and an underline cursor,
      ;; each in the colours of the text beneath, and a highlight
      (lexter/overlays:add-block-cursor overlays grid 5 1)
      (lexter/overlays:add-cursor overlays grid 10 1 :hollow)
      (lexter/overlays:add-cursor overlays grid 12 1 :underline)
      (lexter/overlays:add-highlight overlays grid 7 1 8 1 :swatch a)
      ;; Past the right and bottom edges
      (lexter/overlays:add-record-overlay overlays records (index 7 0)
                                          (- (* cols cw) (floor cw 2)) (- (* rows ch) 4)
                                          :unit :pixels :draws-background t)
      overlays)))

(defun first-difference (gpu cpu)
  "The first pixel, as its column and row, at which the images GPU and CPU
   differ, or NIL when they are equal."
  (let ((width (array-dimension gpu 1)))
    (dotimes (i (array-total-size gpu) nil)
      (unless (= (row-major-aref gpu i) (row-major-aref cpu i))
        (let ((pixel (floor i 3)))
          (return (values (mod pixel width) (floor pixel width))))))))

(defun check-record-drawing (&key (font-path "../unifont-17.0.04.pcf.gz") (cols 16) (rows 3)
                                  (pixel-scale 1))
  "Draw a grid of records that the manifests and the API wrote, with an
   overlay list over them, on the GPU in a hidden window and with the CPU
   renderer, in both blink phases, and require the two images to be equal
   (LEXTER-D130, LEXTER-D191). The records cover the worked records of the
   cell-model architecture and the cases beyond them: each mask operation, a
   reach of two layers, selectors, blink, the halves of a wide glyph, a line
   size, a format the renderer does not draw, palette slots of the cell's
   own and beyond the store, and records of the inline-colour format
   (LEXTER-D82). The overlays cover block and glyph cursors, instances placed
   in pixels with and without their background, instances over one another,
   highlights, and instances past the grid's edges (LEXTER-D93), over plain
   and inline-colour cells. Floating-point traps are masked, as llvmpipe needs.
   Owns the GLFW lifecycle. Returns the number of pixels compared, or signals
   an error naming the first pixel, and its cell, at which the images
   differ."
  (sb-int:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
    (glfw:initialize)
    (unwind-protect
         (let* ((font (lexter/pcf:load-pcf font-path))
                (cw (lexter/pcf:bitmap-font-cell-width font))
                (ch (lexter/pcf:bitmap-font-cell-height font))
                (w (* cols cw pixel-scale))
                (h (* rows ch pixel-scale))
                (win (glfw:create-window :title "record drawing check" :width w :height h
                                         :visible nil
                                         :context-version-major 3 :context-version-minor 3
                                         :opengl-profile :opengl-core-profile
                                         :opengl-forward-compat t)))
           (declare (ignore win))
           (let* ((atlas (lexter/atlas:build-atlas (list font)))
                  (grid (lexter/grid:make-display-grid :cols cols :rows rows :atlas atlas))
                  (store (lexter/swatches:make-swatch-store))
                  (table (lexter/swatches:swatch-store-display-table store))
                  (rs (lexter/renderer:make-renderer atlas w h :pixel-scale pixel-scale))
                  (custom (lexter/swatches:make-default-palette))
                  (palettes (lexter/cpu-renderer:make-palette-store))
                  (overlays (lexter/overlays:make-overlay-list))
                  (compared 0))
             ;; Slot 1: the default palette with colours 9-15 made dark, so a
             ;; cell in it differs from the same cell in slot 0
             (loop :for i :from 9 :to 15
                   :do (lexter/manifests:write-palette-texel custom i (* 8 i) 40 (- 255 (* 8 i))))
             (lexter/renderer:set-palette rs custom 1)
             (lexter/cpu-renderer:set-palette-store-slot palettes 1 custom)
             (multiple-value-bind (a b) (%record-drawing-grid grid table)
               (%record-drawing-overlays grid overlays a b))
             (lexter/renderer:enable-offscreen rs)
             (dolist (blink-off '(nil t))
               (lexter/renderer:render-frame rs grid store :blink-off blink-off :overlays overlays)
               (let ((gpu (lexter/renderer:capture-pixels rs))
                     (cpu (lexter/cpu-renderer:render-grid
                           (lexter/cpu-renderer:make-image w h) grid atlas store palettes
                           :overlays overlays :scale pixel-scale :blink-off blink-off)))
                 (multiple-value-bind (x y) (first-difference gpu cpu)
                   (when x
                     (error "Pixel ~d,~d, in cell ~d,~d (blink ~:[on~;off~]): the GPU draws ~s, ~
                             the CPU renderer ~s."
                            x y (floor x (* cw pixel-scale)) (floor y (* ch pixel-scale)) blink-off
                            (loop :for k :below 3 :collect (aref gpu y x k))
                            (loop :for k :below 3 :collect (aref cpu y x k)))))
                 (incf compared (* w h))))
             (lexter/renderer:destroy-renderer rs)
             compared))
      (glfw:terminate))))

;;; The demo's presenter (LEXTER-D192)
;;; --------------------------------------------------------------------------
;;;
;;; The presenter shows an image drawn on the CPU in a window. CHECK-PRESENTER
;;; presents one into an offscreen framebuffer larger than it, reads that
;;; back, and requires every pixel to be the image's, or black beyond it, so
;;; that the image reaches the screen as it was drawn: unflipped, unshifted,
;;; and each pixel a square of the scale.

(defun %read-framebuffer (framebuffer width height)
  "The pixels of FRAMEBUFFER, WIDTH by HEIGHT, as an (H W 3) array, row 0 at
   the top."
  (gl:bind-framebuffer :read-framebuffer framebuffer)
  (gl:read-buffer :color-attachment0)
  (gl:pixel-store :pack-alignment 1)
  (let ((flat (gl:read-pixels 0 0 width height :rgb :unsigned-byte))
        (out (make-array (list height width 3) :element-type '(unsigned-byte 8))))
    (gl:bind-framebuffer :read-framebuffer 0)
    (dotimes (row height out)
      (dotimes (col width)
        (dotimes (k 3)
          (setf (aref out row col k) (aref flat (+ (* (- height 1 row) width 3) (* col 3) k))))))))

(defun check-presenter (&key (width 257) (height 131) (scales '(1 2)))
  "Present an image of WIDTH by HEIGHT, each byte of which differs from its
   neighbours', through the demo's presenter, into an offscreen framebuffer
   larger than it, at each of SCALES, in a hidden window, and require each
   pixel read back to be the image's pixel beneath it, or black beyond the
   image (LEXTER-D192). Floating-point traps are masked, as llvmpipe needs.
   Owns the GLFW lifecycle. Returns the number of pixels compared, or signals
   an error naming the first that differs."
  (sb-int:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
    (glfw:initialize)
    (unwind-protect
         (let ((win (glfw:create-window :title "presenter check" :width 64 :height 64
                                        :visible nil
                                        :context-version-major 3 :context-version-minor 3
                                        :opengl-profile :opengl-core-profile
                                        :opengl-forward-compat t))
               (image (lexter/cpu-renderer:make-image width height))
               (compared 0))
           (declare (ignore win))
           (dotimes (y height)
             (dotimes (x width)
               (dotimes (k 3)
                 (setf (aref image y x k) (mod (+ (* 3 x) (* 7 y) (* 85 k) (* x y)) 256)))))
           (let ((presenter (lexter/demo:make-presenter width height)))
             (lexter/demo:presenter-upload presenter image)
             (dolist (scale scales)
               (let* ((tw (+ (* scale width) 3))
                      (th (+ (* scale height) 5))
                      (texture (first (gl:gen-textures 1)))
                      (framebuffer (first (gl:gen-framebuffers 1))))
                 (gl:bind-texture :texture-2d texture)
                 (gl:tex-image-2d :texture-2d 0 :rgba8 tw th 0 :rgba :unsigned-byte
                                  (cffi:null-pointer))
                 (gl:bind-texture :texture-2d 0)
                 (gl:bind-framebuffer :framebuffer framebuffer)
                 (gl:framebuffer-texture-2d :framebuffer :color-attachment0 :texture-2d texture 0)
                 (gl:bind-framebuffer :framebuffer 0)
                 (lexter/demo:present presenter th :framebuffer framebuffer :scale scale)
                 (let ((shown (%read-framebuffer framebuffer tw th)))
                   (dotimes (y th)
                     (dotimes (x tw)
                       (let ((want (if (and (< x (* scale width)) (< y (* scale height)))
                                       (loop :for k :below 3
                                             :collect (aref image (floor y scale) (floor x scale) k))
                                       '(0 0 0)))
                             (got (loop :for k :below 3 :collect (aref shown y x k))))
                         (unless (equal want got)
                           (error "At scale ~d, pixel ~d,~d is shown as ~s, not ~s."
                                  scale x y got want))
                         (incf compared)))))
                 (gl:delete-framebuffers (list framebuffer))
                 (gl:delete-textures (list texture))))
             (lexter/demo:destroy-presenter presenter))
           compared)
      (glfw:terminate))))

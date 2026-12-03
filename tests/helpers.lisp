;;;; tests/helpers.lisp — Suite hierarchy, runners, and fixtures for Lexter.
;;;;
;;;; Square-conforming (see Square.md §6, §7, §11). This file defines the whole
;;;; suite hierarchy in one place, the two exported runner functions, and the
;;;; fixtures every test file draws on. It loads after package.lisp and before
;;;; any test-*.lisp file.
;;;;
;;;; Everything here runs headless: fonts are built in memory, atlases are
;;;; packed with PACK-ATLAS and never uploaded, and the GPU's copy of the swatch
;;;; store is a byte vector, filled by the renderer's own upload decision
;;;; (LEXTER-DRAFT-cell-model-revision-D21, -D22; LEXTER-D106).

(in-package #:lexter-tests)

;;; ============================================================
;;; Suite hierarchy  (Square.md §6)
;;; ============================================================

(def-suite lexter
  :description "Root suite for all Lexter tests")

(def-suite atlas
  :description "Packing the glyph atlas from a font chain, and its reserved positions, without GL"
  :in lexter)

(def-suite handler
  :description "The VT handler: bytes from a host made into cells of a screen"
  :in lexter)

(def-suite model
  :description "The screen model's cell, range, and row operations"
  :in lexter)

(def-suite grid
  :description "The display grid: the flush from a screen, resizing, and the instance buffers"
  :in lexter)

(def-suite swatches
  :description "Swatch stores, the tables that own their ranges, the palettes, and what reaches the GPU"
  :in lexter)

(def-suite structure
  :description "How the code is arranged: shared definitions have one home, and no claim outruns the code"
  :in lexter)

(def-suite tn3270
  :description "The TN3270 client's negotiation and record framing, and its screen's geometry, over a loopback socket"
  :in lexter)

(def-suite telnet
  :description "What a telnet pane sends: encoded characters, escaped IAC, and option replies, over a loopback socket"
  :in lexter)

(def-suite pty
  :description "Terminals without a PTY: input events that have no backend to reach"
  :in lexter)

(def-suite width
  :description "Character widths from Unicode's tables, and width policies"
  :in lexter)

(def-suite profiles
  :description "Pane profiles: settings looked up through parent profiles, then workspace and compositor"
  :in lexter)

(def-suite scrollback
  :description "Viewing a pane's history: the wheel, the flush of a scrolled-back view, and the scroll-bar thumb"
  :in lexter)

(def-suite workspaces
  :description "Workspaces in a compositor: switching between them repaints the one shown"
  :in lexter)

(def-suite manifests
  :description "The record, the text cell, and the texels, as their manifests write and read them"
  :in lexter)

(def-suite surfaces
  :description "The API: records and text written by Lexter's own writers, and surfaces composed into the grid"
  :in lexter)

(def-suite checksums
  :description "The cell checksum of a composed grid, and terminals composed without a window, as the fixtures use them"
  :in lexter)

(def-suite overlays
  :description "The overlay list: instances, their placements, and the cursors made from the cells beneath them, without GL"
  :in lexter)

(def-suite cpu-renderer
  :description "The renderer on the CPU: grids of records and their overlays drawn into images without GL"
  :in lexter)

(def-suite font-demo
  :description "The font list the demo draws on the CPU: fonts in atlases of their own, labels, scrolling, without GL"
  :in lexter)

(def-suite frame-stats
  :description "Frame statistics: the ring of ticks, their stages, and the damage partial redraw would redraw, without GL"
  :in lexter)

(def-suite compositor
  :description "Compositors and their windows: events reach the compositor of their window, and resizes the size the window ends with"
  :in lexter)

(def-suite pacing
  :description "Frame pacing: output read within a budget, the panes in turn, and frames drawn when they are due"
  :in lexter)

(def-suite tiles
  :description "Tiles drawn as one-bit glyphs: tile sets fitted and packed, written through the API, drawn, and read from sheets, without GL"
  :in lexter)

(def-suite raw-fonts
  :description "Raw DOS fonts: their glyphs, the VGA's ninth column, code pages, and loading by extension, without GL"
  :in lexter)

(def-suite tile-format
  :description "The tile format: its record, tile sets in the tile texture, tile palettes, drawing, cycling, and tile fonts, without GL"
  :in lexter)

(def-suite pty-slow
  :description "The PTY's descriptor and child after the child exits; spawns a process (excluded by :skip-slow)"
  :in lexter)

;;; ============================================================
;;; Test runners  (Square.md §11)
;;; ============================================================

(defparameter *fast-suites*
  '(atlas handler model grid swatches structure tn3270 telnet pty
    width profiles scrollback workspaces manifests surfaces checksums overlays
    cpu-renderer font-demo frame-stats compositor pacing tiles raw-fonts
    tile-format)
  "The child suites run when slow tests are skipped.")

(defun run-all-tests (&key skip-slow)
  "Run all Lexter test suites. Return T if all pass.
When SKIP-SLOW is true, omit the *-slow suites."
  (let ((results (if skip-slow
                     (loop :for suite :in *fast-suites* :nconc (run suite))
                     (run 'lexter))))
    (explain! results)
    (results-status results)))

(defun %resolve-suite-name (name)
  "Resolve a suite NAME (keyword, string, or symbol) to the interned symbol."
  (etypecase name
    (keyword (find-symbol (symbol-name name) :lexter-tests))
    (string  (find-symbol (string-upcase name) :lexter-tests))
    (symbol  name)))

(defun run-suite (suite-name)
  "Run a single named suite. Accept a keyword, string, or symbol.
Return T if all pass."
  (let ((results (run (%resolve-suite-name suite-name))))
    (explain! results)
    (results-status results)))

;;; ============================================================
;;; Domain builders  (Square.md §7)
;;; ============================================================

(defun octets (&rest parts)
  "Build an (unsigned-byte 8) vector from PARTS, each a byte, a vector of
bytes, or a string, which is encoded as UTF-8."
  (let ((bytes '()))
    (dolist (part parts)
      (etypecase part
        ((unsigned-byte 8) (push part bytes))
        ((vector (unsigned-byte 8)) (loop :for b :across part :do (push b bytes)))
        (string (loop :for b :across (babel:string-to-octets part :encoding :utf-8)
                      :do (push b bytes)))))
    (make-array (length bytes) :element-type '(unsigned-byte 8)
                               :initial-contents (nreverse bytes))))

(defun csi (&rest parts)
  "Build the bytes of a control sequence: ESC [ followed by PARTS, each a
string or a number written in decimal."
  (apply #'octets #x1B "["
         (mapcar (lambda (p) (if (stringp p) p (princ-to-string p))) parts)))

;;; ============================================================
;;; Factories  (Square.md §7)
;;; ============================================================

(defparameter *test-cell-width* 4
  "Cell width, in pixels, of the fonts that MAKE-TEST-FONT builds.")

(defparameter *test-cell-height* 6
  "Cell height, in pixels, of the fonts that MAKE-TEST-FONT builds.")

(defun %test-glyph-pixels (codepoint width height)
  "A WIDTH-by-HEIGHT bitmap for CODEPOINT, 0 or 255 per pixel: blank for the
space, and otherwise a pattern that differs between codepoints."
  (let ((pixels (make-array (* width height) :element-type '(unsigned-byte 8)
                                             :initial-element 0)))
    (unless (= codepoint #x20)
      (dotimes (i (length pixels))
        (when (zerop (mod (+ i codepoint) 3))
          (setf (aref pixels i) 255))))
    pixels))

(defun make-test-font (&key (narrow '(#x41 #x42 #x20)) (wide '(#x4E00))
                            (cell-width *test-cell-width*)
                            (cell-height *test-cell-height*))
  "Build a BITMAP-FONT in memory, with no font file: a narrow glyph for each
codepoint of NARROW and a double-width glyph for each of WIDE, in that order.
The default holds A, B, the space, and U+4E00, with the space not first, so
that no test passes because the space happens to take atlas position 0."
  (let* ((codepoints (append narrow wide))
         (bitmaps (make-array (length codepoints)))
         (encoding (make-hash-table))
         (wide-glyphs (when wide (make-hash-table))))
    (loop :for cp :in codepoints
          :for index :from 0
          :for wide-p = (member cp wide)
          :do (setf (aref bitmaps index)
                    (%test-glyph-pixels cp (if wide-p (* 2 cell-width) cell-width)
                                        cell-height)
                    (gethash cp encoding) index)
              (when wide-p
                (setf (gethash index wide-glyphs) t)))
    (lexter/pcf::make-bitmap-font :cell-width cell-width
                                  :cell-height cell-height
                                  :ascent (1- cell-height)
                                  :glyph-count (length codepoints)
                                  :bitmaps bitmaps
                                  :encoding encoding
                                  :wide-glyphs wide-glyphs)))

(defun make-test-atlas (&key (fonts (list (make-test-font))) (cols 16)
                             (cursor-glyphs t)
                             (width-policy lexter/width:*default-width-policy*))
  "Pack an atlas from FONTS with COLS columns, fitted to WIDTH-POLICY, without
GL, and add the cursor glyphs as the production path does when CURSOR-GLYPHS
is true."
  (let ((atlas (lexter/atlas:pack-atlas fonts :cols cols :width-policy width-policy)))
    (when cursor-glyphs
      (lexter/atlas:add-cursor-glyphs atlas))
    atlas))

(defun glyph (atlas codepoint)
  "The atlas position of CODEPOINT in ATLAS; signals an error if it has none."
  (or (lexter/atlas:atlas-glyph-index atlas codepoint)
      (error "The test atlas has no glyph for U+~4,'0X" codepoint)))

(defun make-test-screen (&key (cols 10) (rows 3) store)
  "A fresh screen of COLS by ROWS, with a swatch table of its own in STORE, as
a terminal takes one from its compositor's store; without STORE, in a store of
its own."
  (lexter/model:make-screen
   :cols cols :rows rows
   :swatches (and store (lexter/swatches:make-swatch-table store))))

(defun make-test-grid (&key (cols 10) (rows 3))
  "A fresh display grid of COLS by ROWS."
  (lexter/grid:make-display-grid :cols cols :rows rows))

;;; ============================================================
;;; Panes with scripted backends  (Square.md §7)
;;; ============================================================

(defclass scripted-pane (lexter/panes:vt-pane)
  ((output :initarg :output :accessor scripted-pane-output
           :documentation "The bytes the backend has yet to give, as a list of
            byte vectors, one for each read.")
   (name :initarg :name :initform nil :reader scripted-pane-name)
   (journal :initarg :journal :initform nil
            :documentation "A cons whose car lists, the latest first, the name of
             the pane of each read that gave bytes, shared by the panes whose
             order of reading a test checks; or NIL."))
  (:documentation "A terminal pane whose backend gives scripted reads."))

(defmethod lexter/panes:vt-pane-read-bytes ((pane scripted-pane) buffer)
  (let ((next (pop (scripted-pane-output pane)))
        (journal (slot-value pane 'journal)))
    (if next
        (progn (replace buffer next)
               (when journal (push (scripted-pane-name pane) (car journal)))
               (length next))
        0)))

(defmethod lexter/panes:vt-pane-backend-alive-p ((pane scripted-pane)) t)
(defmethod lexter/panes:vt-pane-backend-destroy ((pane scripted-pane)) nil)
(defmethod lexter/panes:vt-pane-backend-resize ((pane scripted-pane) cols rows)
  (declare (ignore cols rows)))
(defmethod lexter/panes:vt-pane-write-bytes ((pane scripted-pane) buffer &key end)
  (declare (ignore buffer end)))
(defmethod lexter/panes:vt-pane-write-string ((pane scripted-pane) string)
  (declare (ignore string)))
(defmethod lexter/panes:pane-initialize ((pane scripted-pane) atlas)
  (lexter/panes::vt-pane-init-screen pane atlas))

(defun make-scripted-pane (&key (reads 1) (bytes "abc") name journal)
  "A scripted pane of 5 by 2 cells, initialized on a test atlas, whose
backend gives READS reads, each the bytes BYTES; named NAME in JOURNAL when
given."
  (let ((pane (make-instance 'scripted-pane :width 5 :height 2 :name name :journal journal
                                            :output (loop :repeat reads :collect (octets bytes)))))
    (lexter/panes:pane-initialize pane (make-test-atlas))
    pane))

;;; ============================================================
;;; State fixtures  (Square.md §7)
;;; ============================================================
;;;
;;; Lexter's model holds no global state the tests touch; each test works on
;;; fresh objects, bound by WITH-CLEAN-TERMINAL.

(defvar *atlas* nil "The atlas of the terminal WITH-CLEAN-TERMINAL makes.")
(defvar *store* nil "The swatch store of the terminal WITH-CLEAN-TERMINAL makes.")
(defvar *screen* nil "The screen of the terminal WITH-CLEAN-TERMINAL makes.")
(defvar *handler* nil "The VT handler of the terminal WITH-CLEAN-TERMINAL makes.")
(defvar *grid* nil "The display grid of the terminal WITH-CLEAN-TERMINAL makes.")

(defvar *records* nil "The record array WITH-CLEAN-RECORDS makes.")
(defvar *text-cells* nil "The text-cell array WITH-CLEAN-RECORDS makes.")

(defmacro with-clean-records ((&key (count 4)) &body body)
  "Run BODY with *RECORDS* bound to a fresh array of COUNT records, every one a
record of zeros, and *TEXT-CELLS* to a fresh array of COUNT text cells."
  `(let ((*records* (lexter/manifests:make-record-array ,count))
         (*text-cells* (lexter/manifests:make-text-array ,count)))
     ,@body))

(defvar *surface* nil "The surface WITH-CLEAN-SURFACE makes.")

(defmacro with-clean-surface ((&key (cols 6) (rows 2) (palette-slot 0)) &body body)
  "Run BODY with *ATLAS* bound to a fresh packed atlas, *SURFACE* to a fresh
surface of COLS by ROWS in it, drawing in PALETTE-SLOT, and *GRID* to a fresh
display grid of twice its size in the same atlas."
  `(let* ((*atlas* (make-test-atlas))
          (*surface* (lexter/grid:make-surface :cols ,cols :rows ,rows :atlas *atlas*
                                               :palette-slot ,palette-slot))
          (*grid* (lexter/grid:make-display-grid :cols (* 2 ,cols) :rows (* 2 ,rows)
                                                 :atlas *atlas*)))
     ,@body))

(defmacro with-clean-terminal ((&key (cols 10) (rows 3)) &body body)
  "Run BODY with *ATLAS*, *STORE*, *SCREEN*, *HANDLER*, and *GRID* bound to a
fresh packed atlas and swatch store, and a screen, VT handler, and display grid
of COLS by ROWS, as a VT pane assembles them, the screen's table taken from
the store."
  `(let* ((*atlas*   (make-test-atlas))
          (*store*   (lexter/swatches:make-swatch-store))
          (*screen*  (make-test-screen :cols ,cols :rows ,rows
                                       :store *store*))
          (*handler* (lexter/vt-handler:make-vt-handler *screen* *atlas*))
          (*grid*    (make-test-grid :cols ,cols :rows ,rows)))
     ,@body))

(defvar *overlays* nil "The overlay list WITH-CLEAN-OVERLAYS makes.")

(defmacro with-clean-overlays ((&key (cols 6) (rows 2)) &body body)
  "Run BODY with *ATLAS* bound to a fresh packed atlas, *GRID* to a fresh
display grid of COLS by ROWS in it, and *OVERLAYS* to an empty overlay list
with room for two instances, so that adding more grows it."
  `(let* ((*atlas* (make-test-atlas))
          (*grid* (lexter/grid:make-display-grid :cols ,cols :rows ,rows :atlas *atlas*))
          (*overlays* (lexter/overlays:make-overlay-list :capacity 2)))
     ,@body))

(defun instance-octets (&rest bytes)
  "A 48-byte overlay instance holding BYTES, then zeros."
  (let ((v (make-array lexter/manifests:+overlay-bytes+ :element-type '(unsigned-byte 8)
                                                         :initial-element 0)))
    (replace v bytes)
    v))

(defun instance-at (index &optional (list *overlays*))
  "The 48 bytes of overlay instance INDEX of LIST."
  (let ((start (* index lexter/manifests:+overlay-bytes+)))
    (subseq (lexter/overlays:overlay-list-instances list)
            start (+ start lexter/manifests:+overlay-bytes+))))

(defun instance-record (index &optional (list *overlays*))
  "The record of overlay instance INDEX of LIST, as a plist of its fields."
  (lexter/manifests:read-plain-record
   (lexter/manifests:overlay-record (lexter/overlays:overlay-list-instances list) index) 0))

(defun instance-placement (index &optional (list *overlays*))
  "The placement of overlay instance INDEX of LIST, as a plist."
  (lexter/manifests:read-overlay-placement (lexter/overlays:overlay-list-instances list) index))

(defun make-test-compositor (&rest panes)
  "A compositor, not initialized, holding one workspace of PANES."
  (lexter/panes:make-paned-compositor
   :workspaces (list (make-instance 'lexter/panes:workspace :panes panes))))

(defvar *terminal* nil "The terminal WITH-CLEAN-WINDOWLESS-TERMINAL makes.")

(defmacro with-clean-windowless-terminal ((&key (cols 10) (rows 3)) &body body)
  "Run BODY with *TERMINAL* bound to a fresh standalone terminal of COLS by
ROWS with no PTY and no window, in the in-memory font, its atlas packed in 16
columns, and release it afterwards (LEXTER-D108)."
  `(let ((*terminal* (lexter/unix-term:make-terminal nil :no-pty t :visible nil
                                                         :fonts (list (make-test-font))
                                                         :cols ,cols :rows ,rows
                                                         :atlas-cols 16)))
     (unwind-protect
          (progn
            (lexter/unix-term:terminal-initialize-windowless *terminal*)
            ,@body)
       (lexter/unix-term:gui-destroy *terminal*))))

(defun feed (&rest parts)
  "Process PARTS, bytes or strings, through *HANDLER* as output from a host."
  (lexter/vt-handler:process-output *handler* (apply #'octets parts)))

(defun flush (&key (screen *screen*) (grid *grid*) (atlas *atlas*)
                   (col-offset 0) (row-offset 0) (cursor-visible nil))
  "Build SCREEN's rows into GRID with ATLAS's glyphs as a VT pane does, with
the cursor shown only when CURSOR-VISIBLE is true, so that tests of cells are
not disturbed by it."
  (lexter/model:set-cursor-visible screen cursor-visible)
  (lexter/model:flush-to-display screen grid
                                 :atlas atlas
                                 :col-offset col-offset
                                 :row-offset row-offset))

;;; ============================================================
;;; Writing cells
;;; ============================================================

(defun write-wide (col row)
  "Write U+4E00 as a double-width character at COL, ROW of *SCREEN*."
  (lexter/model:write-char-at *screen* col row #x4E00 :wide t))

(defun write-colored (screen col row codepoint background foreground)
  "Write CODEPOINT at COL, ROW of SCREEN in a style of the palette colors
BACKGROUND and FOREGROUND, as a host's SGR sets them, and return the style's
id."
  (let ((style (lexter/model:intern-style
                (lexter/model:screen-styles screen)
                (lexter/model:make-style
                 :background (lexter/model:palette-color background)
                 :foreground (lexter/model:palette-color foreground)))))
    (lexter/model:write-char-at screen col row codepoint :style style)
    style))

;;; ============================================================
;;; Inspecting screens and first-edition grids  (LEXTER-D106)
;;; ============================================================
;;;
;;; A screen is read through the model's API, and a grid through its record
;;; accessors.

(defun screen-wide-p (screen col row)
  "True when the cell at COL, ROW of SCREEN is the left half of a double-width
character."
  (and (lexter/model:cell-wide-p screen col row)
       (not (lexter/model:cell-continuation-p screen col row))))

(defun screen-char (screen col row)
  "The content of the cell at COL, ROW of SCREEN: its first codepoint, 0 when
it is empty, or the continuation marker."
  (lexter/model:cell-content screen col row))

(defun grid-glyph (grid col row)
  "The atlas position of the first glyph of the record at COL, ROW of GRID, or
0 when it has none."
  (lexter/grid:cell-glyph grid col row))

(defun grid-wide-p (grid col row)
  "True when the cell at COL, ROW of GRID is the left half of a wide glyph."
  (lexter/grid:wide-left-p grid col row))

(defun grid-continuation-p (grid col row)
  "True when the cell at COL, ROW of GRID is the right half of a wide glyph."
  (lexter/grid:continuation-p grid col row))

(defun grid-swatch (grid col row)
  "The global swatch index of the record at COL, ROW of GRID."
  (lexter/grid:cell-swatch grid col row))

(defun grid-record (grid col row)
  "The record at COL, ROW of GRID, read in full as a plist."
  (lexter/manifests:read-plain-record (lexter/grid:display-grid-records grid)
                                      (+ (* row (lexter/grid:display-grid-cols grid)) col)))

(defun grid-cell-colors (grid col row &optional (store *store*))
  "The four palette indices of the swatch of the record at COL, ROW of GRID,
its global swatch index read through STORE."
  (multiple-value-list (lexter/swatches:store-swatch store (grid-swatch grid col row))))

(defun grid-cell-format (grid col row)
  "The format of the record at COL, ROW of GRID, a keyword."
  (lexter/manifests:record-format (lexter/grid:display-grid-records grid)
                                  (lexter/grid:cell-index grid col row)))

(defun grid-cell-inline-colors (grid col row)
  "The four colors, each #xRRGGBB, of the record at COL, ROW of GRID, of the
inline-color format (LEXTER-D82)."
  (multiple-value-list (lexter/manifests:inline-colors-of
                        (lexter/grid:display-grid-records grid)
                        (lexter/grid:cell-index grid col row))))

;;; ============================================================
;;; The GPU's copy of the swatch store  (LEXTER-D106)
;;; ============================================================
;;;
;;; Writing to the GPU needs a GL context, so the tests keep the GPU's copy of
;;; a store as a byte vector, and fill it as the renderer fills its buffer:
;;; by the spans that the renderer's own decision,
;;; LEXTER-SWATCHES:PLAN-SWATCH-UPLOADS, gives (src/renderer.lisp,
;;; UPLOAD-SWATCHES).

(defstruct (test-gpu (:constructor make-test-gpu ()))
  "The GPU's copy of a swatch store, and the renderer's records of it."
  (records (lexter/swatches:make-swatch-upload-records))
  (swatch-data (make-array (* 4 lexter/swatches:+store-size+)
                           :element-type '(unsigned-byte 8) :initial-element 0)))

(defun gpu-upload (gpu store)
  "Upload to GPU what the renderer would upload from STORE. Return the spans
uploaded, each (first count data start)."
  (let ((spans (lexter/swatches:plan-swatch-uploads store (test-gpu-records gpu))))
    (loop :for (first count data start) :in spans
          :do (replace (test-gpu-swatch-data gpu) data
                       :start1 (* 4 first) :start2 start :end2 (+ start (* 4 count))))
    spans))

(defun gpu-swatch (gpu index)
  "The four palette indices of global swatch INDEX in GPU's copy."
  (let ((data (test-gpu-swatch-data gpu)))
    (loop :for slot :below 4
          :collect (aref data (+ (* index 4) slot)))))

;;; ============================================================
;;; Async polling  (Square.md §7)
;;; ============================================================

(defun wait-for-predicate (predicate &key (timeout 2) (interval 0.01))
  "Poll PREDICATE until it returns true or TIMEOUT seconds elapse.
Return T on success, NIL on timeout."
  (let ((deadline (+ (get-internal-real-time)
                     (* timeout internal-time-units-per-second))))
    (loop
      (when (funcall predicate) (return t))
      (when (>= (get-internal-real-time) deadline) (return nil))
      (sleep interval))))

;;; ============================================================
;;; Loopback sockets  (Square.md §7, §13)
;;; ============================================================
;;;
;;; The protocol tests connect a real client to a peer in the same image, on
;;; an ephemeral port of the loopback interface: hermetic, with no server
;;; outside the test.

(defmacro with-loopback-listener ((listener port) &body body)
  "Run BODY with LISTENER bound to a socket listening on an ephemeral loopback
port, and PORT to that port; close the listener afterwards."
  `(let ((,listener (usocket:socket-listen "127.0.0.1" 0
                                           :reuse-address t
                                           :element-type '(unsigned-byte 8))))
     (unwind-protect
          (let ((,port (usocket:get-local-port ,listener)))
            ,@body)
       (usocket:socket-close ,listener))))

(defun accept-peer (listener &key (timeout 2))
  "Accept one connection on LISTENER within TIMEOUT seconds, and return its
socket; signal an error if none arrives."
  (or (and (usocket:wait-for-input listener :timeout timeout :ready-only t)
           (usocket:socket-accept listener :element-type '(unsigned-byte 8)))
      (error "No connection arrived at the loopback listener.")))

(defun peer-send (peer &rest parts)
  "Send PARTS, bytes or strings, from the PEER socket."
  (let ((stream (usocket:socket-stream peer)))
    (write-sequence (apply #'octets parts) stream)
    (force-output stream)))

(defun peer-receive (peer)
  "Read every byte now available on the PEER socket, without blocking."
  (let ((stream (usocket:socket-stream peer))
        (bytes '()))
    (loop :while (listen stream)
          :do (let ((b (read-byte stream nil nil)))
                (if b (push b bytes) (return))))
    (coerce (nreverse bytes) '(vector (unsigned-byte 8)))))

(defun exchange (peer poll &key (until (constantly nil)) (timeout 1))
  "Collect what reaches PEER while calling POLL, the client's side, until UNTIL
returns true of the bytes collected, or TIMEOUT seconds pass. Return the
bytes collected."
  (let ((received (make-array 0 :element-type '(unsigned-byte 8)
                                :adjustable t :fill-pointer 0)))
    (wait-for-predicate (lambda ()
                          (funcall poll)
                          (loop :for b :across (peer-receive peer)
                                :do (vector-push-extend b received))
                          (funcall until received))
                        :timeout timeout)
    (coerce received '(vector (unsigned-byte 8)))))

(defun bytes-contain-p (bytes &rest sequence)
  "True when BYTES contain SEQUENCE, a list of bytes and strings, in order."
  (search (apply #'octets sequence) bytes))

(defun count-occurrences (bytes &rest sequence)
  "The number of places at which SEQUENCE, bytes and strings, occurs in BYTES."
  (let ((pattern (apply #'octets sequence)))
    (loop :with start = 0
          :for pos = (search pattern bytes :start2 start)
          :while pos
          :count t
          :do (setf start (1+ pos)))))

;;; ============================================================
;;; Reading Lexter's source  (structural tests)
;;; ============================================================

(defun source-path (relative)
  "The path of RELATIVE within Lexter's source tree."
  (merge-pathnames relative (asdf:system-source-directory :lexter)))

(defun source-forms-named (operator relative-paths)
  "Return a list of (name . file) for each top-level form (OPERATOR name ...)
in the files RELATIVE-PATHS, read as text: a line that begins with
\"(OPERATOR \" gives the token that follows it."
  (let ((prefix (format nil "(~(~a~) " operator))
        (found '()))
    (dolist (relative relative-paths (nreverse found))
      (with-open-file (in (source-path relative))
        (loop :for line = (read-line in nil)
              :while line
              :when (and (>= (length line) (length prefix))
                         (string-equal prefix line :end2 (length prefix)))
                :do (let* ((start (length prefix))
                           (end (or (position-if (lambda (c) (member c '(#\Space #\) #\Tab)))
                                                 line :start start)
                                    (length line))))
                      (push (cons (string-downcase (subseq line start end)) relative)
                            found)))))))

;;; ============================================================
;;; The descriptor watcher  (LEXTER-DRAFT-frame-pacing-O2)
;;; ============================================================
;;;
;;; The watcher keeps the image's set of descriptors, and its thread, in
;;; global state, which a thread of its own reads; the fixture gives each
;;; test an empty set and no thread, and puts back what it found.

(defvar *pipes* nil "The pipes WITH-CLEAN-WATCHER's MAKE-TEST-PIPE made.")

(defun make-test-pipe ()
  "A pipe, as (read-end . write-end), closed when WITH-CLEAN-WATCHER ends."
  (multiple-value-bind (in out) (sb-posix:pipe)
    (push in *pipes*)
    (push out *pipes*)
    (cons in out)))

(defun write-test-byte (pipe)
  "Write a byte into PIPE."
  (let ((buf (octets "x")))
    (sb-sys:with-pinned-objects (buf)
      (sb-posix:write (cdr pipe) (sb-sys:vector-sap buf) 1))))

(defun read-test-bytes (pipe)
  "Read what PIPE holds, up to 64 bytes."
  (let ((buf (make-array 64 :element-type '(unsigned-byte 8))))
    (sb-sys:with-pinned-objects (buf)
      (sb-posix:read (car pipe) (sb-sys:vector-sap buf) 64))))

(defmacro with-clean-watcher (() &body body)
  "Run BODY with the descriptor watcher's set of descriptors empty and its
thread stopped, stopping any thread BODY starts and closing the pipes it
makes, and then put back the set the image had."
  (let ((saved (gensym "SAVED")))
    `(let ((,saved lexter/gui::*watched*)
           (*pipes* '()))
       (assert (zerop lexter/gui::*watcher-users*))
       (setf lexter/gui::*watched* (make-hash-table))
       (unwind-protect (progn ,@body)
         (loop :while (plusp lexter/gui::*watcher-users*)
               :do (lexter/gui:stop-descriptor-watcher))
         (dolist (fd *pipes*) (ignore-errors (sb-posix:close fd)))
         (setf lexter/gui::*watched* ,saved)))))

(defclass descriptor-pane (scripted-pane)
  ((descriptor :initarg :descriptor :initform nil)
   (alive :initform t :accessor descriptor-pane-alive))
  (:documentation "A scripted pane whose backend's output arrives on DESCRIPTOR,
   alive while ALIVE is true."))

(defmethod lexter/panes:vt-pane-backend-descriptor ((pane descriptor-pane))
  (slot-value pane 'descriptor))

(defmethod lexter/panes:vt-pane-backend-alive-p ((pane descriptor-pane))
  (descriptor-pane-alive pane))

(defun make-descriptor-pane (descriptor &key (reads 1))
  "A scripted pane, as MAKE-SCRIPTED-PANE makes, whose descriptor is
DESCRIPTOR."
  (let ((pane (make-instance 'descriptor-pane :width 5 :height 2 :descriptor descriptor
                                              :output (loop :repeat reads :collect (octets "abc")))))
    (lexter/panes:pane-initialize pane (make-test-atlas))
    pane))

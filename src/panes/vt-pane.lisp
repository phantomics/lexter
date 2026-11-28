;;;; VT terminal base pane: shared infrastructure for VT100/xterm emulation.
;;;;
;;;; This provides the screen model, VT handler, key encoding, and grid rendering
;;;; that is common to all VT-style terminal panes. Subclasses provide the I/O backend.

(in-package #:lexter/panes)

;;; --------------------------------------------------------------------------
;;; Constants and key sequences
;;; --------------------------------------------------------------------------

(defconstant +esc+ #x1B)

(defun %bytes (&rest values)
  "Create a (simple-array (unsigned-byte 8) (*)) from VALUES."
  (make-array (length values)
              :element-type '(unsigned-byte 8)
              :initial-contents values))

(defparameter *key-sequences*
  (list
   ;; Arrow keys
   (cons :up        (%bytes +esc+ #x5B #x41))
   (cons :down      (%bytes +esc+ #x5B #x42))
   (cons :right     (%bytes +esc+ #x5B #x43))
   (cons :left      (%bytes +esc+ #x5B #x44))
   ;; Navigation
   (cons :home      (%bytes +esc+ #x5B #x48))
   (cons :end       (%bytes +esc+ #x5B #x46))
   (cons :page-up   (%bytes +esc+ #x5B #x35 #x7E))
   (cons :page-down (%bytes +esc+ #x5B #x36 #x7E))
   (cons :insert    (%bytes +esc+ #x5B #x32 #x7E))
   (cons :delete    (%bytes +esc+ #x5B #x33 #x7E))
   ;; Function keys
   (cons :f1        (%bytes +esc+ #x4F #x50))
   (cons :f2        (%bytes +esc+ #x4F #x51))
   (cons :f3        (%bytes +esc+ #x4F #x52))
   (cons :f4        (%bytes +esc+ #x4F #x53))
   (cons :f5        (%bytes +esc+ #x5B #x31 #x35 #x7E))
   (cons :f6        (%bytes +esc+ #x5B #x31 #x37 #x7E))
   (cons :f7        (%bytes +esc+ #x5B #x31 #x38 #x7E))
   (cons :f8        (%bytes +esc+ #x5B #x31 #x39 #x7E))
   (cons :f9        (%bytes +esc+ #x5B #x32 #x30 #x7E))
   (cons :f10       (%bytes +esc+ #x5B #x32 #x31 #x7E))
   (cons :f11       (%bytes +esc+ #x5B #x32 #x33 #x7E))
   (cons :f12       (%bytes +esc+ #x5B #x32 #x34 #x7E))
   ;; Special
   (cons :backspace (%bytes #x7F))
   (cons :tab       (%bytes #x09))
   (cons :enter     (%bytes #x0D))
   (cons :escape    (%bytes +esc+)))
  "Mapping from GLFW key symbols to byte sequences.")

;;; --------------------------------------------------------------------------
;;; VT terminal base pane class
;;; --------------------------------------------------------------------------

(defclass vt-pane (pane)
  (;; Runtime state (set by pane-initialize or subclass)
   (screen      :accessor vt-pane-screen
                :initform nil
                :documentation "Screen model for this terminal.")
   (vt-handler  :accessor vt-pane-vt-handler
                :initform nil
                :documentation "VT parser/handler for this terminal.")
   (initialized :accessor vt-pane-initialized-p
                :initform nil
                :type boolean
                :documentation "Has pane-initialize been called?")
   ;; The palette slot the terminal draws in (LEXTER-D92)
   (palette-slot :initarg :palette-slot
                 :accessor vt-pane-palette-slot
                 :initform nil
                 :documentation "A palette slot the pane names, from 1 to the store's
                  last, so that panes may share one palette; the pane does not own
                  it. NIL for the slot the compositor's allocator gives the
                  terminal.")
   (allocated-palette-slot :accessor vt-pane-allocated-palette-slot
                           :initform 0
                           :documentation "The slot the compositor's allocator gave
                            the terminal, given back with its swatch range; 0, the
                            default palette, when none was free or no compositor
                            draws the pane.")
   ;; I/O buffers
   (read-buffer :accessor vt-pane-read-buffer
                :initform (make-array 4096 :element-type '(unsigned-byte 8))
                :documentation "Buffer for reading backend output.")
   (write-buffer :accessor vt-pane-write-buffer
                 :initform (make-array 8 :element-type '(unsigned-byte 8))
                 :documentation "Buffer for writing to backend.")
   (bytes-processed :reader pane-bytes-processed
                    :initform 0
                    :type fixnum
                    :documentation "Bytes of backend output processed since the pane
                     was made, which frame statistics count (LEXTER-0034).")
   (uc-scratch   :accessor vt-pane-uc-scratch
                 :initform (make-string 1)
                 :documentation "Scratch string for Unicode encoding."))
  (:documentation "Base class for VT100/xterm-style terminal panes.
   Provides screen model, VT handler, key encoding, and grid rendering.
   Subclasses implement the I/O backend via abstract methods."))

;;; --------------------------------------------------------------------------
;;; Abstract interface (subclasses must implement these)
;;; --------------------------------------------------------------------------

(defgeneric vt-pane-write-bytes (pane buffer &key end)
  (:documentation "Write bytes to the backend. BUFFER is an octet vector,
   END is the number of bytes to write (defaults to length of buffer)."))

(defgeneric vt-pane-read-bytes (pane buffer)
  (:documentation "Read available bytes from backend into BUFFER.
   Returns number of bytes read, or 0 if nothing available."))

(defgeneric vt-pane-backend-alive-p (pane)
  (:documentation "Return T if the backend connection is still alive."))

(defgeneric vt-pane-backend-destroy (pane)
  (:documentation "Tear down the backend connection."))

(defgeneric vt-pane-backend-descriptor (pane)
  (:documentation "The descriptor the backend's output arrives on, or NIL.")
  (:method (pane)
    (declare (ignore pane))
    nil))

(defgeneric vt-pane-backend-resize (pane cols rows)
  (:documentation "Notify the backend of a terminal size change."))

(defgeneric vt-pane-write-string (pane string)
  (:documentation "Write a string to the backend (for cursor reports etc)."))

;;; --------------------------------------------------------------------------
;;; UTF-8 encoding support
;;; --------------------------------------------------------------------------

(defvar *utf8-mapping*
  (babel::lookup-mapping babel::*string-vector-mappings* :utf-8))

;;; --------------------------------------------------------------------------
;;; Key encoding
;;; --------------------------------------------------------------------------

(defun %key-to-bytes (key mods buffer)
  "Convert a GLFW key press to bytes. Returns number of bytes written."
  (let ((ctrl-p  (member :control mods))
        (shift-p (member :shift   mods))
        (alt-p   (member :alt     mods)))
    (cond
      ;; Control+key combinations
      ((and ctrl-p (symbolp key))
       (let ((name (symbol-name key)))
         (when (and (= (length name) 1)
                    (alpha-char-p (char name 0)))
           (let ((code (- (char-code (char-upcase (char name 0))) 64)))
             (when (<= 1 code 26)
               (setf (aref buffer 0) code)
               (return-from %key-to-bytes 1))))))
      ;; Alt+key - send ESC prefix
      ((and alt-p (symbolp key))
       (let ((name (symbol-name key)))
         (when (and (= (length name) 1)
                    (alpha-char-p (char name 0)))
           (let ((ch (if shift-p
                         (char-upcase (char name 0))
                         (char-downcase (char name 0)))))
             (setf (aref buffer 0) +esc+
                   (aref buffer 1) (char-code ch))
             (return-from %key-to-bytes 2)))))
      ;; Special keys from table
      (t (let ((seq-form (assoc key *key-sequences*)))
           (when seq-form
             (loop :for cx :from 0
                   :for byte :across (cdr seq-form)
                   :do (setf (aref buffer cx) byte)
                   :finally (return-from %key-to-bytes cx))))))
    0))

;;; --------------------------------------------------------------------------
;;; VT handler callback factory
;;; --------------------------------------------------------------------------

(defun make-vt-pane-callback (pane)
  "Create callback function for VT handler events."
  (lambda (type data)
    (case type
      (:bell nil)  ; TODO: visual bell
      (:set-title
       (glfw:set-window-title data))
      (:report-cursor
       (when (vt-pane-backend-alive-p pane)
         (vt-pane-write-string pane data)))
      (otherwise nil))))

;;; --------------------------------------------------------------------------
;;; Initialization helper
;;; --------------------------------------------------------------------------

(defun vt-pane-init-screen (pane atlas &key (encoding :utf8) bold-as-bright)
  "Initialize the screen and VT handler for a vt-pane. Called by subclasses.
   ENCODING is :utf8 (default) or :cp437 (for BBS/DOS compatibility).
   BOLD-AS-BRIGHT when T draws bold text of palette colours 0-7 in colours
   8-15 (LEXTER-D125).
   Uses content-width and content-height so chrome panes reserve space for
   scroll bars, headers, and footers.
   The terminal takes a swatch table of its own from the store of the
   compositor that draws the pane, which its primary and alternate screens
   share; a screen made again, as TERMINAL-RESET makes it, first returns the
   old table's ranges (LEXTER-DRAFT-cell-model-revision-D24)."
  (%release-pane-swatches pane)
  (let ((slots (palette-slots-of pane)))
    (setf (vt-pane-allocated-palette-slot pane)
          (if (and slots (null (vt-pane-palette-slot pane)))
              (lexter/swatches:allocate-palette-slot slots pane)
              0)))
  (let* ((width (content-width pane))
         (height (content-height pane))
         (store (swatch-store-of pane))
         (screen (lexter/model:make-screen
                  :cols width :rows height
                  :swatches (and store (lexter/swatches:make-swatch-table store)))))
    ;; Store screen
    (setf (vt-pane-screen pane) screen)
    ;; Set up VT handler
    (setf (vt-pane-vt-handler pane)
          (lexter/vt-handler:make-vt-handler
           screen atlas
           :callback (make-vt-pane-callback pane)
           :encoding encoding
           :bold-as-bright bold-as-bright
           ;; The cursor the profile configures (LEXTER-O87)
           :cursor-style (pane-cursor-style pane)
           :cursor-blink (pane-cursor-blink pane)))
    (setf (vt-pane-initialized-p pane) t)
    screen))

;;; --------------------------------------------------------------------------
;;; Protocol implementations (shared by all VT panes)
;;; --------------------------------------------------------------------------

(defun vt-pane-active-screen (pane)
  "Return the VT handler's currently active screen (primary or alternate buffer),
   falling back to the pane's own screen slot before the handler exists. The
   render path must follow this rather than a cached slot so an alternate-screen
   swap (vim, less, htop, ...) becomes visible."
  (let ((handler (vt-pane-vt-handler pane)))
    (if handler
        (lexter/vt-handler:vt-handler-screen handler)
        (vt-pane-screen pane))))

(defmethod pane-flush ((pane vt-pane) grid)
  "Flush terminal screen content to grid at pane's offset.
   Uses content-row to account for header chrome."
  (let ((screen (vt-pane-active-screen pane))
        (handler (vt-pane-vt-handler pane)))
    (when screen
      ;; An empty cell is drawn in the atlas's empty glyph (LEXTER-D89,
      ;; LEXTER-O28), FLUSH-TO-DISPLAY's default
      (lexter/model:flush-to-display
       screen grid
       :atlas (and handler (lexter/vt-handler:vt-handler-atlas handler))
       :palette-slot (vt-pane-drawn-palette-slot pane)
       :col-offset (pane-col pane)
       :row-offset (content-row pane)))))

(defmethod pane-cursor-place ((pane vt-pane))
  "The column and row of the cursor of PANE's active screen."
  (let ((screen (vt-pane-active-screen pane)))
    (and screen (list (lexter/model:cursor-col screen) (lexter/model:cursor-row screen)))))

(defmethod pane-overlays ((pane vt-pane) grid overlays &key focused (blink-on t))
  "Add the cursor of PANE's active screen to OVERLAYS, at the pane's place in
   GRID (LEXTER-D93)."
  (let ((screen (vt-pane-active-screen pane)))
    (when screen
      (lexter/model:add-screen-cursor screen grid overlays
                                      :col-offset (pane-col pane)
                                      :row-offset (content-row pane)
                                      :focused focused :blink-on blink-on))))

(defun vt-pane-drawn-palette-slot (pane)
  "The palette slot PANE's terminal draws in: the slot the pane names, or else
   the one its allocator gave it (LEXTER-D92)."
  (or (vt-pane-palette-slot pane) (vt-pane-allocated-palette-slot pane)))

(defmethod pane-palette ((pane vt-pane))
  "Return the terminal's palette for GPU upload, its generation, and the slot
   it draws in.
   The active screen owns the palette, so the alternate buffer's palette is used
   while it is active and the primary's is restored on exit."
  (let ((screen (vt-pane-active-screen pane)))
    (when screen
      (values (lexter/model:screen-palette screen)
              (lexter/model:screen-palette-generation screen)
              (vt-pane-drawn-palette-slot pane)))))

(defmethod scroll-state ((pane vt-pane))
  "Return scroll state from the active screen's scrollback model.
   The alternate screen has no scrollback, so no scroll bar is shown in vim etc."
  (let ((screen (vt-pane-active-screen pane)))
    (when screen
      (values (+ (lexter/model:screen-rows screen)
                 (lexter/model:scrollback-lines screen))
              (lexter/model:scrollback-viewport-offset screen)
              (lexter/model:screen-rows screen)))))

(defmethod pane-handle-key ((pane vt-pane) key scancode action mods)
  "Send key sequence to terminal's backend."
  (declare (ignore scancode))
  (when (and (member action '(:press :repeat))
             (vt-pane-backend-alive-p pane))
    ;; %KEY-TO-BYTES always returns an integer; the OR is a defensive guard so a
    ;; future change can never feed NIL into PLUSP.
    (let ((n (or (%key-to-bytes key mods (vt-pane-write-buffer pane)) 0)))
      (when (plusp n)
        (vt-pane-write-bytes pane (vt-pane-write-buffer pane) :end n)
        t))))

(defmethod pane-handle-char ((pane vt-pane) codepoint)
  "Send UTF-8 encoded character to terminal's backend."
  (when (vt-pane-backend-alive-p pane)
    (setf (aref (vt-pane-uc-scratch pane) 0)
          (code-char (if (characterp codepoint) (char-code codepoint) codepoint)))
    (let ((n (funcall (babel::encoder *utf8-mapping*)
                      (vt-pane-uc-scratch pane) 0 1
                      (vt-pane-write-buffer pane) 0)))
      (vt-pane-write-bytes pane (vt-pane-write-buffer pane) :end n))
    t))

;;; --------------------------------------------------------------------------
;;; Mouse reporting (xterm modes 1000/1002/1003/1006)
;;; --------------------------------------------------------------------------

(defun %vt-pane-send-mouse (pane bytes)
  "Write a mouse report BYTES vector to the backend. Returns T."
  (when bytes
    (vt-pane-write-bytes pane bytes :end (length bytes))
    t))

(defmethod pane-handle-mouse-button ((pane vt-pane) col row button action mods)
  "Report a button event to the application when a mouse mode is active.
   Falls through (returns NIL) when no mode is active, so the compositor / APL
   layer can use the event for focus, selection, etc."
  (let ((handler (vt-pane-vt-handler pane)))
    (when (and handler (vt-pane-backend-alive-p pane)
               (lexter/vt-handler:vt-handler-mouse-tracking handler))
      (%vt-pane-send-mouse
       pane (lexter/vt-handler:mouse-report-bytes handler col row button action mods)))))

(defmethod pane-handle-mouse-motion ((pane vt-pane) col row buttons mods)
  "Report motion to the application. MOUSE-REPORT-BYTES gates by tracking level
   (ignored entirely for :normal, button-held-only for :button)."
  (let ((handler (vt-pane-vt-handler pane)))
    (when (and handler (vt-pane-backend-alive-p pane)
               (lexter/vt-handler:vt-handler-mouse-tracking handler))
      ;; Representative held button (xterm uses 3 = "no button" for bare motion).
      (let ((button (or (first buttons) 3)))
        (%vt-pane-send-mouse
         pane (lexter/vt-handler:mouse-report-bytes
               handler col row button :press mods :motion t))))))

(defmethod pane-handle-scroll ((pane vt-pane) col row dx dy mods)
  "Wheel precedence: (1) mouse mode active -> report as buttons 64-67;
   (2) no mode, alternate screen -> translate to arrow keys; (3) no mode,
   primary screen -> drive local scrollback."
  (let ((handler (vt-pane-vt-handler pane)))
    (cond
      ;; (1) Application requested mouse reporting.
      ((and handler (vt-pane-backend-alive-p pane)
            (lexter/vt-handler:vt-handler-mouse-tracking handler))
       (let ((button (cond ((plusp dy) 64) ((minusp dy) 65)
                           ((plusp dx) 66) ((minusp dx) 67) (t nil))))
         (when button
           (%vt-pane-send-mouse
            pane (lexter/vt-handler:mouse-report-bytes handler col row button :press mods)))))
      ;; (2) Alternate screen, no mode: wheel -> arrow keys, the pane's
      ;; lines-per-notch for each notch (LEXTER-DRAFT-pane-profiles-D7).
      ((and handler (lexter/vt-handler:vt-handler-in-alt-screen handler)
            (vt-pane-backend-alive-p pane))
       (let* ((key (cond ((plusp dy) :up) ((minusp dy) :down) (t nil)))
              (seq (and key (cdr (assoc key *key-sequences*)))))
         (when seq
           (dotimes (i (* (abs dy) (pane-wheel-scroll-lines pane)) t)
             (vt-pane-write-bytes pane seq :end (length seq))))))
      ;; (3) Primary screen, no mode: local scrollback.
      (t
       (%vt-pane-scroll-local pane dy)))))

(defun %vt-pane-scroll-local (pane dy)
  "Move the pane's view DY wheel notches through its history (positive = back
   in history), the pane's lines-per-notch for each notch, within the history.
   When the view moves, every row of the screen is marked for redrawing, since
   the flush draws a shifted view (LEXTER-DRAFT-pane-profiles-D5). Returns T if
   the view moved."
  (let ((screen (vt-pane-active-screen pane)))
    (when screen
      (let* ((offset (lexter/model:scrollback-viewport-offset screen))
             (new (lexter/model:set-scrollback-viewport
                   screen (+ offset (* dy (pane-wheel-scroll-lines pane))))))
        (when (/= new offset)
          (lexter/model:mark-screen-dirty screen)
          t)))))

(defmethod pane-process-output ((pane vt-pane) &key deadline reads)
  "Read and process the backend's output, a read buffer at a time, until none
   is waiting, DEADLINE has passed, or READS reads are made
   (LEXTER-DRAFT-frame-pacing-D1). Returns whether any was processed, and
   whether it stopped at a limit with more perhaps waiting."
  (unless (vt-pane-backend-alive-p pane)
    (return-from pane-process-output (values nil nil)))
  (let ((buf (vt-pane-read-buffer pane))
        (handler (vt-pane-vt-handler pane))
        (processed nil)
        (made 0))
    (declare (type fixnum made))
    (loop
      (let ((n (vt-pane-read-bytes pane buf)))
        (cond
          ((and n (> n 0))
           (lexter/vt-handler:process-output handler buf :start 0 :end n)
           (incf (slot-value pane 'bytes-processed) n)
           (incf made)
           (setf processed t)
           (when (or (and reads (>= made reads))
                     (and deadline (>= (lexter/frame-stats:now-ns) deadline)))
             (return (values t t))))
          (t
           (return (values processed nil))))))))

(defmethod pane-descriptor ((pane vt-pane))
  (vt-pane-backend-descriptor pane))

(defmethod pane-resize ((pane vt-pane) new-width new-height)
  "Resize terminal screen and notify backend.
   Uses content-width and content-height so chrome panes reserve space
   for scroll bars, headers, and footers."
  (setf (pane-width pane) new-width
        (pane-height pane) new-height)
  (let ((screen-width (content-width pane))
        (screen-height (content-height pane))
        (handler (vt-pane-vt-handler pane)))
    ;; Resize both the primary and alternate buffers (via the handler) so
    ;; returning from the alternate screen after a resize is correct.
    (cond (handler
           (lexter/vt-handler:vt-handler-resize-all handler screen-width screen-height))
          ((vt-pane-screen pane)
           (lexter/model:resize-screen (vt-pane-screen pane) screen-width screen-height)))
    (vt-pane-backend-resize pane screen-width screen-height)))

(defmethod pane-dirty-p ((pane vt-pane))
  "Check if the active terminal screen has dirty rows."
  (let ((screen (vt-pane-active-screen pane)))
    (and screen (lexter/model:any-row-dirty-p screen))))

(defmethod pane-mark-dirty ((pane vt-pane))
  "Mark every row of the active terminal screen dirty."
  (let ((screen (vt-pane-active-screen pane)))
    (when screen
      (lexter/model:mark-screen-dirty screen))))

(defun %release-pane-swatches (pane)
  "Return the ranges of the swatch table of PANE's terminal, if it has one,
   and the palette slot its allocator gave it (LEXTER-D92)."
  (let ((screen (vt-pane-screen pane))
        (slots (palette-slots-of pane)))
    (when screen
      (lexter/swatches:release-swatch-table (lexter/model:screen-swatches screen)))
    (when slots
      (lexter/swatches:release-palette-slot slots (vt-pane-allocated-palette-slot pane)))
    (setf (vt-pane-allocated-palette-slot pane) 0)))

(defmethod pane-destroy ((pane vt-pane))
  "Destroy the terminal's backend connection, and return its swatch table's
   ranges to the store."
  (vt-pane-backend-destroy pane)
  (%release-pane-swatches pane))

(defmethod pane-alive-p ((pane vt-pane))
  "Return T if the terminal's backend is still alive."
  (vt-pane-backend-alive-p pane))

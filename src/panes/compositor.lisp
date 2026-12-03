;;;; Compositor: main entry point and event loop for paned terminal.

(in-package #:lexter/panes)

;;; --------------------------------------------------------------------------
;;; Configuration
;;; --------------------------------------------------------------------------

(defvar *prefix-key* :f12
  "Key that activates pane meta-mode. Press this, then a command key.")

;;; --------------------------------------------------------------------------
;;; Compositor state
;;; --------------------------------------------------------------------------

(defstruct compositor
  "State for the pane compositor."
  ;; Workspaces
  (workspaces   '() :type list)
  (active-index 0   :type fixnum)
  ;; Rendering
  (atlas        nil)
  (display      nil)   ; the single display-grid
  (renderer     nil)
  (palette      nil)
  ;; The swatch store whose global indices the display grid holds: its display
  ;; table holds what is drawn at the level of the display, and each terminal
  ;; takes a table of its own (LEXTER-DRAFT-cell-model-revision-D24)
  (swatch-store (lexter/swatches:make-swatch-store))
  ;; The palette store's slots, which terminals take as they are made and give
  ;; back as they go (LEXTER-D92); the renderer's store is of the same size
  (palette-slots (lexter/swatches:make-palette-slots))
  ;; Dimensions (in cells)
  (cols         80  :type fixnum)
  (rows         24  :type fixnum)
  (cell-w       10  :type fixnum)
  (cell-h       18  :type fixnum)
  (pixel-scale  1   :type fixnum)
  ;; Meta-mode state
  (prefix-active nil :type boolean)
  ;; --- Mouse state ---
  ;; Last known cursor position in window pixels (the GLFW mouse-button callback
  ;; carries no coordinates, so we track them from the cursor-pos callback).
  (mouse-x 0.0d0 :type double-float)
  (mouse-y 0.0d0 :type double-float)
  ;; Pane that grabbed the pointer on button-press; receives all motion/release
  ;; until every button is released (drag capture). NIL when idle.
  (mouse-capture-pane nil)
  ;; Currently held xterm button codes (0 left, 1 middle, 2 right).
  (mouse-buttons '() :type list)
  ;; Last window cell a motion event was delivered for (cell-granularity dedupe);
  ;; (col . row) or NIL.
  (mouse-last-cell nil)
  ;; The overlay list drawn over the display grid, built at each frame from
  ;; the panes' instances (LEXTER-D93, LEXTER-DRAFT-overlay-list-log-D1), and
  ;; a copy of the bytes last drawn, so that a frame is drawn when it changes
  (overlays (lexter/overlays:make-overlay-list))
  (drawn-overlays (make-array 0 :element-type '(unsigned-byte 8))
                  :type (simple-array (unsigned-byte 8) (*)))
  ;; Whether the window has the keyboard; a pane has the focus only when its
  ;; window does (LEXTER-D144). True until the window reports otherwise, as a
  ;; hidden window never does
  (window-focused t :type boolean)
  ;; Temporary blinking (LEXTER-D147): each pane's last activity, by the
  ;; compositor's clock, and its cursor's place at the last frame; and the
  ;; pane that last had the focus, so that gaining it is activity
  (cursor-activity (make-hash-table :test 'eq))
  (cursor-places (make-hash-table :test 'eq))
  (focus-holder nil)
  ;; The palette store kept for frames drawn on the CPU when the caller asks
  ;; for it, and each slot's owner and generation as last copied
  ;; (LEXTER-DRAFT-cpu-renderer-log-D3); NIL until then
  (palette-cache nil)
  (palette-cache-owners nil)
  (palette-cache-generations nil)
  ;; The steady clock of blinking text (LEXTER-D94, LEXTER-D148)
  (cursor-blink-on t :type boolean)
  (cursor-blink-time 0.0 :type single-float)
  ;; The two clocks that cycle the colors of tile cells (LEXTER-D95): the
  ;; seconds they have run, their steps, and whether the composed grid holds
  ;; a cell that cycles, which only then makes their steps draw frames
  (cycle-time 0d0 :type double-float)
  (cycle-steps (list 0 0) :type list)
  (cycling nil :type boolean)
  ;; The tile palette that the tile sets of the tile format are bound to, in
  ;; a palette slot of its own (LEXTER-DRAFT-tile-format-D3), or NIL
  (tile-palette nil)
  ;; Loop control
  (running      nil :type boolean)
  ;; Pending resize
  (resize-pending nil :type boolean)
  (resize-cols    0   :type fixnum)
  (resize-rows    0   :type fixnum)
  ;; --- GUI iteration state (Approach B) ---
  ;; GLFW window + OpenGL context owned by this compositor
  (window       nil)
  (win-w        0   :type fixnum)
  (win-h        0   :type fixnum)
  ;; Frame timing carried across ticks (glfw:get-time is a double)
  (last-tick-time 0.0d0 :type double-float)
  ;; --- Configuration (consumed by gui-initialize) ---
  (fonts        nil :type list)
  (font-path    "../terminus-18n.pcf")
  (title        "lexter panes" :type string)
  ;; Key that activates meta-mode; NIL disables meta-mode, so every key
  ;; reaches the focused pane (the standalone terminal).
  (prefix-key   :f12)
  ;; When NIL, the GLFW window is created hidden (offscreen capture / testing).
  (visible      t   :type boolean)
  ;; When T, the compositor keeps running although no pane has a live backend:
  ;; a headless replay terminal is fed through its VT handler instead
  ;; (LEXTER-O41).
  (headless     nil :type boolean)
  ;; Called with the compositor and the new columns and rows after the window
  ;; is resized, to lay out the panes; NIL leaves the panes as they are.
  (layout-fn    nil :type (or null function))
  ;; The compositor's private profile of settings, which every pane inherits
  ;; through its workspace (profile.lisp)
  (profile      (make-instance 'pane-profile))
  ;; How character widths are decided: the atlas fits its glyphs to this
  ;; policy, and every VT handler on the atlas follows it (LEXTER-D117)
  (width-policy lexter/width:*default-width-policy*)
  ;; The atlas's column count, or NIL to choose it from the GPU's maximum
  ;; texture size; a fixture fixes it, so that glyph positions do not depend
  ;; on the machine (LEXTER-D108)
  (atlas-cols   nil :type (or null (integer 2)))
  ;; Tile sets packed into the atlas after the fonts' glyphs
  ;; (LEXTER-DRAFT-glyph-tiles-D1)
  (tile-sets    nil :type list)
  ;; True from the panes' initialization until GUI-DESTROY releases them
  (assembled    nil :type boolean)
  ;; Frame statistics, while they are on (ENABLE-FRAME-STATS); NIL by default,
  ;; when a tick records nothing (LEXTER-0034)
  (frame-stats  nil :type (or null lexter/frame-stats:frame-stats))
  ;; Frame pacing (LEXTER-DRAFT-frame-pacing-D2): the refresh rate of the
  ;; primary monitor's video mode, read when the window is made; the time of
  ;; the last frame, by LEXTER/FRAME-STATS:NOW-NS, or NIL before the first;
  ;; and whether something has changed since it, and the blink clock moved
  (monitor-refresh 0 :type (real 0))
  (last-frame    nil :type (or null fixnum))
  (frame-pending nil :type boolean)
  (clock-moved   nil :type boolean)
  ;; The nanoseconds the last frame took to draw, from its flush to its swap,
  ;; and whether output was still waiting when the last tick stopped reading:
  ;; while it is, frames are spaced by their cost (DRAWING-SHARE)
  (last-frame-cost 0 :type fixnum)
  (output-waiting nil :type boolean)
  ;; The swap interval applied to the window, NIL before one is; and whether
  ;; a desktop compositor presented windows when last asked, and when that
  ;; was (LEXTER-DRAFT-frame-pacing-O1)
  (swap-interval nil :type (or null (integer 0 1)))
  (compositing nil :type boolean)
  (compositing-checked nil :type (or null fixnum))
  ;; Waiting (LEXTER-DRAFT-frame-pacing-D3): whether an event has come since
  ;; the overlay list was last built, which may change it; the panes whose
  ;; last read stopped with output still waiting; and the panes that have
  ;; processed output since their descriptors were last armed
  ;; (LEXTER-DRAFT-frame-pacing-O2)
  (input-pending nil :type boolean)
  (panes-waiting (make-hash-table :test 'eq))
  (panes-read (make-hash-table :test 'eq)))

(defmethod own-profile ((comp compositor))
  (compositor-profile comp))

(defun active-workspace (comp)
  "Return the currently active workspace."
  (nth (compositor-active-index comp) (compositor-workspaces comp)))

;;; --------------------------------------------------------------------------
;;; Cursor blink
;;; --------------------------------------------------------------------------

(defun clear-overlay-list* (comp)
  "Empty COMP's overlay list, and return it."
  (lexter/overlays:clear-overlay-list (compositor-overlays comp)))

(defun %compositor-setting (comp setting)
  "The value of SETTING in COMP's profile chain, or the setting's default."
  (multiple-value-bind (value found) (%profile-chain-value (compositor-profile comp) setting)
    (if found value (getf (%setting-spec setting) :default))))

(defun %compositor-clock (comp)
  "COMP's clock, in seconds: the time of its last tick."
  (compositor-last-tick-time comp))

(defun note-cursor-activity (comp pane)
  "Record activity in PANE now, by COMP's clock, so that its cursor shows and
   blinks again from now (LEXTER-D147)."
  (setf (gethash pane (compositor-cursor-activity comp)) (%compositor-clock comp)))

(defun %cursor-blink-on (comp pane)
  "Whether PANE's cursor is in the shown phase of its own blinking, by the
   time since its last activity (LEXTER-D147, LEXTER-D148)."
  (let ((activity (gethash pane (compositor-cursor-activity comp))))
    (or (null activity)
        (lexter/overlays:cursor-phase-on-p (- (%compositor-clock comp) activity)
                                           (pane-blink-interval pane)
                                           (pane-cursor-blink-timeout pane)))))

(defun %note-pane-activity (comp workspace)
  "Record as activity, for the panes of WORKSPACE, a cursor found at another
   place than at the last frame, and the focus gained by a pane, its
   workspace's focused pane while the window has the keyboard (LEXTER-D147)."
  (let ((places (compositor-cursor-places comp))
        (holder (and (compositor-window-focused comp) (focused-pane workspace))))
    (dolist (pane (workspace-panes workspace))
      (let ((place (pane-cursor-place pane)))
        (unless (equal place (gethash pane places))
          (setf (gethash pane places) place)
          (note-cursor-activity comp pane))))
    (unless (eq holder (compositor-focus-holder comp))
      (setf (compositor-focus-holder comp) holder)
      (when holder
        (note-cursor-activity comp holder)))))

(defun %build-overlays (comp workspace &key fixed-phase)
  "Build COMP's overlay list afresh from the instances of WORKSPACE's panes,
   over the display grid they were flushed into: the panes in workspace
   order, the focused pane last, so that its cursor is drawn over any
   neighbour; the focused pane has the focus only while the window does
   (LEXTER-DRAFT-overlay-list-log-D1, LEXTER-D144). Each cursor blinks in its
   pane's own phase, after the pane's activity (LEXTER-D147); with
   FIXED-PHASE every cursor is shown, and no activity is recorded, as the
   test rig draws a cursor at rest. Returns the list."
  (unless fixed-phase
    (%note-pane-activity comp workspace))
  (let ((overlays (clear-overlay-list* comp))
        (grid (compositor-display comp))
        (focused (focused-pane workspace)))
    (flet ((blink-on (pane) (or fixed-phase (%cursor-blink-on comp pane))))
      (dolist (pane (workspace-panes workspace))
        (unless (eq pane focused)
          (pane-overlays pane grid overlays :focused nil :blink-on (blink-on pane))))
      (when focused
        (pane-overlays focused grid overlays :focused (compositor-window-focused comp)
                                             :blink-on (blink-on focused))))
    overlays))

(defun compositor-build-overlays (comp &key fixed-phase)
  "Build COMP's overlay list over its display grid from its active
   workspace, as a frame does (%BUILD-OVERLAYS), at the time of COMP's clock,
   COMPOSITOR-LAST-TICK-TIME, and return it."
  (let ((ws (active-workspace comp)))
    (if ws
        (%build-overlays comp ws :fixed-phase fixed-phase)
        (clear-overlay-list* comp))))

(defun %overlays-changed-p (comp)
  "True when COMP's overlay list differs from the one last drawn."
  (let* ((overlays (compositor-overlays comp))
         (n (* (lexter/overlays:overlay-list-count overlays) lexter/manifests:+overlay-bytes+))
         (drawn (compositor-drawn-overlays comp)))
    (not (and (= n (length drawn))
              (not (mismatch drawn (lexter/overlays:overlay-list-instances overlays) :end2 n))))))

(defun %note-overlays-drawn (comp)
  "Keep a copy of the bytes of COMP's overlay list, as it was drawn."
  (let ((overlays (compositor-overlays comp)))
    (setf (compositor-drawn-overlays comp)
          (subseq (lexter/overlays:overlay-list-instances overlays)
                  0 (* (lexter/overlays:overlay-list-count overlays)
                       lexter/manifests:+overlay-bytes+)))))

(defun %cycle-step-seconds (comp)
  "The seconds between steps of COMP's two cycle clocks, by its setting
   CYCLE-RATES, steps a second."
  (mapcar (lambda (rate) (/ 1d0 rate)) (%compositor-setting comp 'cycle-rates)))

(defun update-compositor-cycles (comp dt)
  "Run COMP's cycle clocks on by DT seconds; returns true when either takes a
   step while the composed grid holds a cell that cycles (LEXTER-D95)."
  (incf (compositor-cycle-time comp) (coerce dt 'double-float))
  (let ((steps (mapcar (lambda (period) (floor (compositor-cycle-time comp) period))
                       (%cycle-step-seconds comp))))
    (prog1 (and (compositor-cycling comp)
                (not (equal steps (compositor-cycle-steps comp))))
      (setf (compositor-cycle-steps comp) steps))))

(defun %seconds-to-cycle-step (comp)
  "The seconds until either of COMP's cycle clocks next takes a step."
  (reduce #'min (mapcar (lambda (period)
                          (- period (mod (compositor-cycle-time comp) period)))
                        (%cycle-step-seconds comp))))

(defun update-compositor-blink (comp dt)
  "Update cursor blink state. Returns T if toggled."
  (incf (compositor-cursor-blink-time comp) dt)
  (when (>= (compositor-cursor-blink-time comp)
            (%compositor-setting comp 'blink-interval))
    (setf (compositor-cursor-blink-time comp) 0.0
          (compositor-cursor-blink-on comp)
          (not (compositor-cursor-blink-on comp)))
    t))

;;; --------------------------------------------------------------------------
;;; Key handling
;;; --------------------------------------------------------------------------

(defun handle-compositor-key (comp key scancode action mods)
  "Route key events: prefix mode or to focused pane. The prefix key is COMP's
   own, so that compositors in one image do not share it; a compositor whose
   prefix key is NIL has no meta mode."
  (when (eq action :press)
    (cond
      ;; Prefix key activates meta mode
      ((and (compositor-prefix-key comp) (eq key (compositor-prefix-key comp)))
       (setf (compositor-prefix-active comp) t)
       (return-from handle-compositor-key))
      ;; In meta mode: interpret as compositor command
      ((compositor-prefix-active comp)
       (setf (compositor-prefix-active comp) nil)
       (handle-meta-command comp key mods)
       (return-from handle-compositor-key))))
  ;; Normal mode: delegate to focused pane, a key being activity that keeps
  ;; its cursor solid (LEXTER-D147)
  (let* ((ws (active-workspace comp))
         (pane (when ws (focused-pane ws))))
    (when pane
      (unless (eq action :release)
        (note-cursor-activity comp pane))
      (pane-handle-key pane key scancode action mods))))

(defun handle-meta-command (comp key mods)
  "Handle a meta-mode command after prefix key."
  (declare (ignore mods))
  (let ((ws (active-workspace comp)))
    (case key
      ;; Focus navigation
      (:right (when ws (focus-next ws)))
      (:left  (when ws (focus-prev ws)))
      (:down  (when ws (focus-next ws)))
      (:up    (when ws (focus-prev ws)))
      ;; Workspace switching (number keys)
      (:1 (switch-workspace comp 0))
      (:2 (switch-workspace comp 1))
      (:3 (switch-workspace comp 2))
      (:4 (switch-workspace comp 3))
      (:5 (switch-workspace comp 4))
      (:6 (switch-workspace comp 5))
      (:7 (switch-workspace comp 6))
      (:8 (switch-workspace comp 7))
      (:9 (switch-workspace comp 8))
      ;; Escape from meta mode (do nothing)
      (:escape nil)
      (otherwise nil))))

(defun switch-workspace (comp index)
  "Switch to workspace at INDEX if it exists. The grid is cleared, and every
   pane of the new workspace and its decorations are marked dirty, so that the
   next frame repaints the workspace whole, as an alternate-screen swap does
   (LEXTER-D71)."
  (when (< index (length (compositor-workspaces comp)))
    (setf (compositor-active-index comp) index)
    (clear-grid (compositor-display comp))
    (let ((ws (active-workspace comp)))
      (dolist (pane (workspace-panes ws))
        (pane-mark-dirty pane))
      (mark-decorations-dirty ws))))

(defun handle-compositor-char (comp codepoint)
  "Route character input to focused pane."
  (let* ((ws (active-workspace comp))
         (pane (when ws (focused-pane ws))))
    (when pane
      (note-cursor-activity comp pane)
      (pane-handle-char pane codepoint))))

;;; --------------------------------------------------------------------------
;;; Mouse handling
;;; --------------------------------------------------------------------------

;; GLFW decodes mouse buttons to :left / :right / :3(middle); GLFW's button
;; order (0 left, 1 right, 2 middle) differs from xterm's (0 left, 1 middle,
;; 2 right). Map by keyword so we are robust to either decoding.
(defparameter *glfw->xterm-button*
  '((:left . 0) (:1 . 0)
    (:3 . 1) (:middle . 1)
    (:right . 2) (:2 . 2)
    (:4 . 64) (:5 . 65))
  "Maps a cl-glfw3 mouse-button keyword to an xterm button code.")

(defun %glfw-button->xterm (button-kw)
  "Translate a GLFW mouse-button keyword to an xterm button code, or NIL."
  (cdr (assoc button-kw *glfw->xterm-button*)))

(defun compositor-pixel->cell (comp x y)
  "Convert window pixel coordinates X,Y to 0-based window cell (col,row),
   clamped to the grid. Returns (values col row)."
  (let* ((cw (* (compositor-cell-w comp) (compositor-pixel-scale comp)))
         (ch (* (compositor-cell-h comp) (compositor-pixel-scale comp)))
         (col (floor x cw))
         (row (floor y ch)))
    (values (max 0 (min (1- (compositor-cols comp)) col))
            (max 0 (min (1- (compositor-rows comp)) row)))))

(defun compositor-pane-at (comp col row)
  "Return the active-workspace pane whose grid rectangle contains window cell
   (COL,ROW), or NIL. First match wins (panes are expected to be disjoint)."
  (let ((ws (active-workspace comp)))
    (when ws
      (dolist (pane (workspace-panes ws))
        (let ((c0 (pane-col pane)) (r0 (pane-row pane)))
          (when (and (<= c0 col (+ c0 (pane-width pane) -1))
                     (<= r0 row (+ r0 (pane-height pane) -1)))
            (return pane)))))))

(defun pane-content-cell (pane wincol winrow)
  "Translate window cell (WINCOL,WINROW) into PANE content-space cells.
   Returns (values ccol crow inside-p) where INSIDE-P is true only when the
   point lands within the pane's content area (excluding header/scroll chrome)."
  (let* ((ccol (- wincol (pane-col pane)))
         (crow (- winrow (content-row pane)))
         (inside (and (<= 0 ccol) (< ccol (content-width pane))
                      (<= 0 crow) (< crow (content-height pane)))))
    (values ccol crow inside)))

(defun %compositor-deliver-button (comp pane wincol winrow button action mods)
  "Deliver a button event to PANE in its content space, if inside its content."
  (when pane
    (multiple-value-bind (ccol crow inside) (pane-content-cell pane wincol winrow)
      (when inside
        (pane-handle-mouse-button pane ccol crow button action mods)))))

(defun handle-compositor-mouse-button (comp button-kw action mods)
  "Route a GLFW mouse button event: focus + drag-capture + delivery."
  (let ((button (%glfw-button->xterm button-kw)))
    (when button
      (multiple-value-bind (col row) (compositor-pixel->cell comp
                                                             (compositor-mouse-x comp)
                                                             (compositor-mouse-y comp))
        (cond
          ((eq action :press)
           (pushnew button (compositor-mouse-buttons comp))
           (let ((pane (compositor-pane-at comp col row)))
             ;; Capture the pointer for the drag and focus the pane on click.
             (setf (compositor-mouse-capture-pane comp) pane)
             (when (and pane (pane-focusable pane))
               (let ((ws (active-workspace comp)))
                 (when ws (focus-pane ws pane))))
             (%compositor-deliver-button comp pane col row button :press mods)))
          (t ; :release -> goes to the capturing pane (or pane under cursor)
           (setf (compositor-mouse-buttons comp)
                 (remove button (compositor-mouse-buttons comp)))
           (let ((pane (or (compositor-mouse-capture-pane comp)
                           (compositor-pane-at comp col row))))
             (%compositor-deliver-button comp pane col row button :release mods))
           ;; Release the grab once no buttons remain held.
           (when (null (compositor-mouse-buttons comp))
             (setf (compositor-mouse-capture-pane comp) nil))))))))

(defun handle-compositor-cursor-pos (comp x y)
  "Track the cursor and deliver per-cell motion to the captured / hovered pane."
  (setf (compositor-mouse-x comp) x
        (compositor-mouse-y comp) y)
  (multiple-value-bind (col row) (compositor-pixel->cell comp x y)
    (let ((last (compositor-mouse-last-cell comp)))
      (unless (and last (= (car last) col) (= (cdr last) row))
        (setf (compositor-mouse-last-cell comp) (cons col row))
        (let ((pane (or (compositor-mouse-capture-pane comp)
                        (compositor-pane-at comp col row))))
          (when pane
            (multiple-value-bind (ccol crow inside) (pane-content-cell pane col row)
              (when inside
                ;; GLFW cursor-pos carries no modifier state; pass NIL.
                (pane-handle-mouse-motion pane ccol crow
                                          (compositor-mouse-buttons comp) nil)))))))))

(defun handle-compositor-scroll (comp dx dy)
  "Route a scroll-wheel event to the captured / hovered pane."
  (multiple-value-bind (col row) (compositor-pixel->cell comp
                                                         (compositor-mouse-x comp)
                                                         (compositor-mouse-y comp))
    (let ((pane (or (compositor-mouse-capture-pane comp)
                    (compositor-pane-at comp col row))))
      (when pane
        (multiple-value-bind (ccol crow inside) (pane-content-cell pane col row)
          (when inside
            (pane-handle-scroll pane ccol crow (round dx) (round dy) nil)))))))

;;; --------------------------------------------------------------------------
;;; Resize handling
;;; --------------------------------------------------------------------------

(defun schedule-compositor-resize (comp new-cols new-rows)
  "Schedule a resize for the next loop iteration."
  (setf (compositor-resize-cols comp) new-cols
        (compositor-resize-rows comp) new-rows
        (compositor-resize-pending comp) t))

(defun compositor-target-size (comp)
  "The columns and rows COMP will have at its next tick: those of a resize
   pending, or else those it has."
  (if (compositor-resize-pending comp)
      (values (compositor-resize-cols comp) (compositor-resize-rows comp))
      (values (compositor-cols comp) (compositor-rows comp))))

(defun note-framebuffer-size (comp width height)
  "Schedule a resize of COMP to the cells a framebuffer of WIDTH by HEIGHT
   pixels holds, when they differ from those it will have: a size is
   compared with a resize still pending, so that a window shrunk and
   restored before the next tick is restored. Returns true when the cells
   change."
  (let* ((scale (compositor-pixel-scale comp))
         (new-cols (floor width (* (compositor-cell-w comp) scale)))
         (new-rows (floor height (* (compositor-cell-h comp) scale))))
    (multiple-value-bind (cols rows) (compositor-target-size comp)
      (when (and (> new-cols 0) (> new-rows 0)
                 (or (/= new-cols cols) (/= new-rows rows)))
        (schedule-compositor-resize comp new-cols new-rows)
        t))))

(defun handle-compositor-resize (comp)
  "Process a pending resize. A resize to the size COMP has, as when a window
   is shrunk and restored before the tick, only clears it."
  (let ((new-cols (compositor-resize-cols comp))
        (new-rows (compositor-resize-rows comp)))
    (when (and (= new-cols (compositor-cols comp))
               (= new-rows (compositor-rows comp)))
      (setf (compositor-resize-pending comp) nil)
      (return-from handle-compositor-resize nil))
    (setf (compositor-cols comp) new-cols
          (compositor-rows comp) new-rows
          (compositor-resize-pending comp) nil)
    ;; Resize the display grid
    (lexter/grid:resize-grid (compositor-display comp) new-cols new-rows
                              :blank-glyph lexter/atlas:+empty-glyph-position+)
    ;; Mark all workspaces' decorations dirty (layout changed)
    (dolist (ws (compositor-workspaces comp))
      (mark-decorations-dirty ws))
    ;; Lay out the panes for the new size when a layout function is given;
    ;; otherwise pane sizes are the user's responsibility, since they provide
    ;; the layout. Everything is marked dirty so it gets redrawn.
    (when (compositor-layout-fn comp)
      (funcall (compositor-layout-fn comp) comp new-cols new-rows))
    (lexter/grid:touch-all-rows (compositor-display comp))))

;;; --------------------------------------------------------------------------
;;; Windows and their callbacks
;;; --------------------------------------------------------------------------
;;;
;;; GLFW's callbacks are alien callbacks, which SBCL keeps for the life of the
;;; image, with everything they close over. They are defined once, here, and
;;; find the compositor of the window an event is for in a table, which a
;;; compositor joins when its window is made and leaves when it is destroyed,
;;; so that a destroyed compositor is collected, and every window's events
;;; reach its own compositor.

(defvar *window-compositors* (make-hash-table)
  "The compositor of each window, by the address of the window's GLFW
   handle.")

(defun register-compositor-window (comp window)
  "Make COMP the compositor of WINDOW's events."
  (setf (gethash (cffi:pointer-address window) *window-compositors*) comp))

(defun unregister-compositor-window (window)
  "Forget the compositor of WINDOW's events."
  (remhash (cffi:pointer-address window) *window-compositors*))

(defun window-compositor (window)
  "The compositor of WINDOW's events, or NIL."
  (values (gethash (cffi:pointer-address window) *window-compositors*)))

(defun %event-compositor (window)
  "The compositor of WINDOW's events, or NIL, noting that an event came,
   which may change its overlay list (LEXTER-DRAFT-frame-pacing-D3)."
  (let ((comp (window-compositor window)))
    (when comp
      (setf (compositor-input-pending comp) t))
    comp))

(glfw:def-key-callback compositor-key-callback (window key scancode action mods)
  (let ((comp (%event-compositor window)))
    (when comp
      (handle-compositor-key comp key scancode action mods))))

(glfw:def-char-callback compositor-char-callback (window codepoint)
  (let ((comp (%event-compositor window)))
    (when comp
      (handle-compositor-char comp codepoint))))

(glfw:def-mouse-button-callback compositor-mouse-button-callback (window button action mod-keys)
  (let ((comp (%event-compositor window)))
    (when comp
      (handle-compositor-mouse-button comp button action mod-keys))))

(glfw:def-cursor-pos-callback compositor-cursor-pos-callback (window x y)
  (let ((comp (%event-compositor window)))
    (when comp
      (handle-compositor-cursor-pos comp x y))))

(glfw:def-scroll-callback compositor-scroll-callback (window x y)
  (let ((comp (%event-compositor window)))
    (when comp
      (handle-compositor-scroll comp x y))))

(glfw:def-framebuffer-size-callback compositor-framebuffer-size-callback (window width height)
  (let ((comp (%event-compositor window)))
    (when (and comp (note-framebuffer-size comp width height)
               (compositor-renderer comp))
      (gl:viewport 0 0 width height)
      (lexter/renderer:update-viewport (compositor-renderer comp) width height))))

(glfw:def-window-focus-callback compositor-focus-callback (window focusedp)
  ;; A pane has the focus only while its window does (LEXTER-D144)
  (let ((comp (%event-compositor window)))
    (when comp
      (setf (compositor-window-focused comp) (and focusedp t)))))

(defun %set-compositor-callbacks (window)
  "Give WINDOW the compositor's callbacks."
  (glfw:set-key-callback 'compositor-key-callback window)
  (glfw:set-char-callback 'compositor-char-callback window)
  (glfw:set-mouse-button-callback 'compositor-mouse-button-callback window)
  (glfw:set-cursor-position-callback 'compositor-cursor-pos-callback window)
  (glfw:set-scroll-callback 'compositor-scroll-callback window)
  (glfw:set-framebuffer-size-callback 'compositor-framebuffer-size-callback window)
  (glfw:set-window-focus-callback 'compositor-focus-callback window))

;;; --------------------------------------------------------------------------
;;; Frame statistics (LEXTER-0034)
;;; --------------------------------------------------------------------------

(defun enable-frame-stats (comp &key (capacity 4096) gpu-timers)
  "Turn on COMP's frame statistics, holding its last CAPACITY ticks, and,
   when GPU-TIMERS is true, the GPU timer queries of its renderer, whose GL
   context is made current. Statistics already on are kept, and reset.
   Returns the statistics."
  (let ((stats (or (compositor-frame-stats comp)
                   (setf (compositor-frame-stats comp)
                         (lexter/frame-stats:make-frame-stats :capacity capacity)))))
    (when gpu-timers
      (when (compositor-window comp)
        (glfw:make-context-current (compositor-window comp)))
      (lexter/renderer:enable-gpu-timers (compositor-renderer comp)))
    (lexter/frame-stats:reset-frame-stats stats)))

(defun disable-frame-stats (comp)
  "Turn off COMP's frame statistics and its renderer's GPU timer queries.
   Returns the statistics, as they last were, or NIL."
  (let ((stats (compositor-frame-stats comp))
        (renderer (compositor-renderer comp)))
    (when (and renderer (lexter/renderer:gpu-timers-enabled-p renderer))
      (when (compositor-window comp)
        (glfw:make-context-current (compositor-window comp)))
      (lexter/renderer:disable-gpu-timers renderer))
    (setf (compositor-frame-stats comp) nil)
    stats))

(defun %compositor-bytes-processed (comp)
  "The bytes of output every pane of COMP has processed."
  (let ((bytes 0))
    (declare (type fixnum bytes))
    (dolist (ws (compositor-workspaces comp) bytes)
      (dolist (pane (workspace-panes ws))
        (incf bytes (pane-bytes-processed pane))))))

;;; --------------------------------------------------------------------------
;;; Frame pacing (LEXTER-DRAFT-frame-pacing)
;;; --------------------------------------------------------------------------
;;;
;;; A compositor draws a frame only when something changed and a frame is
;;; due, a refresh interval after the last (LEXTER-DRAFT-frame-pacing-D2);
;;; until then its ticks read output, the panes in turn, until the next frame
;;; is due, and for 2 ms at least (LEXTER-DRAFT-frame-pacing-D1,
;;; LEXTER-DRAFT-frame-pacing-O3).

(defconstant +default-refresh-rate+ 60
  "The refresh rate taken when a monitor reports none, as a virtual X server
   does (LEXTER-DRAFT-frame-pacing-O4).")

(defconstant +minimum-read-ns+ 2000000
  "The least time a tick reads output for, so that a tick already late still
   reads (LEXTER-DRAFT-frame-pacing-O3).")

(defun frame-interval-ns (monitor-rate frame-rate)
  "The nanoseconds between frames for a monitor refreshing MONITOR-RATE times
   a second, 0 for unknown, and a FRAME-RATE setting, NIL for none, which may
   lower the rate but never raise it (LEXTER-DRAFT-frame-pacing-O4)."
  (let ((rate (if (and monitor-rate (plusp monitor-rate)) monitor-rate +default-refresh-rate+)))
    (when (and frame-rate (< frame-rate rate))
      (setf rate frame-rate))
    (round 1000000000 rate)))

(defun %primary-monitor-refresh ()
  "The refresh rate of the primary monitor's video mode, as exactly as the
   platform gives it (MONITOR-REFRESH-RATE), or 0."
  (or (ignore-errors (monitor-refresh-rate (glfw:get-primary-monitor)))
      0))

(defun compositor-frame-interval-ns (comp)
  "The nanoseconds between COMP's frames."
  (frame-interval-ns (compositor-monitor-refresh comp)
                     (%compositor-setting comp 'frame-rate)))

(defun compositor-next-frame-ns (comp)
  "When COMP's next frame is due: a frame interval after its last, or at
   once before its first. While output is still waiting, no sooner than the
   last frame's drawing time divided by the drawing share after it, so that
   a stream keeps most of its rate of parsing."
  (let ((last (compositor-last-frame comp)))
    (if (null last)
        0
        (+ last
           (let ((interval (compositor-frame-interval-ns comp)))
             (if (compositor-output-waiting comp)
                 (max interval (round (compositor-last-frame-cost comp)
                                      (%compositor-setting comp 'drawing-share)))
                 interval))))))

(defun compositor-frame-due-p (comp now)
  "True when a frame of COMP is due at NOW."
  (>= now (compositor-next-frame-ns comp)))

(defun compositor-read-deadline (comp now)
  "Until when COMP's tick at NOW reads output: until its next frame is due,
   for +MINIMUM-READ-NS+ at least, and for a frame interval at most, so that
   one window's stream does not hold the loop from the others."
  (max (+ now +minimum-read-ns+)
       (min (compositor-next-frame-ns comp)
            (+ now (compositor-frame-interval-ns comp)))))

(defun %read-output (comp deadline)
  "Read the output of every pane of every workspace of COMP, a read of each
   in turn, until none has more waiting or, after a round, DEADLINE has
   passed, so that the panes share the budget and one busy pane does not
   starve another (LEXTER-DRAFT-frame-pacing-D1). Returns true when any
   output was processed, and a second value, true when it stopped at
   DEADLINE with output still waiting."
  (let ((any nil)
        (waiting-panes (compositor-panes-waiting comp))
        (read-panes (compositor-panes-read comp)))
    (loop
      (let ((more nil))
        (dolist (ws (compositor-workspaces comp))
          (dolist (pane (workspace-panes ws))
            (multiple-value-bind (processed waiting) (pane-process-output pane :reads 1)
              (when processed
                (setf any t
                      (gethash pane read-panes) t))
              (if waiting
                  (setf more t
                        (gethash pane waiting-panes) t)
                  (remhash pane waiting-panes)))))
        (cond ((not more) (return (values any nil)))
              ((>= (lexter/frame-stats:now-ns) deadline) (return (values any t))))))))

(defun %arm-descriptors (comp now)
  "Arm the descriptor of every live pane of COMP whose last read found no
   more output waiting, so that the watcher wakes the dispatcher when more
   arrives; quietly, when the pane has processed nothing since it was last
   armed, as when its descriptor is readable at its end
   (LEXTER-DRAFT-frame-pacing-O2)."
  (let ((waiting-panes (compositor-panes-waiting comp))
        (read-panes (compositor-panes-read comp)))
    (dolist (ws (compositor-workspaces comp))
      (dolist (pane (workspace-panes ws))
        (unless (gethash pane waiting-panes)
          (let ((fd (pane-descriptor pane)))
            (when (and fd (pane-alive-p pane))
              (watch-descriptor fd :quiet (not (gethash pane read-panes)) :now now)
              (remhash pane read-panes))))))))

(defun %note-frame-changes (comp &key changed clock-moved)
  "Keep, until COMP's next frame is drawn, that something CHANGED, and that
   the blink clock moved."
  (when changed (setf (compositor-frame-pending comp) t))
  (when clock-moved (setf (compositor-clock-moved comp) t)))

(defun %note-frame-drawn (comp now &optional (cost 0))
  "Record a frame of COMP begun at NOW, which took COST nanoseconds to draw,
   and shows every change kept."
  (setf (compositor-last-frame comp) now
        (compositor-last-frame-cost comp) cost
        (compositor-frame-pending comp) nil
        (compositor-clock-moved comp) nil))

;;; --------------------------------------------------------------------------
;;; Waiting (LEXTER-DRAFT-frame-pacing-D3)
;;; --------------------------------------------------------------------------
;;;
;;; Between ticks the dispatcher waits until a compositor next needs one: at
;;; once while output is waiting; when its next frame is due while a change
;;; or an event waits for a frame; else at the next turn of the blink clock or
;;; of a cursor's blinking in the active workspace. Output arriving wakes the
;;; dispatcher through the descriptor watcher.

(defun %seconds-until (ns now)
  (max 0 (/ (- ns now) 1d9)))

(defun compositor-next-deadline (comp now clock)
  "The seconds until COMP next needs a tick, at NOW, by LEXTER/FRAME-STATS:NOW-NS,
   and CLOCK, by GLFW's clock, as GUI-NEXT-DEADLINE gives it: 0 before its
   first tick, while output is waiting, and while a resize waits; when its
   next frame is due, while a change or an event waits for a frame; else
   when the blink clock next turns, a cycle clock next steps while a cell
   cycles, or the cursor of a pane of the active workspace next changes its
   phase (LEXTER-D94, LEXTER-D95, LEXTER-D147)."
  (cond ((or (zerop (compositor-last-tick-time comp))
             (compositor-output-waiting comp)
             (compositor-resize-pending comp))
         0)
        ((or (compositor-frame-pending comp) (compositor-input-pending comp))
         (%seconds-until (compositor-next-frame-ns comp) now))
        (t
         (let* ((since-tick (max 0d0 (- clock (compositor-last-tick-time comp))))
                (least (max 0d0 (- (%compositor-setting comp 'blink-interval)
                                   (compositor-cursor-blink-time comp)
                                   since-tick)))
                (least (if (compositor-cycling comp)
                           (min least (max 0d0 (- (%seconds-to-cycle-step comp) since-tick)))
                           least))
                (ws (active-workspace comp)))
           (when ws
             (dolist (pane (workspace-panes ws))
               (let ((activity (gethash pane (compositor-cursor-activity comp))))
                 (when activity
                   (let ((change (lexter/overlays:cursor-phase-change-in
                                  (- clock activity)
                                  (pane-blink-interval pane)
                                  (pane-cursor-blink-timeout pane))))
                     (when change
                       (setf least (min least change))))))))
           least))))

(defmethod gui-next-deadline ((comp compositor))
  (compositor-next-deadline comp (lexter/frame-stats:now-ns) (glfw:get-time)))

;;; --------------------------------------------------------------------------
;;; Vertical sync (LEXTER-DRAFT-frame-pacing-O1)
;;; --------------------------------------------------------------------------
;;;
;;; A window's frames wait for vertical blank as the setting SYNC-TO-MONITOR
;;; says: always, never, or, by default, where no desktop compositor presents
;;; windows, since there frames that do not wait tear. Paced frames do not
;;; hold the loop in the swap either way (LEXTER-DRAFT-frame-pacing-log). A
;;; compositor may be switched on or off while a terminal runs, so whether
;;; one runs is asked again every few seconds.

(defconstant +compositing-check-ns+ 2000000000
  "How long the answer to whether a desktop compositor runs is kept.")

(defun swap-interval-for (setting compositing)
  "The swap interval for the SYNC-TO-MONITOR SETTING, T, NIL, or :AUTO, while
   a desktop compositor runs or not, as COMPOSITING says: 1 to wait for
   vertical blank, 0 not to."
  (ecase setting
    ((t) 1)
    ((nil) 0)
    (:auto (if compositing 0 1))))

(defun %compositing-p (comp now)
  "Whether a desktop compositor runs, as COMP last found within
   +COMPOSITING-CHECK-NS+ of NOW, or asks again."
  (let ((checked (compositor-compositing-checked comp)))
    (when (or (null checked) (>= (- now checked) +compositing-check-ns+))
      (setf (compositor-compositing comp) (and (desktop-compositing-p) t)
            (compositor-compositing-checked comp) now))
    (compositor-compositing comp)))

(defun compositor-wanted-swap-interval (comp now)
  "The swap interval COMP's setting SYNC-TO-MONITOR asks for at NOW."
  (let ((setting (%compositor-setting comp 'sync-to-monitor)))
    (swap-interval-for setting (and (eq setting :auto) (%compositing-p comp now)))))

(defun %apply-swap-interval (comp now)
  "Give COMP's window, whose context is current, the swap interval its
   setting asks for, when it has not got it."
  (let ((wanted (compositor-wanted-swap-interval comp now)))
    (unless (eql wanted (compositor-swap-interval comp))
      (glfw:swap-interval wanted)
      (setf (compositor-swap-interval comp) wanted))))

;;; --------------------------------------------------------------------------
;;; Main loop
;;; --------------------------------------------------------------------------

(defmethod gui-tick ((comp compositor))
  "Advance the compositor by one tick (Approach B iteration API).
   Makes the compositor's GL context current, processes I/O for every pane in
   every workspace until the next frame is due, and, when one is due and
   something changed, renders the active workspace (LEXTER-DRAFT-frame-pacing).
   Does NOT poll GLFW events -- the dispatcher does that once for all windows.
   Returns T while still alive, NIL when all terminals have died or the window
   is closing."
  (let ((window (compositor-window comp))
        (stats (compositor-frame-stats comp))
        (drawn nil))
    (when stats
      (lexter/frame-stats:begin-tick stats))
    (when window
      (glfw:make-context-current window))
    ;; Delta time for cursor blink (carried across ticks)
    (let* ((current-time (glfw:get-time))
           (dt (- current-time (compositor-last-tick-time comp)))
           (blink-toggled (update-compositor-blink comp (coerce dt 'single-float)))
           (cycled (update-compositor-cycles comp dt)))
      (setf (compositor-last-tick-time comp) current-time)
      ;; 1. Process I/O for ALL panes in ALL workspaces, the panes in turn,
      ;; until the next frame is due (LEXTER-DRAFT-frame-pacing-D1)
      (let ((bytes-before (if stats (%compositor-bytes-processed comp) 0)))
        (setf (compositor-output-waiting comp)
              (nth-value 1 (%read-output comp (compositor-read-deadline
                                               comp (lexter/frame-stats:now-ns)))))
        ;; 1a. The descriptors read dry are watched again
        ;; (LEXTER-DRAFT-frame-pacing-O2)
        (%arm-descriptors comp (lexter/frame-stats:now-ns))
        (when stats
          (lexter/frame-stats:note-output-bytes
           stats (- (%compositor-bytes-processed comp) bytes-before))
          (lexter/frame-stats:mark-stage stats :output)))
      ;; 2. Check if any terminal died (stop if all are dead, unless headless)
      (cond
        ((and (not (compositor-headless comp))
              (not (some #'workspace-any-terminal-alive-p
                         (compositor-workspaces comp))))
         (setf (compositor-running comp) nil))
        (t
         ;; 3. Handle pending resize
         (let ((resized nil)
               (palettes-uploaded nil))
           (when (compositor-resize-pending comp)
             (handle-compositor-resize comp)
             (setf resized t))
           ;; 4. What changed is kept until a frame draws it; a frame is
           ;; drawn only when one is due (LEXTER-DRAFT-frame-pacing-D2)
           (let ((ws (active-workspace comp))
                 (now (lexter/frame-stats:now-ns)))
             (%note-frame-changes comp
                                  :changed (or resized blink-toggled cycled
                                               (and ws (workspace-any-dirty-p ws)))
                                  :clock-moved (or blink-toggled cycled))
             (when (compositor-frame-due-p comp now)
               (let ((needs-render (compositor-frame-pending comp)))
                 ;; 5. Flush active workspace to grid
                 (when (and needs-render ws)
                   (flush-workspace ws (compositor-display comp))
                   (setf (compositor-cycling comp)
                         (lexter/manifests:records-cycle-p
                          (lexter/grid:display-grid-records (compositor-display comp)))))
                 (when stats (lexter/frame-stats:mark-stage stats :flush))
                 ;; 5b. Every pane's palette to its slot, each cell naming the
                 ;; slot it draws in (LEXTER-D92)
                 (when (and needs-render ws)
                   (setf palettes-uploaded
                         (%upload-pane-palettes (compositor-renderer comp) ws))
                   (let ((tiles (compositor-tile-palette comp)))
                     (when (and tiles
                                (lexter/renderer:upload-palette
                                 (compositor-renderer comp) (lexter/surface:tile-palette-bytes tiles)
                                 (lexter/surface:tile-palette-generation tiles)
                                 (lexter/surface:tile-palette-slot tiles) tiles))
                       (setf palettes-uploaded t))))
                 (when stats (lexter/frame-stats:mark-stage stats :palettes))
                 ;; 5c. The overlay list, built at every frame; a changed list,
                 ;; as when a cursor moves or the focus changes, is drawn
                 (when ws
                   (%build-overlays comp ws))
                 (setf (compositor-input-pending comp) nil)
                 (let ((draw (or needs-render (%overlays-changed-p comp))))
                   (when stats (lexter/frame-stats:mark-stage stats :overlays))
                   (when draw
                     ;; 5d. The swap interval its setting asks for
                     ;; (LEXTER-DRAFT-frame-pacing-O1)
                     (%apply-swap-interval comp now)
                     ;; 6. Render, in the blink phase of the cursor's clock
                     ;; (LEXTER-D94), with the overlay list over the grid
                     (lexter/renderer:render-frame (compositor-renderer comp)
                                                   (compositor-display comp)
                                                   (compositor-swatch-store comp)
                                                   :blink-off (not (compositor-cursor-blink-on comp))
                                                   :overlays (compositor-overlays comp)
                                                   :clocks (compositor-cycle-steps comp)
                                                   :stats stats)
                     (%note-overlays-drawn comp)
                     (when stats (lexter/frame-stats:mark-stage stats :draws))
                     ;; 6a. What partial redraw would have redrawn of this frame,
                     ;; predicted and discarded (LEXTER-0034)
                     (when stats
                       (lexter/frame-stats:predict-damage
                        stats (compositor-display comp)
                        :clock-moved (compositor-clock-moved comp)
                        :overlays (compositor-overlays comp)
                        :cell-height (compositor-cell-h comp)
                        :everything palettes-uploaded)
                       (lexter/frame-stats:mark-stage stats :statistics))
                     ;; 6b. Present offscreen buffer to the window (no-op unless
                     ;; offscreen rendering is enabled).
                     (lexter/renderer:present-offscreen (compositor-renderer comp))
                     (when stats (lexter/frame-stats:mark-stage stats :present))
                     ;; 7. Swap buffers
                     (glfw:swap-buffers window)
                     (when stats (lexter/frame-stats:mark-stage stats :swap))
                     (%note-frame-drawn comp now (- (lexter/frame-stats:now-ns) now))
                     (setf drawn t))))))))))
    (when stats
      (lexter/frame-stats:end-tick stats :drawn drawn))
    ;; Liveness: alive while running, has a window, and not asked to close.
    (and (compositor-running comp)
         window
         (not (glfw:window-should-close-p window)))))

;;; --------------------------------------------------------------------------
;;; Entry point
;;; --------------------------------------------------------------------------

(defun make-paned-compositor (&key workspaces
                                   (font-path "../terminus-18n.pcf")
                                   fonts
                                   (cols 80)
                                   (rows 24)
                                   (pixel-scale nil)
                                   (title "lexter panes")
                                   (prefix-key :f12)
                                   (visible t)
                                   (headless nil)
                                   (layout-fn nil)
                                   (width-policy lexter/width:*default-width-policy*)
                                   (atlas-cols nil)
                                   tile-sets)
  "Create an uninitialized COMPOSITOR for the given WORKSPACES.

The window, OpenGL context, and renderer are NOT created yet -- call
GUI-INITIALIZE on the result (on the main thread, after GLFW has been
initialized), then drive it with GUI-TICK / GUI-DESTROY. This is the
constructor half of the Approach B iteration API; RUN-PANED-TERMINAL is the
standalone convenience wrapper around it.

WORKSPACES: list of workspace objects (pre-constructed)
FONT-PATH:  path to a PCF, BDF, or raw DOS font file, loaded by its
            extension (LEXTER/PCF:LOAD-FONT), used if FONTS is nil
FONTS:      list of pre-loaded bitmap-font structs (overrides FONT-PATH)
COLS, ROWS: grid dimensions in characters
PIXEL-SCALE: integer scaling factor (nil = 1x)
TITLE:      window title
PREFIX-KEY: key that activates meta-mode (default :f12); NIL disables it
HEADLESS:   when T, keep running although no pane has a live backend (a
            replay terminal fed through its VT handler)
LAYOUT-FN:  a function of the compositor, columns, and rows, called after the
            window is resized to lay out the panes; NIL leaves them as they are
WIDTH-POLICY: how character widths are decided (LEXTER/WIDTH:MAKE-WIDTH-POLICY);
            by default Unicode's tables, with ambiguous characters narrow
ATLAS-COLS: the atlas's column count; NIL chooses it from the GPU's maximum
            texture size, and a compositor without a window needs it
TILE-SETS:  tile sets packed into the atlas after the fonts' glyphs, whose
            tiles PUT-TILE writes (LEXTER-DRAFT-glyph-tiles-D1)"
  (unless workspaces
    (error "At least one workspace is required"))
  (let ((comp (make-compositor :workspaces workspaces
                               :active-index 0
                               :cols cols
                               :rows rows
                               :pixel-scale (or pixel-scale 1)
                               :fonts fonts
                               :font-path font-path
                               :title title
                               :prefix-key prefix-key
                               :visible visible
                               :headless headless
                               :layout-fn layout-fn
                               :width-policy width-policy
                               :atlas-cols atlas-cols
                               :tile-sets tile-sets)))
    ;; Each workspace refers back to its compositor, so that its panes find
    ;; the compositor's profile (LEXTER-DRAFT-pane-profiles-O2).
    (dolist (ws workspaces)
      (setf (workspace-compositor ws) comp))
    comp))

(defun %compositor-font-list (comp)
  "The fonts COMP draws with: its fonts, or else the font at its font path."
  (or (compositor-fonts comp)
      (let ((font-path (compositor-font-path comp)))
        (format t "~&Loading font ~a ...~%" font-path)
        (list (lexter/pcf:load-font font-path)))))

(defun %compositor-assemble (comp atlas font-list)
  "Give COMP ATLAS, made from FONT-LIST, and a display grid of its size, bind
   its tile sets of the tile format to a tile palette in a palette slot it
   allocates (LEXTER-DRAFT-tile-format-D3), signalling when none is free
   (LEXTER-O50), and initialize every pane with ATLAS. Needs no GL."
  (let ((primary (first font-list)))
    (setf (compositor-atlas comp) atlas
          (compositor-display comp) (lexter/grid:make-display-grid
                                     :cols (compositor-cols comp)
                                     :rows (compositor-rows comp)
                                     :atlas atlas)
          (compositor-palette comp) (make-xterm-palette)
          (compositor-cell-w comp) (lexter/pcf:bitmap-font-cell-width primary)
          (compositor-cell-h comp) (lexter/pcf:bitmap-font-cell-height primary))
    (let ((tile-sets (remove :glyphs (compositor-tile-sets comp)
                             :key #'lexter/atlas:tile-set-kind)))
      (when tile-sets
        (setf (compositor-tile-palette comp)
              (lexter/surface:bind-tile-sets
               tile-sets
               (lexter/swatches:swatch-store-display-table (compositor-swatch-store comp))
               (lexter/swatches:allocate-palette-slot (compositor-palette-slots comp)
                                                      :tile-palette)))))
    (dolist (ws (compositor-workspaces comp))
      (dolist (pane (workspace-panes ws))
        (pane-initialize pane atlas)))
    (clear-grid (compositor-display comp))
    (setf (compositor-assembled comp) t)
    comp))

(defun compositor-initialize-windowless (comp)
  "Make COMP's atlas, display grid, and panes without a window or GL context,
   so that its panes can be fed and composed with COMPOSITOR-COMPOSE on a
   machine with no display, as the cell checksum of a fixture is computed
   (LEXTER-D108). The atlas is packed with COMP's fixed column count, which
   it must have. Returns COMP."
  (let ((cols (or (compositor-atlas-cols comp)
                  (error "A compositor without a window needs a fixed atlas ~
                          column count (:ATLAS-COLS).")))
        (font-list (%compositor-font-list comp)))
    (%compositor-assemble comp
                          (lexter/atlas:pack-atlas font-list
                                                   :cols cols
                                                   :width-policy (compositor-width-policy comp)
                                                   :tile-sets (compositor-tile-sets comp))
                          font-list)))

(defmethod gui-initialize ((comp compositor))
  "Create COMP's GLFW window, OpenGL context, renderer, and initialize all panes.
Must run on the main thread, after GLFW:INITIALIZE. GLFW:CREATE-WINDOW makes the
new context current, so the atlas/renderer GL objects belong to it."
  ;; Set global prefix key
  (setf *prefix-key* (compositor-prefix-key comp))
  (format t "~&=== lexter panes v0.1 ===~%")
  (let* ((font-list (%compositor-font-list comp))
         (primary (first font-list))
         (cell-w (lexter/pcf:bitmap-font-cell-width primary))
         (cell-h (lexter/pcf:bitmap-font-cell-height primary))
         (cols (compositor-cols comp))
         (rows (compositor-rows comp))
         (scale (compositor-pixel-scale comp))
         (win-w (* cols cell-w scale))
         (win-h (* rows cell-h scale)))
    (format t "~&Cell ~dx~d, grid ~dx~d~%" cell-w cell-h cols rows)
    (format t "~&Pixel scale: ~dx, window ~dx~d~%" scale win-w win-h)
    (format t "~&Prefix key: ~a~%" (compositor-prefix-key comp))
    (format t "~&Workspaces: ~d~%" (length (compositor-workspaces comp)))
    ;; Create the window (this makes its GL context current).
    (let ((win (glfw:create-window
                :title (compositor-title comp)
                :width win-w :height win-h
                :resizable t
                :visible (compositor-visible comp)
                :context-version-major 3
                :context-version-minor 3
                :opengl-profile :opengl-core-profile
                :opengl-forward-compat t)))
      (gl:viewport 0 0 win-w win-h)
      ;; Build atlas with all fonts, then add cursor glyphs, then renderer.
      (let ((atlas (lexter/atlas:build-atlas font-list
                                             :cols (compositor-atlas-cols comp)
                                             :width-policy (compositor-width-policy comp)
                                             :tile-sets (compositor-tile-sets comp))))
        (lexter/atlas:add-cursor-glyphs atlas)
        (let ((renderer (lexter/renderer:make-renderer
                         atlas win-w win-h
                         :pixel-scale scale
                         :palette-slots (lexter/swatches:palette-slot-count
                                         (compositor-palette-slots comp)))))
          ;; The renderer gives palette slot 0 the default palette, and global
          ;; swatch 0 is the default swatch of the display's table, so a fresh
          ;; grid draws in the default colors.
          ;; Populate the persistent compositor object.
          (setf (compositor-window   comp) win
                (compositor-renderer comp) renderer
                (compositor-win-w    comp) win-w
                (compositor-win-h    comp) win-h
                ;; The display's rate, which frames are paced by
                ;; (LEXTER-DRAFT-frame-pacing-O4)
                (compositor-monitor-refresh comp) (%primary-monitor-refresh))
          ;; Whether frames wait for vertical blank, from the first
          ;; (LEXTER-DRAFT-frame-pacing-O1)
          (%apply-swap-interval comp (lexter/frame-stats:now-ns))
          ;; The window's events reach this compositor through the callbacks
          ;; defined once for every compositor's window
          (register-compositor-window comp win)
          (%set-compositor-callbacks win)
          ;; The atlas, the display grid, and the panes
          (format t "~&Initializing panes...~%")
          (%compositor-assemble comp atlas font-list)
          (setf (compositor-running comp) t
                (compositor-last-tick-time comp) (glfw:get-time))
          comp)))))

(defmethod gui-destroy ((comp compositor))
  "Release COMP's panes, renderer, and GLFW window, or the panes alone of a
   compositor without a window. Idempotent."
  (let ((window (compositor-window comp)))
    (when (compositor-assembled comp)
      (format t "~&Shutting down panes...~%")
      (dolist (ws (compositor-workspaces comp))
        (destroy-workspace ws))
      (setf (compositor-assembled comp) nil))
    (when window
      (when (compositor-renderer comp)
        (glfw:make-context-current window)
        (lexter/renderer:destroy-renderer (compositor-renderer comp)))
      (unregister-compositor-window window)
      (glfw:destroy-window window)
      (setf (compositor-window comp) nil
            (compositor-running comp) nil)))
  comp)

(defmethod gui-window ((comp compositor))
  (compositor-window comp))

(defmethod gui-alive-p ((comp compositor))
  (and (compositor-running comp)
       (compositor-window comp)
       t))

(defun run-paned-terminal (&key workspaces
                                (font-path "../terminus-18n.pcf")
                                fonts
                                (cols 80)
                                (rows 24)
                                (pixel-scale nil)
                                (title "lexter panes")
                                (prefix-key :f12)
                                (visible t)
                                (stop-flag nil))
  "Run a paned terminal with the given WORKSPACES as a standalone, blocking call.

   WORKSPACES: list of workspace objects (pre-constructed)
   FONT-PATH: path to a PCF, BDF, or raw DOS font file, loaded by its
              extension (LEXTER/PCF:LOAD-FONT), used if FONTS is nil
   FONTS: list of pre-loaded bitmap-font structs (overrides FONT-PATH)
   COLS, ROWS: grid dimensions in characters
   PIXEL-SCALE: integer scaling factor (nil = 1x)
   TITLE: window title
   PREFIX-KEY: key that activates meta-mode (default :f12)
   STOP-FLAG: a list whose CAR is checked each tick; NIL CAR terminates the loop

   This is a thin wrapper over the iteration API: it owns the GLFW
   initialize/terminate lifecycle, builds the compositor with
   MAKE-PANED-COMPOSITOR, GUI-INITIALIZEs it, and drives it through the
   single-window dispatcher RUN-GUI-LOOP. To embed Lexter panes in an external
   main-thread dispatcher (e.g. Origin's), use MAKE-PANED-COMPOSITOR +
   GUI-INITIALIZE / GUI-TICK / GUI-DESTROY directly instead."
  (glfw:initialize)
  (let ((comp (make-paned-compositor :workspaces workspaces
                                     :font-path font-path :fonts fonts
                                     :cols cols :rows rows
                                     :pixel-scale pixel-scale
                                     :title title :prefix-key prefix-key
                                     :visible visible)))
    (unwind-protect
         (progn
           (gui-initialize comp)
           (run-gui-loop (list comp) :stop-flag stop-flag))
      (gui-destroy comp)
      (glfw:terminate))))

;;; --------------------------------------------------------------------------
;;; Screenshot capture (testing)
;;; --------------------------------------------------------------------------

(defun compositor-compose (comp)
  "Compose COMP's active workspace into its display grid, every pane and
   decoration flushed whatever was flushed before, build its overlay list
   over the grid, and return the grid. Needs no GL, so it serves a compositor
   without a window as well as capture."
  (let ((ws (active-workspace comp)))
    (if ws
        (progn
          (dolist (pane (workspace-panes ws))
            (pane-mark-dirty pane))
          (mark-decorations-dirty ws)
          (flush-workspace ws (compositor-display comp))
          (%build-overlays comp ws :fixed-phase t))
        (clear-overlay-list* comp))
    (compositor-display comp)))

(defun compositor-palettes (comp)
  "The palettes COMP's active workspace draws in, as an alist of palette slots
   and palettes: slot 0, the default palette, the slot of each pane that has
   a palette (LEXTER-D92), and its tile palette's
   (LEXTER-DRAFT-tile-format-D3)."
  (let ((palettes (list (cons 0 (lexter/swatches:make-default-palette))))
        (ws (active-workspace comp)))
    (when ws
      (dolist (pane (workspace-panes ws))
        (multiple-value-bind (palette generation slot) (pane-palette pane)
          (declare (ignore generation))
          (when (and palette slot (plusp slot) (not (assoc slot palettes)))
            (push (cons slot palette) palettes)))))
    (let ((tiles (compositor-tile-palette comp)))
      (when tiles
        (push (cons (lexter/surface:tile-palette-slot tiles) (lexter/surface:tile-palette-bytes tiles))
              palettes)))
    (sort palettes #'< :key #'car)))

(defun compositor-palette-store (comp &key cache)
  "A palette store's bytes holding the palettes COMP's active workspace draws
   in: slot 0 the default palette, and each pane's palette in its slot, in a
   store of as many slots as COMP's allocator hands out (LEXTER-D195).
   Without CACHE the store is built afresh from COMPOSITOR-PALETTES. With
   CACHE, COMP keeps one store, and copies into it only the palettes whose
   slot holds another owner's palette or an older generation, as the GPU's
   uploads are decided (LEXTER/SWATCHES:RECORD-PALETTE-SLOT), so that a
   caller drawing many frames, as the font selector will, builds nothing
   when nothing changes (LEXTER-DRAFT-cpu-renderer-log-D3)."
  (let ((slots (lexter/swatches:palette-slot-count (compositor-palette-slots comp))))
    (if (not cache)
        (let ((store (lexter/cpu-renderer:make-palette-store :slots slots)))
          (loop :for (slot . palette) :in (compositor-palettes comp)
                :when (< slot slots)
                  :do (lexter/cpu-renderer:set-palette-store-slot store slot palette))
          store)
        (let ((store (compositor-palette-cache comp))
              (ws (active-workspace comp)))
          (unless (and store (= slots (lexter/cpu-renderer:palette-store-slots store)))
            (setf store (lexter/cpu-renderer:make-palette-store :slots slots)
                  (compositor-palette-cache comp) store
                  (compositor-palette-cache-owners comp) (make-array slots :initial-element nil)
                  (compositor-palette-cache-generations comp)
                  (make-array slots :initial-element nil)))
          (when ws
            (dolist (pane (workspace-panes ws))
              (multiple-value-bind (palette generation slot) (pane-palette pane)
                (when (and palette slot (< 0 slot slots)
                           (lexter/swatches:record-palette-slot
                            (compositor-palette-cache-owners comp)
                            (compositor-palette-cache-generations comp)
                            slot palette generation))
                  (lexter/cpu-renderer:set-palette-store-slot store slot palette)))))
          (let ((tiles (compositor-tile-palette comp)))
            (when (and tiles
                       (lexter/swatches:record-palette-slot
                        (compositor-palette-cache-owners comp)
                        (compositor-palette-cache-generations comp)
                        (lexter/surface:tile-palette-slot tiles) tiles
                        (lexter/surface:tile-palette-generation tiles)))
              (lexter/cpu-renderer:set-palette-store-slot
               store (lexter/surface:tile-palette-slot tiles) (lexter/surface:tile-palette-bytes tiles))))
          store))))

(defun compositor-render-cpu (comp &key blink-off cache-palettes image)
  "Compose COMP's active workspace, as COMPOSITOR-COMPOSE does, and draw its
   display grid and overlay list with the CPU renderer into an image of the
   window's size, at COMP's pixel scale, laid out as COMPOSITOR-CAPTURE's is
   (LEXTER-D111, LEXTER-D193): IMAGE, every pixel of which the grid draws,
   or a fresh image. Needs no GL, so it serves a compositor without a
   window. BLINK-OFF is the blink phase, on by default, as capture draws it;
   the cycle clocks are at their steps (LEXTER-D95). CACHE-PALETTES keeps the palette store from frame to frame, copying only
   the palettes that changed (COMPOSITOR-PALETTE-STORE); by default it is
   built afresh. Signals an error if IMAGE is not of the window's size."
  (compositor-compose comp)
  (let* ((scale (compositor-pixel-scale comp))
         (atlas (compositor-atlas comp))
         (width (* (compositor-cols comp) (lexter/atlas:atlas-cell-width atlas) scale))
         (height (* (compositor-rows comp) (lexter/atlas:atlas-cell-height atlas) scale))
         (entry (lexter/cpu-renderer:make-entry (compositor-display comp) atlas
                                                :overlays (compositor-overlays comp)
                                                :scale scale)))
    (when image
      (unless (equal (array-dimensions image) (list height width 3))
        (error "An image of ~d by ~d pixels, for a window of ~d by ~d."
               (array-dimension image 1) (array-dimension image 0) width height)))
    (lexter/cpu-renderer:render-entries
     (list entry) (compositor-swatch-store comp)
     (compositor-palette-store comp :cache cache-palettes)
     :image image :width width :height height :blink-off blink-off
     :clocks (compositor-cycle-steps comp))))

(defun compositor-capture (comp)
  "Render COMP's active workspace into the offscreen buffer and return it as an
   (H W 3) (unsigned-byte 8) array, row 0 = top of the image.

   Forces a full flush + render regardless of dirty state, so the result is
   deterministic and does not depend on the window being visible (create the
   compositor with :VISIBLE NIL for tests). COMP must already be GUI-INITIALIZEd;
   its GL context is made current here."
  (let ((window   (compositor-window comp))
        (renderer (compositor-renderer comp))
        (ws       (active-workspace comp)))
    (when window (glfw:make-context-current window))
    (lexter/renderer:enable-offscreen renderer)
    (compositor-compose comp)
    (when ws
      (%upload-pane-palettes renderer ws))
    (lexter/renderer:render-frame renderer (compositor-display comp)
                                  (compositor-swatch-store comp)
                                  :overlays (compositor-overlays comp)
                                  :clocks (compositor-cycle-steps comp))
    (lexter/renderer:capture-pixels renderer)))

(defun compositor-reset-display (comp)
  "Give COMP a fresh display grid of its size, every cell in the default
   swatch, keeping its window, atlas, renderer, and swatch store. Used by the
   standalone terminal's TERMINAL-RESET between replayed fixtures. Returns the
   new grid."
  (setf (compositor-display comp)
        (lexter/grid:make-display-grid :cols (compositor-cols comp)
                                       :rows (compositor-rows comp)
                                       :atlas (compositor-atlas comp))))

;;; --------------------------------------------------------------------------
;;; Helper functions
;;; --------------------------------------------------------------------------

(defun make-xterm-palette ()
  "Return the default palette, the model's (MAKE-DEFAULT-PALETTE), so that a
   color is the same before a pane's palette is first uploaded as after it
   (LEXTER-O36). Kept under this name for its callers."
  (lexter/model:make-default-palette))

(defun %upload-pane-palettes (renderer workspace)
  "Upload the palette of each pane of WORKSPACE that has one to the slot it
   draws in, unless the slot already holds it (LEXTER-D92). Slot 0 holds the
   default palette and is never uploaded to. Returns true when a palette was
   uploaded."
  (let ((uploaded nil))
    (dolist (pane (workspace-panes workspace) uploaded)
      (multiple-value-bind (palette generation slot) (pane-palette pane)
        (when (and palette slot (plusp slot)
                   (lexter/renderer:upload-palette renderer palette generation slot))
          (setf uploaded t))))))

(defun palette-slots-of (target)
  "The palette slots of the compositor that draws TARGET, a compositor, a
   workspace, or a pane, or NIL when no compositor holds it."
  (etypecase target
    (null nil)
    (compositor (compositor-palette-slots target))
    (workspace (palette-slots-of (workspace-compositor target)))
    (pane (palette-slots-of (pane-workspace target)))))

(defun swatch-store-of (target)
  "The swatch store of the compositor that draws TARGET, a compositor, a
   workspace, or a pane, or NIL when no compositor holds it."
  (etypecase target
    (null nil)
    (compositor (compositor-swatch-store target))
    (workspace (swatch-store-of (workspace-compositor target)))
    (pane (swatch-store-of (pane-workspace target)))))

(defun display-swatch (target bg fg &optional (s2 fg) (s3 0))
  "Return the global index of the swatch of palette indices BG, FG, S2, and S3
   in the display's table of the compositor that draws TARGET, a compositor, a
   workspace, or a pane. Chrome, decorators, workspace clears, and function
   panes take their swatches here (LEXTER-DRAFT-cell-model-revision-D24). For a
   target that no compositor draws yet, it is global swatch 0, the default."
  (let ((store (swatch-store-of target)))
    (if store
        (lexter/swatches:intern-swatch
         (lexter/swatches:swatch-store-display-table store) bg fg s2 s3)
        0)))

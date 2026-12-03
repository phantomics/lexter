(in-package #:lexter/renderer)

;;;; OpenGL 3.3 render state and per-frame draw loop.
;;;;
;;;; The composed grid is drawn in one instanced call, blending off: each
;;;; instance one cell, whose record is the instance's two uvec4 attributes,
;;;; read straight from the grid's array of records, which is the upload
;;;; buffer (LEXTER-D107, LEXTER-D129). Only the rows whose change stamps are
;;;; newer than those the renderer took are uploaded (LEXTER-D113). The
;;;; overlay list is then drawn over the grid by the same program, in a second
;;;; instanced call, each instance a record and its placement, uploaded whole
;;;; at every frame (LEXTER-D93, LEXTER-O85).
;;;;
;;;; Colours are kept on the GPU as integers, in two texture buffers of
;;;; RGBA8UI texels read through usamplerBuffer (LEXTER-D109): the swatch
;;;; store, whose ranges the swatch tables own (LEXTER-D99), and the palette
;;;; store, 256 texels for each palette slot.

;;; --------------------------------------------------------------------------
;;; Constants
;;; --------------------------------------------------------------------------

(defconstant +record-bytes+ lexter/manifests:+record-bytes+
  "The bytes of one record, one instance.")

(defconstant +overlay-bytes+ lexter/manifests:+overlay-bytes+
  "The bytes of one overlay instance: a record and its placement.")

;;; --------------------------------------------------------------------------
;;; Render state
;;; --------------------------------------------------------------------------

(defstruct render-state
  cell-prog
  corner-vbo
  cell-vao
  ;; The GPU's copy of the grid's records, its size in bytes, and what was
  ;; last uploaded to it (LEXTER-D113)
  record-vbo
  (record-capacity 0 :type fixnum)
  (record-uploads (make-record-upload-state) :type record-upload-state)
  ;; The overlay list's instances, uploaded whole at every frame
  overlay-vao
  overlay-vbo
  ;; The swatch store: a buffer of RGBA8UI texels, one swatch to a texel, and
  ;; what the renderer last uploaded to each of its ranges, by table
  swatch-buffer
  swatch-texture
  (swatch-records (make-swatch-upload-records) :type swatch-upload-records)
  ;; The palette store: 256 RGBA8UI texels for each slot, and for each slot
  ;; the owner and generation of the palette last uploaded to it (LEXTER-D92)
  palette-buffer
  palette-texture
  (palette-slots +default-palette-slots+ :type fixnum)
  (palette-owners (make-array +default-palette-slots+ :initial-element nil)
                  :type simple-vector)
  (palette-gens (make-array +default-palette-slots+ :element-type 'fixnum :initial-element 0)
                :type (simple-array fixnum (*)))
  ;; Uniform locations set at every frame
  (grid-cols-loc -1 :type fixnum)
  (blink-off-loc -1 :type fixnum)
  (clocks-loc -1 :type fixnum)
  (overlay-loc -1 :type fixnum)
  ;; --- Offscreen render target (opt-in, for post-processing + screenshots) ---
  ;; When OFFSCREEN-ENABLED, render-frame draws into OFFSCREEN-FBO (an RGBA8
  ;; color texture) instead of the default framebuffer; present-offscreen then
  ;; blits it to the window, and capture-pixels can read it back.
  (offscreen-enabled nil :type boolean)
  (offscreen-fbo nil)
  (offscreen-tex nil)
  (offscreen-w 0 :type fixnum)
  (offscreen-h 0 :type fixnum)
  ;; GPU timer queries around the passes, for frame statistics; NIL while
  ;; they are off (ENABLE-GPU-TIMERS)
  (gpu-timers nil)
  atlas
  (win-w 640 :type fixnum)
  (win-h 480 :type fixnum)
  (pixel-scale 1 :type (integer 1 16)))  ; integer scale factor for HiDPI

;;; --------------------------------------------------------------------------
;;; Shader helpers
;;; --------------------------------------------------------------------------

(defun %compile-shader (type source)
  (let ((shader (gl:create-shader type)))
    (gl:shader-source shader source)
    (gl:compile-shader shader)
    (unless (gl:get-shader shader :compile-status)
      (error "Shader compile error (~a):~%~a" type (gl:get-shader-info-log shader)))
    shader))

(defun %link-program (vert-src frag-src)
  (let* ((vert (%compile-shader :vertex-shader   vert-src))
         (frag (%compile-shader :fragment-shader frag-src))
         (prog (gl:create-program)))
    (gl:attach-shader prog vert)
    (gl:attach-shader prog frag)
    (gl:link-program prog)
    (gl:delete-shader vert)
    (gl:delete-shader frag)
    (unless (gl:get-program prog :link-status)
      (error "Program link error:~%~a" (gl:get-program-info-log prog)))
    prog))

;;; --------------------------------------------------------------------------
;;; Buffer / VAO construction
;;; --------------------------------------------------------------------------

(defun %make-corner-vbo ()
  "Upload the four unit-quad corners as a static float VBO."
  (let ((vbo  (first (gl:gen-buffers 1)))
        (data (make-array 8 :element-type 'single-float
                            :initial-contents '(0.0 0.0  1.0 0.0  0.0 1.0  1.0 1.0))))
    (gl:bind-buffer :array-buffer vbo)
    (cffi:with-pointer-to-vector-data (ptr data)
      (%gl:buffer-data :array-buffer (* 8 4) ptr :static-draw))
    (gl:bind-buffer :array-buffer 0)
    vbo))

;;; An instance is one record of 32 bytes, eight little-endian words:
;;;   location 1  uvec4  i_w0   words 0-3: the format word, the header word,
;;;                             and glyph words 0 and 1
;;;   location 2  uvec4  i_w1   words 4-7: glyph words 2-5
(defun %make-cell-vao (corner-vbo)
  (let ((vao (first (gl:gen-vertex-arrays 1)))
        (vbo (first (gl:gen-buffers 1))))
    (gl:bind-vertex-array vao)
    ;; Attr 0: corner (per-vertex, 2 floats, stride 8 bytes)
    (gl:bind-buffer :array-buffer corner-vbo)
    (gl:vertex-attrib-pointer 0 2 :float nil 8 0)
    (gl:enable-vertex-attrib-array 0)
    ;; The record's two halves, one instance a record
    (gl:bind-buffer :array-buffer vbo)
    (%gl:vertex-attrib-ipointer 1 4 :unsigned-int +record-bytes+ (cffi:make-pointer 0))
    (%gl:vertex-attrib-ipointer 2 4 :unsigned-int +record-bytes+ (cffi:make-pointer 16))
    (gl:enable-vertex-attrib-array 1)
    (gl:enable-vertex-attrib-array 2)
    (%gl:vertex-attrib-divisor 1 1)
    (%gl:vertex-attrib-divisor 2 1)
    (gl:bind-vertex-array 0)
    (values vao vbo)))

;;; An overlay instance is 48 bytes: the record's two halves at locations 1
;;; and 2, as in the grid, and its placement, words 8-11, at location 3
;;; (LEXTER-D93).
(defun %make-overlay-vao (corner-vbo)
  (let ((vao (first (gl:gen-vertex-arrays 1)))
        (vbo (first (gl:gen-buffers 1))))
    (gl:bind-vertex-array vao)
    (gl:bind-buffer :array-buffer corner-vbo)
    (gl:vertex-attrib-pointer 0 2 :float nil 8 0)
    (gl:enable-vertex-attrib-array 0)
    (gl:bind-buffer :array-buffer vbo)
    (loop :for location :from 1 :to 3
          :for offset :from 0 :by 16
          :do (%gl:vertex-attrib-ipointer location 4 :unsigned-int +overlay-bytes+
                                          (cffi:make-pointer offset))
              (gl:enable-vertex-attrib-array location)
              (%gl:vertex-attrib-divisor location 1))
    (gl:bind-vertex-array 0)
    (values vao vbo)))

;;; --------------------------------------------------------------------------
;;; Integer texture buffers
;;; --------------------------------------------------------------------------

(defun %make-texture-buffer (texels)
  "Create a buffer of TEXELS RGBA8UI texels, all zero, and a buffer texture
   that reads it. Returns (values buffer texture)."
  (let ((buffer (first (gl:gen-buffers 1)))
        (texture (first (gl:gen-textures 1)))
        (zeros (make-array (* texels 4) :element-type '(unsigned-byte 8)
                                        :initial-element 0)))
    (gl:bind-buffer :texture-buffer buffer)
    (cffi:with-pointer-to-vector-data (ptr zeros)
      (%gl:buffer-data :texture-buffer (length zeros) ptr :dynamic-draw))
    (gl:bind-buffer :texture-buffer 0)
    (gl:bind-texture :texture-buffer texture)
    (%gl:tex-buffer :texture-buffer :rgba8ui buffer)
    (gl:bind-texture :texture-buffer 0)
    (values buffer texture)))

(defun %write-texels (buffer first data start count)
  "Write COUNT texels, the bytes of DATA from byte START, to BUFFER from texel
   FIRST."
  (gl:bind-buffer :texture-buffer buffer)
  (cffi:with-pointer-to-vector-data (ptr data)
    (%gl:buffer-sub-data :texture-buffer (* first 4) (* count 4)
                         (cffi:inc-pointer ptr start)))
  (gl:bind-buffer :texture-buffer 0))

;;; --------------------------------------------------------------------------
;;; Palettes
;;; --------------------------------------------------------------------------

(defun %check-palette-slot (rs slot)
  (assert (< -1 slot (render-state-palette-slots rs)) ()
          "Palette slot ~d out of range (the store holds ~d)"
          slot (render-state-palette-slots rs)))

(defun set-palette (rs palette &optional (slot 1))
  "Upload PALETTE (1024 bytes: 256 x RGBA) to palette SLOT.
   This is the low-level upload; prefer upload-palette for tracked updates."
  (%check-palette-slot rs slot)
  (%write-texels (render-state-palette-buffer rs) (* slot +palette-entries+)
                 palette 0 +palette-entries+))

(defun upload-palette (rs palette generation slot &optional (owner palette))
  "Upload PALETTE to SLOT unless the slot already holds OWNER's palette at
   GENERATION. PALETTE is 1024 bytes (256 x RGBA); GENERATION is its screen's
   palette generation; OWNER names whose palette it is, by default the palette
   array itself, so that two palettes with equal generations are told apart.
   Slot 0 holds the default palette and is never written here (LEXTER-D83).
   Returns T if upload occurred, NIL otherwise."
  (%check-palette-slot rs slot)
  (assert (plusp slot) () "Palette slot 0 holds the default palette and is not uploaded to")
  (when (record-palette-slot (render-state-palette-owners rs) (render-state-palette-gens rs)
                             slot owner generation)
    (set-palette rs palette slot)
    t))

;;; --------------------------------------------------------------------------
;;; Swatches
;;; --------------------------------------------------------------------------

(defun upload-swatches (rs store)
  "Bring the GPU's copy of STORE up to date with its tables: for each range,
   the swatches its table has added since the last upload, or all of them when
   the range was last uploaded from another table or version
   (LEXTER-SWATCHES:PLAN-SWATCH-UPLOADS). Returns the number of spans
   uploaded."
  (let ((spans (plan-swatch-uploads store (render-state-swatch-records rs))))
    (loop :for (first count data start) :in spans
          :do (%write-texels (render-state-swatch-buffer rs) first data start count))
    (length spans)))

;;; --------------------------------------------------------------------------
;;; Uniform helpers
;;; --------------------------------------------------------------------------

(defun %set-uniforms (prog atlas win-w win-h pixel-scale palette-slots)
  "Set shader uniforms. PIXEL-SCALE multiplies the cell size for nearest-neighbor scaling."
  (gl:use-program prog)
  ;; Scale cell size by pixel-scale for integer scaling
  (gl:uniformi (gl:get-uniform-location prog "u_cell_size")
               (* (atlas-cell-width atlas) pixel-scale)
               (* (atlas-cell-height atlas) pixel-scale))
  (gl:uniformi (gl:get-uniform-location prog "u_glyph_size")
               (atlas-cell-width atlas) (atlas-cell-height atlas))
  (gl:uniformi (gl:get-uniform-location prog "u_viewport") win-w win-h)
  (gl:uniformi (gl:get-uniform-location prog "u_atlas_cols") (atlas-cols atlas))
  (gl:uniformi (gl:get-uniform-location prog "u_palette_slots") palette-slots)
  (gl:uniformi (gl:get-uniform-location prog "u_tile_cols") (atlas-tile-texture-cols atlas))
  ;; Texture unit bindings: atlas on unit 0, swatch store on unit 1, palette
  ;; store on unit 2, tile texture on unit 3
  (gl:uniformi (gl:get-uniform-location prog "u_atlas") 0)
  (gl:uniformi (gl:get-uniform-location prog "u_swatches") 1)
  (gl:uniformi (gl:get-uniform-location prog "u_palettes") 2)
  (gl:uniformi (gl:get-uniform-location prog "u_tiles") 3))

;;; --------------------------------------------------------------------------
;;; Public constructor
;;; --------------------------------------------------------------------------

(defun make-renderer (atlas win-w win-h &key (pixel-scale 1)
                                             (palette-slots +default-palette-slots+))
  "Create a RENDER-STATE.  A GL 3.3 core context must already be current.
   PIXEL-SCALE is an integer multiplier for nearest-neighbor scaling (1-16).
   PALETTE-SLOTS is how many palettes the palette store holds, at most 256;
   slot 0 is given the default palette. A cell names its own slot, in its
   header word."
  (assert (<= 1 pixel-scale 16) (pixel-scale)
          "Pixel scale must be between 1 and 16, got ~d" pixel-scale)
  (assert (<= 2 palette-slots 256) (palette-slots)
          "Palette slots must be between 2 and 256, got ~d" palette-slots)
  (let ((prog (%link-program +cell-vert+ +cell-frag+))
        (cv (%make-corner-vbo)))
    (multiple-value-bind (vao vbo) (%make-cell-vao cv)
     (multiple-value-bind (overlay-vao overlay-vbo) (%make-overlay-vao cv)
      (multiple-value-bind (sb st) (%make-texture-buffer +store-size+)
        (multiple-value-bind (pb pt) (%make-texture-buffer (* palette-slots +palette-entries+))
          (%set-uniforms prog atlas win-w win-h pixel-scale palette-slots)
          (let ((rs (make-render-state
                     :cell-prog prog :corner-vbo cv :cell-vao vao :record-vbo vbo
                     :overlay-vao overlay-vao :overlay-vbo overlay-vbo
                     :swatch-buffer sb :swatch-texture st
                     :palette-buffer pb :palette-texture pt
                     :palette-slots palette-slots
                     :palette-owners (make-array palette-slots :initial-element nil)
                     :palette-gens (make-array palette-slots :element-type 'fixnum
                                                             :initial-element 0)
                     :grid-cols-loc (gl:get-uniform-location prog "u_grid_cols")
                     :blink-off-loc (gl:get-uniform-location prog "u_blink_off")
                     :clocks-loc (gl:get-uniform-location prog "u_clocks")
                     :overlay-loc (gl:get-uniform-location prog "u_overlay")
                     :atlas atlas :win-w win-w :win-h win-h
                     :pixel-scale pixel-scale)))
            (gl:use-program 0)
            (set-palette rs (make-default-palette) 0)
            rs)))))))

;;; --------------------------------------------------------------------------
;;; GPU timer queries (frame statistics, LEXTER-0034)
;;; --------------------------------------------------------------------------
;;;
;;; A frame drawn with statistics takes a set of three TIME_ELAPSED queries
;;; from a ring: one around the grid's pass, one around the overlay pass, and
;;; one around the offscreen target's blit. A set is read when its results
;;; are available, at the start of a later frame, so that waiting for the GPU
;;; never stalls the pipeline; a frame that finds the next set still pending
;;; is not timed.

(defconstant +gpu-passes+ 3
  "The passes timed in each frame: the grid's, the overlay list's, and the
   offscreen target's blit.")

(defstruct (gpu-timers (:constructor %make-gpu-timers))
  "A ring of DEPTH sets of +GPU-PASSES+ query objects, and for each set the
   tick of the statistics it times, -1 while it is free, and the passes
   issued, a bit for each."
  (depth 4 :type fixnum)
  (ids (make-array 0 :element-type '(unsigned-byte 32))
   :type (simple-array (unsigned-byte 32) (*)))
  (ticks (make-array 0 :element-type 'fixnum) :type (simple-array fixnum (*)))
  (origins (make-array 0 :element-type 'fixnum) :type (simple-array fixnum (*)))
  (issued (make-array 0 :element-type '(unsigned-byte 8))
   :type (simple-array (unsigned-byte 8) (*)))
  ;; The set the frame in progress uses, or -1; and the set the next frame takes
  (current -1 :type fixnum)
  (next 0 :type fixnum)
  ;; Eight bytes of foreign memory, for the results
  (scratch (cffi:null-pointer)))

(defun enable-gpu-timers (rs &key (depth 4))
  "Make RS time each frame drawn with statistics with GPU timer queries, in a
   ring of DEPTH sets. A GL context must be current. Returns RS."
  (unless (render-state-gpu-timers rs)
    (let ((ids (gl:gen-queries (* depth +gpu-passes+))))
      (setf (render-state-gpu-timers rs)
            (%make-gpu-timers
             :depth depth
             :ids (make-array (length ids) :element-type '(unsigned-byte 32)
                                           :initial-contents ids)
             :ticks (make-array depth :element-type 'fixnum :initial-element -1)
             :origins (make-array depth :element-type 'fixnum :initial-element 0)
             :issued (make-array depth :element-type '(unsigned-byte 8) :initial-element 0)
             :scratch (cffi:foreign-alloc :uint64)))))
  rs)

(defun disable-gpu-timers (rs)
  "Stop timing RS's frames, and delete its queries. A GL context must be
   current."
  (let ((timers (render-state-gpu-timers rs)))
    (when timers
      (gl:delete-queries (coerce (gpu-timers-ids timers) 'list))
      (cffi:foreign-free (gpu-timers-scratch timers))
      (setf (render-state-gpu-timers rs) nil))))

(defun gpu-timers-enabled-p (rs)
  (and (render-state-gpu-timers rs) t))

(defun %query-id (timers set pass)
  (aref (gpu-timers-ids timers) (+ (* set +gpu-passes+) pass)))

(defun %query-available-p (timers id)
  (let ((ptr (gpu-timers-scratch timers)))
    (%gl:get-query-object-iv id :query-result-available ptr)
    (/= 0 (cffi:mem-ref ptr :int32))))

(defun %query-result (timers id)
  (let ((ptr (gpu-timers-scratch timers)))
    (%gl:get-query-object-ui64v id :query-result ptr)
    (cffi:mem-ref ptr :uint64)))

(defun %collect-gpu-times (timers stats)
  "Record in STATS the times of every pending set of TIMERS whose results are
   available, and free those sets. A set taken for statistics other than
   STATS's present run is freed unread."
  (dotimes (set (gpu-timers-depth timers))
    (let ((tick (aref (gpu-timers-ticks timers) set))
          (issued (aref (gpu-timers-issued timers) set)))
      (when (and (>= tick 0)
                 (loop :for pass :below +gpu-passes+
                       :always (or (not (logbitp pass issued))
                                   (%query-available-p timers (%query-id timers set pass)))))
        (flet ((result (pass)
                 (if (logbitp pass issued)
                     (%query-result timers (%query-id timers set pass))
                     0)))
          (let ((grid (result 0)) (overlays (result 1)) (blit (result 2)))
            (when (= (aref (gpu-timers-origins timers) set)
                     (lexter/frame-stats:frame-stats-origin stats))
              (lexter/frame-stats:record-gpu-times stats tick grid overlays blit))))
        (setf (aref (gpu-timers-ticks timers) set) -1)))))

(defun %begin-gpu-frame (rs stats)
  "Choose the set of RS's timers that times the frame in progress, when STATS
   is given and a set is free, after recording the results available."
  (let ((timers (render-state-gpu-timers rs)))
    (when timers
      (setf (gpu-timers-current timers) -1)
      (when stats
        (%collect-gpu-times timers stats)
        (let ((set (gpu-timers-next timers)))
          (when (minusp (aref (gpu-timers-ticks timers) set))
            (setf (aref (gpu-timers-ticks timers) set) (lexter/frame-stats:current-tick stats)
                  (aref (gpu-timers-origins timers) set) (lexter/frame-stats:frame-stats-origin stats)
                  (aref (gpu-timers-issued timers) set) 0
                  (gpu-timers-current timers) set
                  (gpu-timers-next timers) (mod (1+ set) (gpu-timers-depth timers)))))))))

(defmacro %timing-pass ((rs pass) &body body)
  "Run BODY, within a query of PASS of the set that times RS's frame in
   progress, if any."
  (let ((timers (gensym "TIMERS")) (set (gensym "SET")))
    `(let* ((,timers (render-state-gpu-timers ,rs))
            (,set (if ,timers (gpu-timers-current ,timers) -1)))
       (if (minusp ,set)
           (progn ,@body)
           (progn
             (%gl:begin-query :time-elapsed (%query-id ,timers ,set ,pass))
             (multiple-value-prog1 (progn ,@body)
               (%gl:end-query :time-elapsed)
               (setf (aref (gpu-timers-issued ,timers) ,set)
                     (logior (aref (gpu-timers-issued ,timers) ,set) (ash 1 ,pass)))))))))

;;; --------------------------------------------------------------------------
;;; Offscreen render target (opt-in: post-processing + screenshots)
;;; --------------------------------------------------------------------------

(defun %ensure-offscreen (rs w h)
  "Allocate or resize the offscreen FBO + RGBA8 color texture to W x H.
   A GL context must be current. Returns the FBO id."
  (let ((tex (render-state-offscreen-tex rs))
        (fbo (render-state-offscreen-fbo rs)))
    ;; (Re)allocate the color texture when missing or size changed.
    (unless (and tex (= (render-state-offscreen-w rs) w)
                 (= (render-state-offscreen-h rs) h))
      (unless tex
        (setf tex (first (gl:gen-textures 1))
              (render-state-offscreen-tex rs) tex))
      (gl:bind-texture :texture-2d tex)
      (gl:tex-parameter :texture-2d :texture-min-filter :nearest)
      (gl:tex-parameter :texture-2d :texture-mag-filter :nearest)
      (gl:tex-parameter :texture-2d :texture-wrap-s :clamp-to-edge)
      (gl:tex-parameter :texture-2d :texture-wrap-t :clamp-to-edge)
      (gl:tex-image-2d :texture-2d 0 :rgba8 w h 0 :rgba :unsigned-byte
                       (cffi:null-pointer))
      (gl:bind-texture :texture-2d 0)
      (setf (render-state-offscreen-w rs) w
            (render-state-offscreen-h rs) h))
    ;; Create the FBO once and attach the (current) texture.
    (unless fbo
      (setf fbo (first (gl:gen-framebuffers 1))
            (render-state-offscreen-fbo rs) fbo))
    (gl:bind-framebuffer :framebuffer fbo)
    (gl:framebuffer-texture-2d :framebuffer :color-attachment0 :texture-2d tex 0)
    (let ((status (gl:check-framebuffer-status :framebuffer)))
      (unless (member status '(:framebuffer-complete :framebuffer-complete-oes))
        (gl:bind-framebuffer :framebuffer 0)
        (error "Offscreen framebuffer incomplete: ~a" status)))
    (gl:bind-framebuffer :framebuffer 0)
    fbo))

(defun enable-offscreen (rs)
  "Turn on offscreen rendering. Subsequent RENDER-FRAME calls draw into an FBO
   sized to the current window; PRESENT-OFFSCREEN blits it to the window and
   CAPTURE-PIXELS can read it back."
  (%ensure-offscreen rs (render-state-win-w rs) (render-state-win-h rs))
  (setf (render-state-offscreen-enabled rs) t))

(defun disable-offscreen (rs)
  "Turn off offscreen rendering (RENDER-FRAME draws to the window directly)."
  (setf (render-state-offscreen-enabled rs) nil))

(defun offscreen-enabled-p (rs)
  (render-state-offscreen-enabled rs))

(defun resize-offscreen (rs w h)
  "Resize the offscreen target to W x H if it exists."
  (when (render-state-offscreen-fbo rs)
    (%ensure-offscreen rs w h)))

(defun present-offscreen (rs)
  "Blit the offscreen color buffer to the default framebuffer so the window
   shows the rendered frame. No-op when offscreen rendering is disabled.
   (Phase 2 will replace this 1:1 blit with the post-processing effect chain.)"
  (when (and (render-state-offscreen-enabled rs)
             (render-state-offscreen-fbo rs))
    (let ((w (render-state-offscreen-w rs))
          (h (render-state-offscreen-h rs)))
      (gl:bind-framebuffer :read-framebuffer (render-state-offscreen-fbo rs))
      (gl:bind-framebuffer :draw-framebuffer 0)
      ;; Timed as the third pass of the frame's set, when it has one
      (%timing-pass (rs 2)
        (%gl:blit-framebuffer 0 0 w h 0 0 w h :color-buffer-bit :nearest))
      (gl:bind-framebuffer :framebuffer 0))))

(defun capture-pixels (rs)
  "Read the offscreen color buffer back as an (H W 3) (unsigned-byte 8) array,
   row 0 = top of the image (GL's bottom-up order is flipped here). Offscreen
   rendering must be enabled and a frame must have been rendered into it."
  (unless (and (render-state-offscreen-enabled rs)
               (render-state-offscreen-fbo rs))
    (error "capture-pixels: offscreen rendering is not enabled"))
  (let* ((w (render-state-offscreen-w rs))
         (h (render-state-offscreen-h rs)))
    (gl:bind-framebuffer :read-framebuffer (render-state-offscreen-fbo rs))
    (gl:read-buffer :color-attachment0)
    ;; Tightly-packed rows: avoid the default 4-byte pack alignment skewing
    ;; rows whose byte width (w*3) is not a multiple of 4.
    (gl:pixel-store :pack-alignment 1)
    (let ((flat (gl:read-pixels 0 0 w h :rgb :unsigned-byte))
          (out  (make-array (list h w 3) :element-type '(unsigned-byte 8))))
      (gl:bind-framebuffer :read-framebuffer 0)
      ;; FLAT is bottom-up row-major (W*3 per row); flip to top-down (H W 3).
      (dotimes (row h)
        (let ((src-row (* (- h 1 row) w 3)))
          (dotimes (col w)
            (let ((src (+ src-row (* col 3))))
              (setf (aref out row col 0) (aref flat src)
                    (aref out row col 1) (aref flat (+ src 1))
                    (aref out row col 2) (aref flat (+ src 2)))))))
      out)))

;;; --------------------------------------------------------------------------
;;; Per-frame render
;;; --------------------------------------------------------------------------

(defun %upload-records (rs grid)
  "Bring the GPU's copy of GRID's records up to date: the whole array when GRID
   is not the grid last drawn or its size has changed, and otherwise each run
   of rows whose stamps are newer than those taken (PLAN-RECORD-UPLOADS).
   Returns the number of spans uploaded."
  (let ((records (display-grid-records grid))
        (row-bytes (* (display-grid-cols grid) +record-bytes+)))
    (multiple-value-bind (spans whole) (plan-record-uploads grid (render-state-record-uploads rs))
      (gl:bind-buffer :array-buffer (render-state-record-vbo rs))
      (cffi:with-pointer-to-vector-data (ptr records)
        (if (or whole (/= (length records) (render-state-record-capacity rs)))
            (progn
              (%gl:buffer-data :array-buffer (length records) ptr :dynamic-draw)
              (setf (render-state-record-capacity rs) (length records)))
            (loop :for (first count) :in spans
                  :do (%gl:buffer-sub-data :array-buffer (* first row-bytes) (* count row-bytes)
                                           (cffi:inc-pointer ptr (* first row-bytes))))))
      (gl:bind-buffer :array-buffer 0)
      (length spans))))

(defun render-frame (rs grid store &key blink-off overlays stats (clocks '(0 0)))
  "Render one frame of GRID, whose swatch indices are global indices of
   STORE, in one instanced draw of its records, and then OVERLAYS, an overlay
   list, over it in a second, in list order (LEXTER-D93). BLINK-OFF is the
   blink phase: while it is true, the topmost layer of a blinking cell or
   instance is not drawn (LEXTER-D94). CLOCKS, the steps of the two cycle
   clocks, cycle the colors of tile cells (LEXTER-D95). Call after making the
   GL context current.
   When offscreen rendering is enabled, draws into the offscreen FBO; otherwise
   draws to the default framebuffer.
   STATS, frame statistics in a tick, takes the times of the :SWATCHES,
   :RECORDS, and :DRAWS stages, and, while RS's GPU timers are on, the GPU's
   times of the passes, a few frames later (LEXTER/FRAME-STATS)."
  (%begin-gpu-frame rs stats)
  (if (render-state-offscreen-enabled rs)
      (progn
        (%ensure-offscreen rs (render-state-win-w rs) (render-state-win-h rs))
        (gl:bind-framebuffer :framebuffer (render-state-offscreen-fbo rs))
        (gl:viewport 0 0 (render-state-offscreen-w rs) (render-state-offscreen-h rs)))
      (gl:bind-framebuffer :framebuffer 0))
  (gl:clear-color 0.0 0.0 0.0 1.0)
  (gl:clear :color-buffer-bit)
  ;; Bring the swatch store and the records up to date
  (upload-swatches rs store)
  (when stats (lexter/frame-stats:mark-stage stats :swatches))
  (%upload-records rs grid)
  (when stats (lexter/frame-stats:mark-stage stats :records))
  (let ((prog (render-state-cell-prog rs))
        (cells (* (display-grid-cols grid) (display-grid-rows grid))))
    ;; Bind the atlas to unit 0, the swatch store to unit 1, the palette store
    ;; to unit 2
    (gl:active-texture :texture0)
    (gl:bind-texture :texture-2d (atlas-texture-id (render-state-atlas rs)))
    (gl:active-texture :texture1)
    (gl:bind-texture :texture-buffer (render-state-swatch-texture rs))
    (gl:active-texture :texture2)
    (gl:bind-texture :texture-buffer (render-state-palette-texture rs))
    (gl:active-texture :texture3)
    (gl:bind-texture :texture-2d (atlas-tile-texture-id (render-state-atlas rs)))
    (gl:active-texture :texture0)
    (when (plusp cells)
      (gl:use-program prog)
      (gl:uniformi (render-state-grid-cols-loc rs) (display-grid-cols grid))
      (gl:uniformi (render-state-blink-off-loc rs) (if blink-off 1 0))
      (%gl:uniform-2ui (render-state-clocks-loc rs) (first clocks) (second clocks))
      (gl:uniformi (render-state-overlay-loc rs) 0)
      (gl:disable :blend)
      (gl:bind-vertex-array (render-state-cell-vao rs))
      (%timing-pass (rs 0)
        (%gl:draw-arrays-instanced :triangle-strip 0 4 cells)))
    (when (and overlays (plusp (lexter/overlays:overlay-list-count overlays)))
      (%timing-pass (rs 1)
        (%draw-overlays rs prog overlays))))
  (gl:bind-vertex-array 0)
  (gl:use-program 0)
  (when stats (lexter/frame-stats:mark-stage stats :draws)))

(defun %draw-overlays (rs prog overlays)
  "Upload the instances of OVERLAYS whole, and draw them over the grid in one
   instanced call of PROG, in list order (LEXTER-O85)."
  (let ((count (lexter/overlays:overlay-list-count overlays))
        (instances (lexter/overlays:overlay-list-instances overlays)))
    (gl:bind-buffer :array-buffer (render-state-overlay-vbo rs))
    (cffi:with-pointer-to-vector-data (ptr instances)
      (%gl:buffer-data :array-buffer (* count +overlay-bytes+) ptr :stream-draw))
    (gl:bind-buffer :array-buffer 0)
    (gl:use-program prog)
    (gl:uniformi (render-state-overlay-loc rs) 1)
    (gl:disable :blend)
    (gl:bind-vertex-array (render-state-overlay-vao rs))
    (%gl:draw-arrays-instanced :triangle-strip 0 4 count)
    (gl:uniformi (render-state-overlay-loc rs) 0)))

;;; --------------------------------------------------------------------------
;;; Viewport and scale update
;;; --------------------------------------------------------------------------

(defun update-viewport (rs win-w win-h)
  "Update renderer viewport after a window resize. Preserves current pixel-scale."
  (setf (render-state-win-w rs) win-w
        (render-state-win-h rs) win-h)
  (gl:viewport 0 0 win-w win-h)
  ;; Keep the offscreen target matched to the window size.
  (resize-offscreen rs win-w win-h)
  (let ((atlas (render-state-atlas rs))
        (scale (render-state-pixel-scale rs)))
    (%set-uniforms (render-state-cell-prog rs) atlas win-w win-h scale
                   (render-state-palette-slots rs))
    (gl:use-program 0)))

(defun set-pixel-scale (rs scale)
  "Change the pixel scale factor. Requires re-setting uniforms."
  (assert (<= 1 scale 16) (scale)
          "Pixel scale must be between 1 and 16, got ~d" scale)
  (setf (render-state-pixel-scale rs) scale)
  (let ((atlas (render-state-atlas rs))
        (win-w (render-state-win-w rs))
        (win-h (render-state-win-h rs)))
    (%set-uniforms (render-state-cell-prog rs) atlas win-w win-h scale
                   (render-state-palette-slots rs))
    (gl:use-program 0)))

(defun pixel-scale (rs)
  "Return the current pixel scale factor."
  (render-state-pixel-scale rs))

(defun scaled-cell-size (rs)
  "Return the effective cell size (width . height) after scaling."
  (let ((atlas (render-state-atlas rs))
        (scale (render-state-pixel-scale rs)))
    (cons (* (atlas-cell-width atlas) scale)
          (* (atlas-cell-height atlas) scale))))

;;; --------------------------------------------------------------------------
;;; Cleanup
;;; --------------------------------------------------------------------------

(defun destroy-renderer (rs)
  (gl:delete-program (render-state-cell-prog rs))
  (gl:delete-buffers (list (render-state-corner-vbo rs)
                           (render-state-record-vbo rs)
                           (render-state-overlay-vbo rs)
                           (render-state-swatch-buffer rs)
                           (render-state-palette-buffer rs)))
  (gl:delete-textures (list (render-state-swatch-texture rs)
                            (render-state-palette-texture rs)))
  (gl:delete-vertex-arrays (list (render-state-cell-vao rs)
                                 (render-state-overlay-vao rs)))
  ;; Offscreen render target, if allocated.
  (when (render-state-offscreen-fbo rs)
    (gl:delete-framebuffers (list (render-state-offscreen-fbo rs)))
    (setf (render-state-offscreen-fbo rs) nil))
  (when (render-state-offscreen-tex rs)
    (gl:delete-textures (list (render-state-offscreen-tex rs)))
    (setf (render-state-offscreen-tex rs) nil))
  (disable-gpu-timers rs))

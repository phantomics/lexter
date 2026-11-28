(in-package #:lexter/gui)

;;;; GUI iteration protocol: a steppable window lifecycle.
;;;;
;;;; A "GUI object" owns a GLFW window plus its OpenGL context and is advanced
;;;; one frame at a time by GUI-TICK. The blocking loop does not live inside the
;;;; object -- it lives in the dispatcher (RUN-GUI-LOOP). Because each tick makes
;;;; its own context current before touching GL, a single main thread can service
;;;; several windows by polling GLFW once and ticking each object in turn.
;;;;
;;;; Lexter remains single-threaded: all of an object's work (I/O, parsing,
;;;; rendering) happens on the dispatcher's thread, in the same call stack, once
;;;; per tick. The only thing hoisted out of the object is the loop itself.
;;;; Between ticks the dispatcher waits until the earliest time an object
;;;; needs one, or an event; one thread, the descriptor watcher, wakes it when
;;;; output arrives, and touches nothing else (watcher.lisp,
;;;; LEXTER-DRAFT-frame-pacing-D3, LEXTER-DRAFT-frame-pacing-O2).
;;;;
;;;; GLFW initialization and termination are owned by the *caller* of
;;;; RUN-GUI-LOOP (the standalone entry-point wrappers today; an Origin
;;;; main-thread dispatcher later), never by individual objects. The dispatcher
;;;; assumes GLFW is already initialized and every object already GUI-INITIALIZEd.

;;; --------------------------------------------------------------------------
;;; Protocol
;;; --------------------------------------------------------------------------

(defgeneric gui-initialize (object)
  (:documentation
   "Create OBJECT's GLFW window, OpenGL context, and rendering/backend resources,
    and register its input callbacks. Must run on the main thread, after
    GLFW has been initialized. GLFW-CREATE-WINDOW makes the new window's context
    current, so any GL resources created here belong to that context.
    Returns OBJECT."))

(defgeneric gui-tick (object)
  (:documentation
   "Advance OBJECT by exactly one frame. Makes OBJECT's GL context current,
    processes its pending I/O, and renders if anything is dirty. Does NOT call
    GLFW:POLL-EVENTS -- the dispatcher polls once for all windows before ticking.
    Returns a generalized boolean: true if OBJECT is still alive, NIL if it has
    finished and should be destroyed."))

(defgeneric gui-destroy (object)
  (:documentation
   "Release every resource owned by OBJECT, including its GLFW window. Must be
    idempotent: after the first call (which clears the window slot) further calls
    are no-ops. Runs on the main thread."))

(defgeneric gui-window (object)
  (:documentation
   "Return OBJECT's GLFW window handle, or NIL if it has not been initialized or
    has already been destroyed."))

(defgeneric gui-alive-p (object)
  (:documentation
   "Return true if OBJECT still has a live window/session."))

;;; --------------------------------------------------------------------------
;;; The display's refresh rate (LEXTER-0039)
;;; --------------------------------------------------------------------------
;;;
;;; GLFW gives a video mode's refresh rate as a whole number: on X11 it
;;; rounds the rate of the XRandR mode, its dot clock over its total pixels,
;;; so that a display at 59.95 Hz is said to be at 60, and frames paced at 60
;;; fall now and then two in one refresh. The rate is computed here as GLFW
;;; computes it, without the rounding. GLFW opens libXrandr privately, so it
;;; is opened again, and its functions are found when they are called.

(cffi:defcstruct xrr-screen-resources
  (timestamp :unsigned-long)
  (config-timestamp :unsigned-long)
  (ncrtc :int)
  (crtcs :pointer)
  (noutput :int)
  (outputs :pointer)
  (nmode :int)
  (modes :pointer))

(cffi:defcstruct xrr-mode-info
  (id :unsigned-long)
  (width :unsigned-int)
  (height :unsigned-int)
  (dot-clock :unsigned-long)
  (hsync-start :unsigned-int)
  (hsync-end :unsigned-int)
  (htotal :unsigned-int)
  (hskew :unsigned-int)
  (vsync-start :unsigned-int)
  (vsync-end :unsigned-int)
  (vtotal :unsigned-int)
  (name :pointer)
  (name-length :unsigned-int)
  (mode-flags :unsigned-long))

(cffi:defcstruct xrr-crtc-info
  (timestamp :unsigned-long)
  (x :int)
  (y :int)
  (width :unsigned-int)
  (height :unsigned-int)
  (mode :unsigned-long))

(defconstant +rr-interlace+ #x10)
(defconstant +rr-double-scan+ #x20)

(defun mode-refresh-rate (dot-clock htotal vtotal &optional (flags 0))
  "The refresh rate, in hertz, of a video mode whose pixel clock runs at
   DOT-CLOCK a second over HTOTAL by VTOTAL pixels, with the XRandR mode
   FLAGS: a double-scanned mode draws each line twice, an interlaced one
   half its lines a field. 0 when a total is 0."
  (let ((lines (* vtotal
                  (if (logtest flags +rr-double-scan+) 2 1)
                  (if (logtest flags +rr-interlace+) 1/2 1))))
    (if (or (zerop htotal) (zerop lines))
        0
        (/ dot-clock (* htotal lines 1d0)))))

(defun %xrandr-function (name)
  "The address of libXrandr's function NAME, opening the library when it is
   not open; NIL when it cannot be."
  (or (cffi:foreign-symbol-pointer name)
      (progn (ignore-errors (cffi:load-foreign-library "libXrandr.so.2"))
             (cffi:foreign-symbol-pointer name))))

(defun %xrandr-refresh-rate (monitor)
  "The refresh rate of MONITOR's current XRandR mode, or NIL when GLFW runs
   on no X11 display or XRandR cannot say."
  (let ((get-display (cffi:foreign-symbol-pointer "glfwGetX11Display"))
        (get-adapter (cffi:foreign-symbol-pointer "glfwGetX11Adapter")))
    (when (and get-display get-adapter)
      (let ((display (cffi:foreign-funcall-pointer get-display () :pointer))
            (crtc (cffi:foreign-funcall-pointer get-adapter () :pointer monitor :unsigned-long))
            (get-resources (%xrandr-function "XRRGetScreenResourcesCurrent"))
            (free-resources (%xrandr-function "XRRFreeScreenResources"))
            (get-crtc (%xrandr-function "XRRGetCrtcInfo"))
            (free-crtc (%xrandr-function "XRRFreeCrtcInfo")))
        (when (and (not (cffi:null-pointer-p display)) (plusp crtc)
                   get-resources free-resources get-crtc free-crtc)
          (let ((resources (cffi:foreign-funcall-pointer
                            get-resources ()
                            :pointer display
                            :unsigned-long (cffi:foreign-funcall "XDefaultRootWindow"
                                                                 :pointer display :unsigned-long)
                            :pointer)))
            (unless (cffi:null-pointer-p resources)
              (unwind-protect
                   (let ((info (cffi:foreign-funcall-pointer get-crtc ()
                                                             :pointer display :pointer resources
                                                             :unsigned-long crtc :pointer)))
                     (unless (cffi:null-pointer-p info)
                       (unwind-protect
                            (let ((mode (cffi:foreign-slot-value info '(:struct xrr-crtc-info) 'mode)))
                              (cffi:with-foreign-slots ((nmode modes) resources
                                                        (:struct xrr-screen-resources))
                                (loop :for i :below nmode
                                      :for m := (cffi:mem-aptr modes '(:struct xrr-mode-info) i)
                                      :when (= mode (cffi:foreign-slot-value
                                                     m '(:struct xrr-mode-info) 'id))
                                        :return (cffi:with-foreign-slots
                                                    ((dot-clock htotal vtotal mode-flags) m
                                                     (:struct xrr-mode-info))
                                                  (let ((rate (mode-refresh-rate dot-clock htotal
                                                                                 vtotal mode-flags)))
                                                    (and (plusp rate) rate))))))
                         (cffi:foreign-funcall-pointer free-crtc () :pointer info :void))))
                (cffi:foreign-funcall-pointer free-resources () :pointer resources :void)))))))))

(defun monitor-refresh-rate (monitor)
  "The refresh rate of MONITOR's current video mode, in hertz: on X11 as
   exactly as XRandR gives it, 59.95 where GLFW says 60; elsewhere, or when
   XRandR cannot say, GLFW's whole number; 0 when unknown, as a virtual X
   server reports. GLFW must be initialized."
  (or (ignore-errors (%xrandr-refresh-rate monitor))
      (ignore-errors (getf (glfw:get-video-mode monitor) '%cl-glfw3::refresh-rate))
      0))

(defgeneric gui-next-deadline (object)
  (:documentation
   "The seconds until OBJECT next needs a tick, as its last tick left it: 0 for
    at once, a positive real, or NIL for not until something happens, an event
    or output on a descriptor it has armed (LEXTER-DRAFT-frame-pacing-D3).
    The default, 0, keeps the loop running for an object that does not say.")
  (:method (object)
    (declare (ignore object))
    0))

;;; --------------------------------------------------------------------------
;;; The desktop's compositor (LEXTER-DRAFT-frame-pacing-O1)
;;; --------------------------------------------------------------------------

(defun desktop-compositing-p ()
  "True when a desktop compositor presents windows, so that a frame drawn
   without waiting for vertical blank does not tear. On X11, when the
   selection _NET_WM_CM_S<screen> has an owner, as a compositing manager
   takes it; on the other platforms GLFW runs on, Wayland, macOS, and
   Windows, whose desktops always composite, true. GLFW must be
   initialized."
  (let ((get-display (cffi:foreign-symbol-pointer "glfwGetX11Display")))
    (if (or (null get-display)
            (null (cffi:foreign-symbol-pointer "XGetSelectionOwner")))
        t
        (let ((display (cffi:foreign-funcall-pointer get-display () :pointer)))
          (if (cffi:null-pointer-p display)
              t
              (let* ((screen (cffi:foreign-funcall "XDefaultScreen" :pointer display :int))
                     (atom (cffi:foreign-funcall "XInternAtom"
                                                 :pointer display
                                                 :string (format nil "_NET_WM_CM_S~d" screen)
                                                 :int 0
                                                 :unsigned-long)))
                (/= 0 (cffi:foreign-funcall "XGetSelectionOwner"
                                            :pointer display :unsigned-long atom
                                            :unsigned-long))))))))

;;; --------------------------------------------------------------------------
;;; Dispatcher
;;; --------------------------------------------------------------------------

(cffi:defcfun ("glfwWaitEventsTimeout" %wait-events-timeout) :void
  (timeout :double))

(defun post-empty-event ()
  "Wake a dispatcher waiting for GLFW's events. May be called from any thread
   while GLFW is initialized."
  (glfw:post-empty-event))

(defun wait-seconds (deadlines &optional longest)
  "How long a dispatcher waits whose objects' GUI-NEXT-DEADLINEs are
   DEADLINES: 0 when any is 0, else the least of them, or NIL when none gives
   one; LONGEST at most, when given."
  (let ((least longest))
    (dolist (deadline deadlines least)
      (when deadline
        (setf least (if least (min least deadline) deadline))))))

(defun wait-for-work (objects &key longest)
  "Process GLFW's events, for every window, waiting first until the earliest
   time any of OBJECTS needs a tick, an event, or an empty event posted, as
   the descriptor watcher posts when output arrives; LONGEST seconds at most
   when given (LEXTER-DRAFT-frame-pacing-D3)."
  (let ((wait (wait-seconds (mapcar #'gui-next-deadline objects) longest)))
    (cond ((null wait) (glfw:wait-events))
          ((<= wait 0) (glfw:poll-events))
          (t (%wait-events-timeout (coerce wait 'double-float))))))

(defun run-gui-loop (objects &key stop-flag)
  "Main-thread dispatcher for a set of GUI OBJECTS.

OBJECTS is a list of already-GUI-INITIALIZEd objects. Each iteration processes
GLFW's events once (servicing every window's callbacks), waiting first until an
object needs a tick or output arrives (WAIT-FOR-WORK), then ticks every live
object in turn.
An object whose GUI-TICK returns NIL is GUI-DESTROYed and dropped from the active
set. The loop returns when no live objects remain, or when STOP-FLAG -- a list
whose CAR is checked each iteration -- has a NIL car. The list of survivors (live
objects still present when a STOP-FLAG stop occurred) is returned so the caller
can tear them down.

This function assumes GLFW:INITIALIZE has already been called and does NOT call
GLFW:TERMINATE; GLFW lifetime is the caller's responsibility. The descriptor
watcher runs while it does."
  (let ((live (copy-list objects)))
    (with-descriptor-watcher (#'post-empty-event)
      (loop :while (and live
                        (or (null stop-flag) (car stop-flag)))
            :do (wait-for-work live)
                (setf live
                      (loop :for obj :in live
                            :if (gui-tick obj)
                              :collect obj
                            :else
                              :do (gui-destroy obj)))))
    live))

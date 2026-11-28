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

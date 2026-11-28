(in-package #:lexter/gui)

;;;; The descriptor watcher (LEXTER-DRAFT-frame-pacing-O2)
;;;;
;;;; A dispatcher that waits for GLFW's events cannot wait on the descriptors
;;;; its panes read: GLFW's wait ends on a window's event, its timeout, or an
;;;; empty event posted from any thread. One thread for the whole image waits
;;;; with poll on every armed descriptor, and on a pipe of its own by which
;;;; the set changes; when one is readable it disarms it and calls the wake
;;;; function its dispatcher gave, which posts GLFW an empty event. The main
;;;; thread arms a descriptor again once it has read it dry, so that the same
;;;; bytes do not wake it twice. The thread touches nothing but the set of
;;;; descriptors.
;;;;
;;;; A descriptor that woke the dispatcher and gave nothing, as a socket at
;;;; its end does, is watched again only after a delay, which doubles each
;;;; time it does so, so that it cannot keep the loop from waiting.

(cffi:defcstruct watcher-pollfd
  (fd      :int)
  (events  :short)
  (revents :short))

(cffi:defcfun ("poll" %watcher-poll) :int
  (fds :pointer) (nfds :unsigned-long) (timeout :int))
(cffi:defcfun ("pipe" %watcher-pipe) :int (fds :pointer))
(cffi:defcfun ("read" %watcher-read) :long (fd :int) (buf :pointer) (count :unsigned-long))
(cffi:defcfun ("write" %watcher-write) :long (fd :int) (buf :pointer) (count :unsigned-long))

(defconstant +watcher-pollin+ #x0001)
(defconstant +watcher-f-getfl+ 3)
(defconstant +watcher-f-setfl+ 4)
(defconstant +watcher-o-nonblock+ #o4000)

(defconstant +first-quiet-delay-ns+ 1000000
  "The delay before a descriptor that woke the dispatcher and gave nothing is
   watched again, the first time it does so.")

(defconstant +last-quiet-delay-ns+ 1000000000
  "The longest such delay.")

(defstruct (watched (:constructor make-watched ()))
  "A descriptor's state: armed, watched for reading; fired, disarmed by
   being readable; and the delay last given it when it gave nothing, and the
   time before which it is not watched."
  (armed nil :type boolean)
  (fired nil :type boolean)
  (delay 0 :type fixnum)
  (not-before 0 :type fixnum))

(defvar *watch-lock* (sb-thread:make-mutex :name "lexter descriptor watcher"))
(defvar *watched* (make-hash-table)
  "Each descriptor known to the watcher, to its WATCHED state.")
(defvar *watcher-thread* nil)
(defvar *watcher-users* 0
  "The dispatchers that have started the watcher and not yet stopped it.")
(defvar *watcher-stop* nil)
(defvar *watcher-pipe* nil
  "The pipe that wakes the watcher's poll, as (read-end . write-end).")

(defun next-quiet-delay (delay)
  "The delay before a descriptor that woke the dispatcher and gave nothing is
   watched again, after a last delay of DELAY nanoseconds: +FIRST-QUIET-DELAY-NS+
   the first time, then twice the last, and +LAST-QUIET-DELAY-NS+ at most."
  (if (zerop delay)
      +first-quiet-delay-ns+
      (min +last-quiet-delay-ns+ (* 2 delay))))

(defun %set-nonblocking (fd)
  (let ((flags (cffi:foreign-funcall "fcntl" :int fd :int +watcher-f-getfl+ :int)))
    (cffi:foreign-funcall "fcntl" :int fd :int +watcher-f-setfl+
                                  :int (logior flags +watcher-o-nonblock+) :int)))

(defun %make-watcher-pipe ()
  (cffi:with-foreign-object (fds :int 2)
    (unless (zerop (%watcher-pipe fds))
      (error "The descriptor watcher could not make its pipe."))
    (let ((in (cffi:mem-aref fds :int 0))
          (out (cffi:mem-aref fds :int 1)))
      (%set-nonblocking in)
      (%set-nonblocking out)
      (cons in out))))

(defun %poke-watcher ()
  "Wake the watcher's poll, so that it takes the set of descriptors again."
  (let ((pipe *watcher-pipe*))
    (when (and pipe *watcher-thread*)
      (cffi:with-foreign-object (byte :uint8)
        (setf (cffi:mem-ref byte :uint8) 1)
        (%watcher-write (cdr pipe) byte 1)))))

(defun %drain-watcher-pipe (fd)
  (cffi:with-foreign-object (buf :uint8 64)
    (loop :while (= 64 (%watcher-read fd buf 64)))))

(defun watch-descriptor (fd &key quiet (now (lexter/frame-stats:now-ns)))
  "Arm FD, so that the watcher wakes the dispatcher when it is readable, once.
   QUIET says that FD woke the dispatcher and gave nothing since it was last
   armed; it is then watched only after a delay (NEXT-QUIET-DELAY) from NOW.
   An armed descriptor stays as it is. Returns true when FD was not armed
   and now is."
  (let ((armed
          (sb-thread:with-mutex (*watch-lock*)
            (let ((w (gethash fd *watched*)))
              (cond ((null w)
                     (setf w (make-watched)
                           (gethash fd *watched*) w
                           (watched-armed w) t))
                    ((watched-armed w) nil)
                    (t
                     (if (and quiet (watched-fired w))
                         (setf (watched-delay w) (next-quiet-delay (watched-delay w))
                               (watched-not-before w) (+ now (watched-delay w)))
                         (setf (watched-delay w) 0
                               (watched-not-before w) 0))
                     (setf (watched-fired w) nil
                           (watched-armed w) t)))))))
    (when armed
      (%poke-watcher))
    armed))

(defun unwatch-descriptor (fd)
  "Forget FD, which is to be closed."
  (when (sb-thread:with-mutex (*watch-lock*)
          (remhash fd *watched*))
    (%poke-watcher)))

(defun descriptor-armed-p (fd)
  "True when FD is armed: watched, or waiting out its delay."
  (sb-thread:with-mutex (*watch-lock*)
    (let ((w (gethash fd *watched*)))
      (and w (watched-armed w)))))

(defun %watcher-snapshot (now)
  "The armed descriptors to watch at NOW, and the milliseconds until the
   delay of the next of the rest runs out, or -1 when none waits one."
  (let ((fds '())
        (soonest nil))
    (maphash (lambda (fd w)
               (when (watched-armed w)
                 (if (<= (watched-not-before w) now)
                     (push fd fds)
                     (setf soonest (min (or soonest most-positive-fixnum)
                                        (watched-not-before w))))))
             *watched*)
    (values fds (if soonest (max 1 (ceiling (- soonest now) 1000000)) -1))))

(defun %fired (fds)
  "Disarm each of FDS, which were found readable, as fired."
  (sb-thread:with-mutex (*watch-lock*)
    (dolist (fd fds)
      (let ((w (gethash fd *watched*)))
        (when (and w (watched-armed w))
          (setf (watched-armed w) nil
                (watched-fired w) t))))))

(defun %watch (wake)
  "The watcher's thread: poll the armed descriptors and the pipe until asked
   to stop, calling WAKE when any armed descriptor is readable."
  (let ((pipe-in (car *watcher-pipe*)))
    (loop
      (multiple-value-bind (fds timeout)
          (sb-thread:with-mutex (*watch-lock*)
            (%watcher-snapshot (lexter/frame-stats:now-ns)))
        (let ((n (1+ (length fds))))
          (cffi:with-foreign-object (pfds '(:struct watcher-pollfd) n)
            (loop :for descriptor :in (cons pipe-in fds)
                  :for i :from 0
                  :do (cffi:with-foreign-slots ((fd events revents)
                                                (cffi:mem-aptr pfds '(:struct watcher-pollfd) i)
                                                (:struct watcher-pollfd))
                        (setf fd descriptor events +watcher-pollin+ revents 0)))
            (let ((result (%watcher-poll pfds n timeout)))
              (when *watcher-stop*
                (return))
              (when (plusp result)
                (flet ((revents (i)
                         (cffi:foreign-slot-value (cffi:mem-aptr pfds '(:struct watcher-pollfd) i)
                                                  '(:struct watcher-pollfd) 'revents)))
                  (unless (zerop (revents 0))
                    (%drain-watcher-pipe pipe-in))
                  (let ((fired (loop :for fd :in fds
                                     :for i :from 1
                                     :unless (zerop (revents i)) :collect fd)))
                    (when fired
                      (%fired fired)
                      (handler-case (funcall wake)
                        (error () nil)))))))))))))

(defun start-descriptor-watcher (wake)
  "Start the watcher, which calls WAKE, a function of no arguments, from its
   own thread whenever an armed descriptor is readable; or, when a dispatcher
   has already started it, count one more."
  (sb-thread:with-mutex (*watch-lock*)
    (when (= 1 (incf *watcher-users*))
      (unless *watcher-pipe*
        (setf *watcher-pipe* (%make-watcher-pipe)))
      (setf *watcher-stop* nil
            *watcher-thread* (sb-thread:make-thread #'%watch
                                                    :name "lexter descriptor watcher"
                                                    :arguments (list wake)))))
  t)

(defun stop-descriptor-watcher ()
  "Count one dispatcher fewer, and stop the watcher, waiting for its thread
   to end, when none is left. Armed descriptors stay armed."
  (let ((thread nil))
    (sb-thread:with-mutex (*watch-lock*)
      (when (and (plusp *watcher-users*) (zerop (decf *watcher-users*)))
        (setf thread *watcher-thread*
              *watcher-stop* t)))
    (when thread
      (%poke-watcher)
      (sb-thread:join-thread thread :default nil)
      (setf *watcher-thread* nil)))
  t)

(defmacro with-descriptor-watcher ((wake) &body body)
  "Run BODY with the watcher started, calling WAKE."
  `(progn
     (start-descriptor-watcher ,wake)
     (unwind-protect (progn ,@body)
       (stop-descriptor-watcher))))

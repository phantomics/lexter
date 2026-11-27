;;;; tools/bench-frames.lisp — Measure where the time of a frame goes, for the
;;;; frame-costs evaluation (LEXTER-0034, LEXTER-DRAFT-frame-costs-log).
;;;;
;;;; Run from the repository's root, on a display, with the compositor's
;;;; window free to take the screen's work area:
;;;;
;;;;   sbcl --non-interactive --load tools/bench-frames.lisp [OPTIONS]
;;;;
;;;; and on the pinned llvmpipe, under a virtual X server as large as the large
;;;; size:
;;;;
;;;;   xvfb-run -a -s "-screen 0 1920x1200x24" \
;;;;     sbcl --non-interactive --load tools/bench-frames.lisp [OPTIONS]
;;;;
;;;; With no options it prints its usage. Each run opens a visible terminal
;;;; window of a size of the Shared Scenario, its title bar removed and placed
;;;; at the corner of the screen's work area, runs a workload, and prints, for
;;;; each stage of a tick (LEXTER/FRAME-STATS:*STAGES*), the mean, median,
;;;; 95th percentile, and maximum over the frames drawn, in milliseconds; the
;;;; GPU's times for the grid's pass, the overlay pass, and the offscreen
;;;; target's blit; the frames drawn per second beside the display's refresh
;;;; rate; the bytes of output a second; the rows uploaded and the rows
;;;; partial redraw would have redrawn; the process's CPU time and voluntary
;;;; context switches a second, for idle costs; and, for the typing and
;;;; full-screen workloads, the time from each write to the end of the swap
;;;; that showed it. With --out FILE each run's measurements are appended to
;;;; FILE as a plist, for the Log's tables.
;;;;
;;;; The workloads (LEXTER-0034, The Shared Scenario):
;;;;
;;;;   w1  A shell prompt and its cursor, for 30 seconds, from a real PTY.
;;;;   w2  As w1, with five rows of blinking text, written by the tool.
;;;;   w3  1000 characters typed, one for each frame: each is written when
;;;;       the last has been drawn.
;;;;   w4  cat of a generated file of 20 MB of plain text.
;;;;   w5  cat of a generated file of 20 MB with SGR colours in most words.
;;;;   w6  Full screens drawn by cursor addressing, one for each frame.
;;;;
;;;; The tool writes w2, w3, and w6 to a named pipe that cat reads in the
;;;; terminal, so that they reach Lexter through the PTY
;;;; (LEXTER-DRAFT-frame-costs-log-D3). The generated files and streams come
;;;; from a fixed seed, by a generator of the tool's own, so that every run
;;;; and every machine sees the same bytes; the files are kept in
;;;; tools/bench-cache/.
;;;;
;;;; Three modes measure what a run does not (LEXTER-0034, Instruments):
;;;;
;;;;   --mode area        The grid drawn with a scissor rectangle of k rows,
;;;;                      for several k, by the GPU's timer and by the wall
;;;;                      clock to glFinish; and the offscreen target's blit.
;;;;   --mode scrolls     w4's and w5's text fed through the pipe one chunk
;;;;                      for each frame, a line, a screen, or a number of
;;;;                      bytes, with each frame's rows compared with the
;;;;                      last frame's moved up, for the rows that scrolling
;;;;                      by copying pixels would still draw. Cat of a file
;;;;                      is parsed whole in one tick, which draws no frame
;;;;                      while the text scrolls, so the tool paces it.
;;;;   --mode buffer-age  w3 with the back buffer's age queried after each
;;;;                      swap, through GLX_EXT_buffer_age, when it is offered.
;;;;
;;;; and --matrix runs every run, and every mode, of the trimmed Shared
;;;; Scenario for the driver and desktop at hand
;;;; (LEXTER-DRAFT-frame-costs-log-D2).

(ql:quickload '(:lexter/panes :sb-posix) :silent t)

(defpackage #:lexter/bench-frames
  (:use #:cl)
  (:local-nicknames (#:fs #:lexter/frame-stats)
                    (#:panes #:lexter/panes)
                    (#:term #:lexter/unix-term)
                    (#:gui #:lexter/gui))
  (:export #:run-workload
           #:run-area
           #:run-scrolls
           #:run-buffer-age
           #:run-matrix
           #:main))

(in-package #:lexter/bench-frames)

;;; --------------------------------------------------------------------------
;;; The Shared Scenario
;;; --------------------------------------------------------------------------

(defparameter *font-path* "../unifont-17.0.04.pcf.gz"
  "The font of every run: Unifont, of 8 by 16 cells.")

(defparameter *sizes*
  '((:small 80 24 1) (:medium 200 60 1) (:large 240 75 1) (:large-2x 120 37 2))
  "Each size: its name, columns, rows, and pixel scale. The large size is
   the steward's screen, 1920 by 1200 (LEXTER-DRAFT-frame-costs-log-D1).")

(defparameter *workloads* '(:w1 :w2 :w3 :w4 :w5 :w6))

(defparameter *seed* 34
  "The seed of every generated file and stream.")

(defparameter *idle-seconds* 30
  "How long the idle workloads, w1 and w2, run.")

(defparameter *stream-bytes* 20000000
  "The size of the files w4 and w5 cat.")

(defparameter *typed-characters* 1000
  "The characters w3 types.")

(defparameter *screens* 500
  "The full screens w6 draws.")

(defparameter *default-limit* 120
  "The seconds after which a run stops, whatever its workload has left
   (LEXTER-DRAFT-frame-costs-log-D2).")

(defparameter *cache-directory*
  (merge-pathnames "tools/bench-cache/" (uiop:getcwd))
  "Where the generated files, the pipe, and the marker files are kept.")

(defun size-spec (size)
  (or (assoc size *sizes*) (error "No size ~s; the sizes are ~{~(~a~)~^, ~}."
                                  size (mapcar #'first *sizes*))))

;;; --------------------------------------------------------------------------
;;; Generated bytes
;;; --------------------------------------------------------------------------

(defstruct (rng (:constructor make-rng (&optional (state *seed*))))
  "A 64-bit linear congruential generator, the same on every machine."
  (state 0 :type (unsigned-byte 64)))

(defun next-random (rng n)
  "A random integer below N from RNG."
  (setf (rng-state rng)
        (ldb (byte 64 0) (+ (* (rng-state rng) 6364136223846793005) 1442695040888963407)))
  (mod (ash (rng-state rng) -33) n))

(defun random-word (rng)
  "A word of one to ten lower-case letters."
  (let ((word (make-string (1+ (next-random rng 10)))))
    (dotimes (i (length word) word)
      (setf (char word i) (code-char (+ 97 (next-random rng 26)))))))

(defparameter *word-colours*
  '("31" "32" "33" "34" "35" "36" "01;31" "01;32" "01;34" "01;36" "1;33" "90")
  "The SGR parameters of coloured words, as compiler output and ls --color
   colour them.")

(defun esc (stream &rest parts)
  "Write ESC [ and PARTS to STREAM."
  (format stream "~c[~{~a~}" #\Esc parts))

(defun write-stream-line (rng out colour)
  "Write a line of words to OUT, up to 110 columns, each word with SGR
   colours four times in five when COLOUR, and a line feed."
  (let ((target (next-random rng 111)) (column 0))
    (loop :while (< column target)
          :do (let ((word (random-word rng)))
                (when (plusp column) (write-char #\Space out) (incf column))
                (if (and colour (< (next-random rng 5) 4))
                    (progn (esc out (nth (next-random rng (length *word-colours*)) *word-colours*) "m")
                           (write-string word out)
                           (esc out "0m"))
                    (write-string word out))
                (incf column (length word))))
    (write-char #\Newline out)))

(defun stream-file (workload)
  "The file WORKLOAD, :W4 or :W5, cats: generated once, from the seed, and
   kept in the cache."
  (let ((path (merge-pathnames (format nil "~(~a~)-~d-~d.txt" workload *seed* *stream-bytes*)
                               *cache-directory*)))
    (unless (probe-file path)
      (ensure-directories-exist path)
      (format t "~&Generating ~a ...~%" (file-namestring path))
      (let ((rng (make-rng)) (colour (eq workload :w5)))
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :external-format :latin-1)
          (loop :while (< (file-position out) *stream-bytes*)
                :do (write-stream-line rng out colour)))))
    path))

(defun octets (string)
  (sb-ext:string-to-octets string :external-format :utf-8))

(defun blinking-text ()
  "W2's bytes: five rows of blinking words."
  (let ((rng (make-rng)))
    (octets (with-output-to-string (out)
              (esc out "5m")
              (dotimes (row 5)
                (dotimes (i 8) (format out "~a " (random-word rng)))
                (format out "~c~c" #\Return #\Newline))
              (esc out "0m")))))

(defun typed-characters ()
  "W3's items: one byte for each character typed, words and spaces."
  (let ((rng (make-rng)) (items '()))
    (loop :while (< (length items) *typed-characters*)
          :do (loop :for char :across (random-word rng)
                    :do (push (octets (string char)) items))
              (push (octets " ") items))
    (coerce (subseq (nreverse items) 0 *typed-characters*) 'vector)))

(defun full-screens (cols rows)
  "W6's items: *SCREENS* screens of COLS by ROWS, each drawn row by row by
   cursor addressing, every row filled with words in colours on colours, as a
   full-screen program redraws."
  (let ((rng (make-rng)))
    (coerce
     (loop :repeat *screens*
           :collect
           (octets
            (with-output-to-string (out)
              (esc out "H")
              (dotimes (row rows)
                (esc out (1+ row) ";1H")
                (let ((column 0))
                  (loop :while (< column cols)
                        :do (let* ((word (random-word rng))
                                   (text (subseq (concatenate 'string word " ")
                                                 0 (min (1+ (length word)) (- cols column)))))
                              (esc out (+ 30 (next-random rng 8)) ";" (+ 40 (next-random rng 8)) "m")
                              (write-string text out)
                              (incf column (length text)))))
                (esc out "0m")))))
     'vector)))

;;; --------------------------------------------------------------------------
;;; The pipe
;;; --------------------------------------------------------------------------

(defun make-pipe ()
  "Make a named pipe in the cache, and open it for reading and writing, not
   blocking, so that opening waits for no reader and writing for no room.
   Returns its path and descriptor."
  (let ((path (merge-pathnames (format nil "pipe-~d" (sb-posix:getpid)) *cache-directory*)))
    (ensure-directories-exist path)
    (when (probe-file path) (delete-file path))
    (sb-posix:mkfifo (namestring path) #o600)
    (values path (sb-posix:open (namestring path)
                                (logior sb-posix:o-rdwr sb-posix:o-nonblock)))))

(defun write-some (fd bytes start)
  "Write what the pipe FD takes of BYTES from START; returns the new start."
  (sb-sys:with-pinned-objects (bytes)
    (handler-case
        (+ start (sb-posix:write fd (sb-sys:sap+ (sb-sys:vector-sap bytes) start)
                                 (- (length bytes) start)))
      (sb-posix:syscall-error (e)
        (if (= (sb-posix:syscall-errno e) sb-posix:eagain)
            start
            (error e))))))

;;; --------------------------------------------------------------------------
;;; The window
;;; --------------------------------------------------------------------------

(defun tick-for (term seconds &key until)
  "Poll events and tick TERM for SECONDS, or until UNTIL returns true."
  (let ((end (+ (fs:now-ns) (round (* seconds 1d9)))))
    (loop :while (< (fs:now-ns) end)
          :until (and until (funcall until))
          :do (glfw:poll-events)
              (gui:gui-tick term)
              (sleep 0.001))))

(defun work-area-origin ()
  "The corner of the primary monitor's work area."
  (let ((area (multiple-value-list (glfw:get-monitor-work-area (glfw:get-primary-monitor)))))
    (when (listp (first area)) (setf area (first area)))
    (values (or (first area) 0) (or (second area) 0))))

(defun place-window (term cols rows scale)
  "Remove the title bar of TERM's window, place it at the corner of the work
   area, and size it to COLS by ROWS cells at SCALE, and check that the
   compositor has that size. A window manager may make a window that almost
   fills the screen fill it, as xfwm4 makes 1920 by 1184 pixels 1920 by
   1200, so the window may be larger than its cells, by less than a cell; the
   run records the window it had. A resize scheduled while another is pending
   is lost by the compositor's framebuffer callback, which compares with the
   size it has rather than the size pending; such a size is scheduled again."
  (let* ((comp (term:unix-terminal-compositor term))
         (window (panes:compositor-window comp))
         (width (* cols (panes:compositor-cell-w comp) scale))
         (height (* rows (panes:compositor-cell-h comp) scale)))
    (flet ((fits-p ()
             (destructuring-bind (w h) (glfw:get-framebuffer-size window)
               (and (= cols (floor w (* (panes:compositor-cell-w comp) scale)))
                    (= rows (floor h (* (panes:compositor-cell-h comp) scale))))))
           (placed-p ()
             (and (= cols (panes:compositor-cols comp))
                  (= rows (panes:compositor-rows comp)))))
      (tick-for term 0.3)
      (cffi:foreign-funcall "glfwSetWindowAttrib" :pointer window :int #x00020005 :int 0 :void)
      (multiple-value-bind (x y) (work-area-origin)
        (glfw:set-window-position x y window))
      (glfw:set-window-size width height window)
      (tick-for term 2 :until (lambda () (and (fits-p) (placed-p))))
      (when (and (fits-p) (not (placed-p)))
        (lexter/panes::schedule-compositor-resize comp cols rows)
        (tick-for term 1 :until #'placed-p))
      (unless (and (fits-p) (placed-p))
        (error "The window is ~{~d by ~d~} pixels and ~d by ~d cells, not ~d by ~d and ~d by ~d."
               (glfw:get-framebuffer-size window)
               (panes:compositor-cols comp) (panes:compositor-rows comp)
               width height cols rows)))))

(defun set-swap-interval (term swap)
  "Set the swap interval of TERM's window to SWAP, 0 or 1, or leave it to
   the driver for :DRIVER."
  (unless (eq swap :driver)
    (glfw:make-context-current (term:unix-terminal-window term))
    (glfw:swap-interval swap)))

;;; --------------------------------------------------------------------------
;;; What each run records of its setting
;;; --------------------------------------------------------------------------

(defun command-output (program &rest args)
  (ignore-errors
   (string-trim '(#\Space #\Newline)
                (uiop:run-program (cons program args) :output :string
                                                      :error-output nil :ignore-error-status t))))

(defun revision ()
  "The commit checked out, marked when the work tree has changes."
  (let ((commit (command-output "git" "rev-parse" "--short" "HEAD"))
        (changes (command-output "git" "status" "--porcelain" "--untracked-files=no")))
    (format nil "~a~:[~;+changes~]" commit (plusp (length changes)))))

(defun desktop-compositor ()
  "Whether the desktop's compositor is on: :NONE when no window manager runs,
   as under a virtual X server, else what xfwm4's setting says, or :UNKNOWN."
  (let ((check (command-output "xprop" "-root" "_NET_SUPPORTING_WM_CHECK")))
    (cond ((or (null check) (search "not found" check) (search "no such" check)) :none)
          (t (let ((setting (command-output "xfconf-query" "-c" "xfwm4" "-p"
                                            "/general/use_compositing")))
               (cond ((equal setting "true") :on)
                     ((equal setting "false") :off)
                     (t :unknown)))))))

(defun refresh-rate ()
  (getf (glfw:get-video-mode (glfw:get-primary-monitor)) '%cl-glfw3::refresh-rate))

(defun rusage ()
  "The process's CPU seconds and voluntary context switches so far."
  (multiple-value-bind (ok utime stime maxrss ixrss idrss isrss minflt majflt nswap
                        inblock oublock msgsnd msgrcv nsignals nvcsw)
      (sb-unix:unix-getrusage sb-unix:rusage_self)
    (declare (ignore ok maxrss ixrss idrss isrss minflt majflt nswap inblock oublock
                     msgsnd msgrcv nsignals))
    (values (/ (+ utime stime) 1d6) nvcsw)))

(defun setting (term size swap desktop)
  "A plist of the setting of a run of TERM."
  (destructuring-bind (name cols rows scale) (size-spec size)
    (declare (ignore name))
    (list :size size :cols cols :rows rows :scale scale
          :window (glfw:get-framebuffer-size (term:unix-terminal-window term))
          :swap swap :desktop-compositor desktop
          :renderer (gl:get-string :renderer) :gl-version (gl:get-string :version)
          :refresh (refresh-rate) :revision (revision)
          :date (multiple-value-bind (s m h d mo y) (get-decoded-time)
                  (format nil "~d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d" y mo d h m s)))))

;;; --------------------------------------------------------------------------
;;; The feeder
;;; --------------------------------------------------------------------------
;;;
;;; The feeder is ticked by the dispatcher before the terminal, in each turn
;;; of RUN-GUI-LOOP, so that the terminal is measured in the loop it runs in.
;;; It writes the workload's bytes to the pipe, and stops the loop when the
;;; workload is done or the run's time is up.

(defclass feeder ()
  ((stats :initarg :stats :reader feeder-stats)
   (stop :initarg :stop :reader feeder-stop)
   (kind :initarg :kind :reader feeder-kind
         :documentation ":IDLE, :ITEMS, or :STREAM.")
   (fd :initarg :fd :initform nil)
   (items :initarg :items :initform #())
   (index :initform 0 :reader feeder-index)
   (pending :initform nil)
   (written :initform 0)
   (target :initform 0)
   (frames-at-write :initform 0)
   (write-times :initform '() :reader feeder-write-times
                :documentation "Each item's write, in nanoseconds after the
                 statistics' origin, the latest first.")
   (done-file :initarg :done-file :initform nil)
   (quiet-bytes :initform -1)
   (quiet-since :initform 0)
   (start :initform (fs:now-ns))
   (idle-ns :initarg :idle-ns :initform 0)
   (deadline :initarg :deadline)
   (limited :initform nil :reader feeder-limited)))

(defun %stop (feeder)
  (setf (car (feeder-stop feeder)) nil))

(defun %since-origin (stats)
  (- (fs:now-ns) (fs:frame-stats-origin stats)))

(defun %start-item (feeder)
  (with-slots (stats items index pending written target frames-at-write write-times) feeder
    ;; The PTY's ONLCR gives each line feed a carriage return before it
    (setf pending (aref items index)
          written 0
          target (+ (fs:frame-stats-byte-totals stats) (length pending) (count 10 pending))
          frames-at-write (fs:frame-stats-frames stats))
    (push (%since-origin stats) write-times)))

(defmethod gui:gui-tick ((feeder feeder))
  (with-slots (stats kind fd items index pending written target frames-at-write
               done-file quiet-bytes quiet-since start idle-ns deadline limited)
      feeder
    (let ((now (fs:now-ns)))
      (when (>= now deadline)
        (setf limited t)
        (%stop feeder))
      (ecase kind
        (:idle
         (when (and pending (< written (length pending)))
           (setf written (write-some fd pending written)))
         (when (>= (- now start) idle-ns)
           (%stop feeder)))
        (:items
         (cond ((>= index (length items)) (%stop feeder))
               ((null pending) (%start-item feeder))
               ((< written (length pending))
                (setf written (write-some fd pending written)))
               ((and (>= (fs:frame-stats-byte-totals stats) target)
                     (> (fs:frame-stats-frames stats) frames-at-write))
                ;; Shown: the next, or the end
                (incf index)
                (setf pending nil)
                (if (< index (length items))
                    (%start-item feeder)
                    (%stop feeder)))))
        (:stream
         (when (and pending (< written (length pending)))
           (setf written (write-some fd pending written)))
         (let ((bytes (fs:frame-stats-byte-totals stats)))
           (unless (= bytes quiet-bytes)
             (setf quiet-bytes bytes quiet-since now))
           (when (and (probe-file done-file)
                      (> (- now quiet-since) 300000000))
             (%stop feeder))))))
    t))

(defmethod gui:gui-destroy ((feeder feeder))
  feeder)

;;; --------------------------------------------------------------------------
;;; Printing
;;; --------------------------------------------------------------------------

(defun append-result (result out)
  (with-open-file (stream out :direction :output :if-exists :append :if-does-not-exist :create)
    (with-standard-io-syntax
      (let ((*print-pretty* t) (*print-right-margin* 100) (*print-readably* nil))
        (prin1 result stream)
        (terpri stream)))))

(defun %ms (x) (if (realp x) (format nil "~,3f" x) "-"))

(defun %row (stream label summary)
  (format stream "~&  ~(~14a~) ~8@a ~8@a ~8@a ~8@a~%" label
          (%ms (getf summary :mean)) (%ms (getf summary :median))
          (%ms (getf summary :p95)) (%ms (getf summary :max))))

(defun %fmt (x) (if (floatp x) (format nil "~,2f" x) x))

(defun print-run (result)
  (let ((s *standard-output*))
    (format s "~&~%=== ~(~a~) at ~(~a~) (~d by ~d cells, scale ~d, ~{~d by ~d~} pixels), swap ~(~a~), ~
               desktop compositor ~(~a~)~%"
            (getf result :workload) (getf result :size) (getf result :cols) (getf result :rows)
            (getf result :scale) (getf result :window) (getf result :swap)
            (getf result :desktop-compositor))
    (format s "~&  ~a; ~a; revision ~a~%" (getf result :renderer) (getf result :gl-version)
            (getf result :revision))
    (format s "~&  ~,1f s~:[~; (stopped at its limit)~], ~d ticks, ~d frames (~a a second; refresh ~d Hz), ~
               ~d bytes (~a MB/s), ~d items~%"
            (getf result :seconds) (getf result :limited) (getf result :ticks) (getf result :frames)
            (%fmt (getf result :frames-per-second)) (getf result :refresh)
            (getf result :bytes) (%fmt (getf result :mb-per-second)) (getf result :items))
    (format s "~&  CPU ~,2f s (~,1f%), ~a ticks and ~a voluntary switches a second~%"
            (getf result :cpu-seconds) (* 100 (getf result :cpu-share))
            (%fmt (getf result :ticks-per-second)) (%fmt (getf result :switches-per-second)))
    (format s "~&  Frames drawn, ms  ~8@a ~8@a ~8@a ~8@a~%" "mean" "median" "p95" "max")
    (loop :for (stage . summary) :in (getf result :stages) :do (%row s stage summary))
    (%row s "frame" (getf result :frame))
    (%row s "any tick" (getf result :tick))
    (loop :for (key . summary) :in (getf result :gpu) :do (%row s key summary))
    (when (getf result :latency) (%row s "latency" (getf result :latency)))
    (format s "~&  Rows: ~d; uploaded ~a, predicted ~a (mean); bytes per tick with output ~a (median)~%"
            (getf (getf result :grid-rows) :max) (%fmt (getf (getf result :uploaded) :mean))
            (%fmt (getf (getf result :predicted) :mean))
            (%fmt (getf (getf result :bytes-per-tick) :median)))
    (unless (getf result :complete)
      (format s "~&  The ring did not hold every tick; summaries are of the last ~d.~%"
              (getf (getf result :tick) :count)))
    (finish-output s)))

;;; --------------------------------------------------------------------------
;;; A run
;;; --------------------------------------------------------------------------

(defmacro with-masked-traps (&body body)
  "Run BODY with the floating-point traps llvmpipe trips masked, as the test
   rig masks them."
  `(sb-int:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
     ,@body))

(defun %terminal-for (workload cols rows scale pipe done-file)
  "The terminal of a run of WORKLOAD, not initialized: a shell for w1, cat
   of the pipe for the tool's workloads, and for w4 and w5 a shell that waits
   for a line on the pipe, so that the file is not read before the
   statistics are on, then cats the file, marks its end by DONE-FILE, and
   sleeps."
  (multiple-value-bind (command args)
      (ecase workload
        (:w1 (values "/bin/sh" '("-i")))
        ((:w2 :w3 :w6) (values "cat" (list (namestring pipe))))
        ((:w4 :w5) (values "/bin/sh"
                           (list "-c" "read go < \"$2\"; cat \"$0\"; : > \"$1\"; exec sleep 1000000"
                                 (namestring (stream-file workload)) (namestring done-file)
                                 (namestring pipe)))))
    (term:make-terminal command :args args :font-path *font-path*
                                :cols cols :rows rows :pixel-scale scale
                                :title (format nil "lexter bench ~(~a~)" workload))))

(defun %prepare-feeder (workload cols rows stats stop fd done-file limit)
  (let ((deadline (+ (fs:now-ns) (round (* limit 1d9)))))
    (ecase workload
      (:w1 (make-instance 'feeder :kind :idle :stats stats :stop stop :fd fd
                                  :idle-ns (* *idle-seconds* 1000000000) :deadline deadline))
      (:w2 (let ((feeder (make-instance 'feeder :kind :idle :stats stats :stop stop :fd fd
                                                :idle-ns (* *idle-seconds* 1000000000)
                                                :deadline deadline)))
             (setf (slot-value feeder 'pending) (blinking-text))
             feeder))
      ((:w3 :w6) (make-instance 'feeder :kind :items :stats stats :stop stop :fd fd
                                        :items (if (eq workload :w3)
                                                   (typed-characters)
                                                   (full-screens cols rows))
                                        :deadline deadline))
      ((:w4 :w5) (let ((feeder (make-instance 'feeder :kind :stream :stats stats :stop stop
                                                      :fd fd :done-file done-file
                                                      :deadline deadline)))
                   ;; The line the shell waits for
                   (setf (slot-value feeder 'pending) (octets (string #\Newline)))
                   feeder)))))

(defvar *done-file* nil "The marker file of the run in progress.")

(defun %release (comp)
  "Drop what COMP, destroyed, holds. GUI-INITIALIZE defines the window's GLFW
   callbacks as closures over the compositor, and SBCL keeps every alien
   callback it has made, so a compositor is never collected; emptied, it
   keeps no atlas, grid, or panes from one run into the next."
  (setf (lexter/panes::compositor-workspaces comp) '()
        (panes:compositor-atlas comp) nil
        (panes:compositor-display comp) nil
        (panes:compositor-renderer comp) nil
        (lexter/panes::compositor-palette-cache comp) nil
        (lexter/panes::compositor-frame-stats comp) nil
        (lexter/panes::compositor-focus-holder comp) nil
        (lexter/panes::compositor-mouse-capture-pane comp) nil
        (lexter/panes::compositor-layout-fn comp) nil)
  (clrhash (lexter/panes::compositor-cursor-activity comp))
  (clrhash (lexter/panes::compositor-cursor-places comp)))

(defun %collect-garbage ()
  "A full collection, so that every run starts with the garbage of the runs
   before it collected."
  (sb-ext:gc :full t))

(defmacro with-run ((term comp workload size &key (swap :driver) pipe-fd) &body body)
  "Run BODY with TERM bound to an initialized terminal for WORKLOAD at SIZE,
   placed, its swap interval SWAP, and COMP to its compositor; PIPE-FD to the
   pipe's descriptor; and release them afterwards."
  (let ((name (gensym)) (cols (gensym)) (rows (gensym)) (scale (gensym)) (pipe (gensym))
        (done (gensym)))
    `(destructuring-bind (,name ,cols ,rows ,scale) (size-spec ,size)
       (declare (ignore ,name))
       (multiple-value-bind (,pipe ,pipe-fd) (make-pipe)
         (let* ((,done (merge-pathnames (format nil "done-~d" (sb-posix:getpid)) *cache-directory*))
                (,term (progn (when (probe-file ,done) (delete-file ,done))
                              (%terminal-for ,workload ,cols ,rows ,scale ,pipe ,done)))
                (,comp (term:unix-terminal-compositor ,term)))
           (declare (ignorable ,comp))
           (unwind-protect
                (progn
                  (gui:gui-initialize ,term)
                  (place-window ,term ,cols ,rows ,scale)
                  (set-swap-interval ,term ,swap)
                  ;; The shell's prompt, or cat's start
                  (tick-for ,term 1)
                  (let ((*done-file* ,done))
                    ,@body))
             (gui:gui-destroy ,term)
             (%release ,comp)
             (sb-posix:close ,pipe-fd)
             (ignore-errors (delete-file ,pipe))
             (ignore-errors (delete-file ,done))))))))

(defun ms (ns)
  "NS nanoseconds as milliseconds, to the microsecond."
  (and ns (/ (round ns 1000) 1000d0)))

(defun ms-summary (values)
  (let ((summary (fs:summarize values)))
    (loop :for (key value) :on summary :by #'cddr
          :nconc (list key (if (eq key :count) value (ms value))))))

(defun latencies (stats write-times)
  "For each write, in nanoseconds after the statistics' origin, the time to
   the end of the first tick after it that processed output and drew a
   frame."
  (let ((ticks (fs:held-ticks stats))
        (writes (sort (copy-list write-times) #'<))
        (result '())
        (index 0))
    (dolist (write writes (nreverse result))
      (loop :while (< index ticks)
            :do (let ((start (fs:tick-value stats :start index)))
                  (when (and (>= start write)
                             (plusp (fs:tick-value stats :bytes index))
                             (= 1 (fs:tick-value stats :drawn index)))
                    (push (- (+ start (fs:tick-value stats :total index)) write) result)
                    (incf index)
                    (return))
                  (incf index))))))

(defun report (stats seconds cpu switches feeder)
  "A plist of what STATS measured over SECONDS of a run, with CPU seconds
   and SWITCHES."
  (let* ((frames (fs:frame-stats-frames stats))
         (bytes (fs:frame-stats-byte-totals stats))
         (ticks (fs:frame-stats-ticks stats)))
    (append
     (list :seconds seconds :limited (feeder-limited feeder)
           :complete (= ticks (fs:held-ticks stats))
           :ticks ticks :frames frames :bytes bytes
           :ticks-per-second (/ ticks seconds) :frames-per-second (/ frames seconds)
           :mb-per-second (/ bytes seconds 1d6)
           :cpu-seconds cpu :cpu-share (/ cpu seconds)
           :switches-per-second (/ switches seconds)
           :stages (loop :for stage :in fs:*stages*
                         :collect (cons stage (ms-summary (fs:samples stats stage :drawn-only t))))
           :frame (ms-summary (fs:samples stats :total :drawn-only t))
           :tick (ms-summary (fs:samples stats :total))
           :stage-means (loop :for stage :in (cons :total fs:*stages*)
                              :collect (cons stage (ms (/ (fs:stage-total stats stage)
                                                          (max 1 ticks)))))
           :gpu (loop :for key :in '(:gpu-grid :gpu-overlays :gpu-blit)
                      :collect (cons key (ms-summary (fs:samples stats key :drawn-only t))))
           :bytes-per-tick (fs:summarize (remove 0 (fs:samples stats :bytes)))
           :grid-rows (fs:summarize (fs:samples stats :rows :drawn-only t))
           :uploaded (fs:summarize (fs:samples stats :uploaded :drawn-only t))
           :predicted (fs:summarize (fs:samples stats :predicted :drawn-only t))
           :items (feeder-index feeder))
     (when (eq (feeder-kind feeder) :items)
       (list :latency (ms-summary (latencies stats (feeder-write-times feeder))))))))

(defun run-workload (workload size &key (swap :driver) (limit *default-limit*) desktop out)
  "Run WORKLOAD at SIZE, its swap interval SWAP, stopping after LIMIT seconds
   at most; print what it measured, append it to the file OUT when given,
   and return it as a plist."
  (with-masked-traps
    (with-run (term comp workload size :swap swap :pipe-fd fd)
      (let* ((stop (list t))
             (capacity (max 4096 (* 1200 (ceiling limit))))
             (stats (panes:enable-frame-stats comp :capacity capacity :gpu-timers t))
             (feeder (%prepare-feeder workload (panes:compositor-cols comp)
                                      (panes:compositor-rows comp)
                                      stats stop fd *done-file* limit))
             (setting (setting term size swap (or desktop (desktop-compositor)))))
        (%collect-garbage)
        (fs:reset-frame-stats stats)
        (multiple-value-bind (cpu0 switches0) (rusage)
          (let ((start (fs:now-ns)))
            (gui:run-gui-loop (list feeder term) :stop-flag stop)
            (multiple-value-bind (cpu1 switches1) (rusage)
              (let ((result (append (list :workload workload) setting
                                    (report stats (/ (- (fs:now-ns) start) 1d9)
                                            (- cpu1 cpu0) (- switches1 switches0) feeder))))
                (panes:disable-frame-stats comp)
                (print-run result)
                (when out (append-result result out))
                result))))))))

;;; --------------------------------------------------------------------------
;;; The area mode
;;; --------------------------------------------------------------------------

(defun %feed-screen (term fd bytes)
  "Write BYTES to the pipe FD and tick TERM until they are processed."
  (let ((target (+ (panes:pane-bytes-processed (term:unix-terminal-pane term)) (length bytes)))
        (written 0))
    (tick-for term 10 :until (lambda ()
                               (when (< written (length bytes))
                                 (setf written (write-some fd bytes written)))
                               (>= (panes:pane-bytes-processed (term:unix-terminal-pane term))
                                   target)))
    (tick-for term 0.2)))

(defun %timed-frames (comp n &key rows present)
  "Draw N frames of COMP's grid, through a scissor rectangle of its top ROWS
   rows when given, each finished and swapped, within ticks of COMP's
   statistics; with PRESENT, the offscreen target is blitted to the window
   in each. Returns the wall-clock nanoseconds of each frame's drawing,
   blit, and glFinish."
  (let* ((stats (panes:compositor-frame-stats comp))
         (renderer (panes:compositor-renderer comp))
         (window (panes:compositor-window comp))
         (height (second (glfw:get-framebuffer-size window)))
         (width (first (glfw:get-framebuffer-size window)))
         (row-height (* (panes:compositor-cell-h comp) (panes:compositor-pixel-scale comp)))
         (walls '()))
    (glfw:make-context-current window)
    (dotimes (i n (nreverse walls))
      (fs:begin-tick stats)
      (when rows
        (gl:enable :scissor-test)
        (gl:scissor 0 (- height (* rows row-height)) width (* rows row-height)))
      (let ((start (fs:now-ns)))
        (lexter/renderer:render-frame renderer (panes:compositor-display comp)
                                      (panes:compositor-swatch-store comp)
                                      :overlays (panes:compositor-overlays comp) :stats stats)
        (when present (lexter/renderer:present-offscreen renderer))
        (gl:finish)
        (push (- (fs:now-ns) start) walls))
      (gl:disable :scissor-test)
      (fs:end-tick stats :drawn t)
      (glfw:swap-buffers window)
      (glfw:poll-events))))

(defun print-area (result)
  (format t "~&~%=== area at ~(~a~) (~{~d by ~d~} pixels): ~a~%" (getf result :size)
          (getf result :window) (getf result :renderer))
  (format t "~&  rows   GPU grid median   wall median (to glFinish)~%")
  (loop :for (k . m) :in (getf result :area)
        :do (format t "~&  ~4d   ~15@a   ~a~%" k (%ms (getf (getf m :gpu-grid) :median))
                    (%ms (getf (getf m :wall) :median))))
  (let ((target (getf result :offscreen)) (blit (getf result :offscreen-blit)))
    (format t "~&  offscreen, no blit: GPU grid ~a, wall ~a~%"
            (%ms (getf (getf target :gpu-grid) :median)) (%ms (getf (getf target :wall) :median)))
    (format t "~&  offscreen and blit: GPU blit ~a, wall ~a~%"
            (%ms (getf (getf blit :gpu-blit) :median)) (%ms (getf (getf blit :wall) :median))))
  (finish-output))

(defun run-area (size &key (frames 200) desktop out)
  "Measure, at SIZE, the time of the grid's pass drawn through a scissor
   rectangle of k rows for several k, and the offscreen target's blit, by the
   GPU's timer and by the wall clock to glFinish; print it, append it to OUT
   when given, and return it."
  (with-masked-traps
    (with-run (term comp :w6 size :swap 0 :pipe-fd fd)
      (%feed-screen term fd (aref (full-screens (panes:compositor-cols comp)
                                                (panes:compositor-rows comp)) 0))
      (let* ((rows (panes:compositor-rows comp))
             (ks (remove-duplicates (list 1 (max 1 (floor rows 8)) (max 1 (floor rows 4))
                                          (max 1 (floor rows 2)) (floor (* 3 rows) 4) rows)))
             (stats (panes:enable-frame-stats comp :capacity (* frames (+ 2 (length ks)))
                                                   :gpu-timers t))
             (setting (setting term size 0 (or desktop (desktop-compositor))))
             (area '()))
        (flet ((measure (&rest keys)
                 (fs:reset-frame-stats stats)
                 (let ((walls (apply #'%timed-frames comp frames keys)))
                   ;; The last frames' queries, read by frames drawn after them
                   (%timed-frames comp 6)
                   (list :wall (ms-summary walls)
                         :gpu-grid (ms-summary (subseq (fs:samples stats :gpu-grid) 0
                                                       (min frames (length (fs:samples stats :gpu-grid)))))
                         :gpu-blit (ms-summary (fs:samples stats :gpu-blit))))))
          (dolist (k ks)
            (push (cons k (measure :rows k)) area))
          (lexter/renderer:enable-offscreen (panes:compositor-renderer comp))
          (let* ((target (measure))
                 (blit (measure :present t))
                 (result (append (list :mode :area) setting
                                 (list :area (nreverse area) :offscreen target :offscreen-blit blit))))
            (lexter/renderer:disable-offscreen (panes:compositor-renderer comp))
            (panes:disable-frame-stats comp)
            (print-area result)
            (when out (append-result result out))
            result))))))

;;; --------------------------------------------------------------------------
;;; Observers: the scrolls mode and the buffer-age mode
;;; --------------------------------------------------------------------------

(defclass observer ()
  ((term :initarg :term)
   (frames :initform 0)
   (fn :initarg :fn))
  (:documentation "Ticks a terminal, and calls FN after each tick that drew a frame."))

(defmethod gui:gui-tick ((observer observer))
  (with-slots (term frames fn) observer
    (prog1 (gui:gui-tick term)
      (let* ((comp (term:unix-terminal-compositor term))
             (now (fs:frame-stats-frames (panes:compositor-frame-stats comp))))
        (when (> now frames)
          (setf frames now)
          (funcall fn))))))

(defmethod gui:gui-destroy ((observer observer))
  observer)

(defun row-hashes (grid &optional into)
  "A vector of a hash of each row of GRID's records: FNV-1a, 64 bits."
  (let* ((records (lexter/grid:display-grid-records grid))
         (rows (lexter/grid:display-grid-rows grid))
         (row-bytes (* (lexter/grid:display-grid-cols grid) lexter/manifests:+record-bytes+))
         (hashes (or into (make-array rows :element-type '(unsigned-byte 64)))))
    (declare (type (simple-array (unsigned-byte 8) (*)) records))
    (dotimes (row rows hashes)
      (let ((h #xcbf29ce484222325))
        (declare (type (unsigned-byte 64) h))
        (loop :for i :from (* row row-bytes) :below (* (1+ row) row-bytes)
              :do (setf h (ldb (byte 64 0) (* (logxor h (aref records i)) #x100000001b3))))
        (setf (aref hashes row) h)))))

(defun longest-scrolled-run (old new)
  "The most rows of NEW, in one run, equal to the rows of OLD that many rows
   below, for any shift of at least one row."
  (let ((rows (length new)) (best 0))
    (loop :for shift :from 1 :below rows
          :do (let ((run 0))
                (dotimes (row (- rows shift))
                  (if (= (aref new row) (aref old (+ row shift)))
                      (setf best (max best (incf run)))
                      (setf run 0)))))
    best))

(defparameter *scroll-frames* 300
  "The frames each rate of the scrolls mode draws.")

(defun stream-chunks (workload rate rows)
  "*SCROLL-FRAMES* chunks of the start of WORKLOAD's file, :W4's or :W5's,
   each written for one frame: a line, for RATE :LINE; ROWS lines, for
   :SCREEN; or, for a number, that many bytes, cut at a line's end."
  (let* ((bytes (with-open-file (in (stream-file workload) :element-type '(unsigned-byte 8))
                  (let ((v (make-array (min (file-length in)
                                            (+ (* 1024 1024)
                                               (* *scroll-frames*
                                                  (if (numberp rate) (ceiling rate) 16384))))
                                       :element-type '(unsigned-byte 8))))
                    (read-sequence v in)
                    v)))
         (chunks '())
         (start 0))
    (flet ((line-end (from)
             (let ((lf (position 10 bytes :start from)))
               (and lf (1+ lf)))))
      (loop :repeat *scroll-frames*
            :for end := (ecase (if (numberp rate) :bytes rate)
                          (:line (line-end start))
                          (:screen (loop :with at := start :repeat rows
                                         :do (setf at (or (line-end at) (length bytes)))
                                         :finally (return at)))
                          (:bytes (or (line-end (min (+ start (round rate)) (1- (length bytes))))
                                      (length bytes))))
            :while (and end (< start (length bytes)))
            :do (push (subseq bytes start end) chunks)
                (setf start end)))
    (coerce (nreverse chunks) 'vector)))

(defun run-scrolls (workload size &key (rates '(:line :screen)) (limit 60) desktop out)
  "For each of RATES (STREAM-CHUNKS), feed WORKLOAD's text, :W4's or :W5's,
   through the pipe at SIZE, one chunk for each frame drawn, comparing each
   frame's rows with the last frame's moved up; report the rows scrolling by
   copying pixels would still draw, beside the rows partial redraw would.
   Copying builds on partial redraw, so a frame draws the rows outside the
   longest run of rows moved up, or its damaged rows when they are fewer, as
   in a frame that did not scroll. A stream that cat gives Lexter is parsed whole in a tick, and drawn in no
   frame while it scrolls, so the rates are the tool's
   (LEXTER-DRAFT-frame-costs-log)."
  (loop :for rate :in rates
        :collect
        (with-masked-traps
          (with-run (term comp :w6 size :pipe-fd fd)
            (let* ((stop (list t))
                   (stats (panes:enable-frame-stats comp :capacity 65536))
                   (feeder (make-instance 'feeder :kind :items :stats stats :stop stop :fd fd
                                                  :items (stream-chunks workload rate
                                                                        (panes:compositor-rows comp))
                                                  :deadline (+ (fs:now-ns) (round (* limit 1d9)))))
                   (setting (setting term size :driver (or desktop (desktop-compositor))))
                   (old nil) (entering '()) (predicted '())
                   (observer
                     (make-instance
                      'observer :term term
                      :fn (lambda ()
                            (let ((new (row-hashes (panes:compositor-display comp))))
                              (when (and old (= (length old) (length new))
                                         (mismatch new old))
                                ;; Copying builds on partial redraw: a frame
                                ;; that did not scroll draws its damage
                                (let ((damaged (fs:tick-value stats :predicted
                                                              (1- (fs:held-ticks stats)))))
                                  (push (min damaged
                                             (- (length new) (longest-scrolled-run old new)))
                                        entering)
                                  (push damaged predicted)))
                              (setf old new))))))
              (fs:reset-frame-stats stats)
              (gui:run-gui-loop (list feeder observer) :stop-flag stop)
              (panes:disable-frame-stats comp)
              (let ((result (append (list :mode :scrolls :workload workload :rate rate) setting
                                    (list :frames (length entering)
                                          :items (feeder-index feeder)
                                          :limited (feeder-limited feeder)
                                          :drawn-by-scrolling (fs:summarize entering)
                                          :damaged (fs:summarize predicted)))))
                (format t "~&~%=== scrolls of ~(~a~) at ~(~a~), ~(~a~) a frame: ~d frames changed; ~
                           rows drawn when scrolled by copying, mean ~,2f; rows damaged, mean ~,2f, ~
                           of ~d~%"
                        workload size (if (numberp rate) (format nil "~d bytes" (round rate)) rate)
                        (length entering)
                        (or (getf (getf result :drawn-by-scrolling) :mean) 0)
                        (or (getf (getf result :damaged) :mean) 0)
                        (panes:compositor-rows comp))
                (when out (append-result result out))
                result))))))

(cffi:defcfun ("glXGetCurrentDisplay" %glx-current-display) :pointer)
(cffi:defcfun ("glXGetCurrentDrawable" %glx-current-drawable) :unsigned-long)
(cffi:defcfun ("glXQueryExtensionsString" %glx-extensions) :string (display :pointer) (screen :int))
(cffi:defcfun ("glXQueryDrawable" %glx-query-drawable) :void
  (display :pointer) (drawable :unsigned-long) (attribute :int) (value :pointer))

(defconstant +glx-back-buffer-age+ #x20F4)

(defun buffer-age-offered-p ()
  (let ((extensions (%glx-extensions (%glx-current-display) 0)))
    (and extensions (search "GLX_EXT_buffer_age" extensions) t)))

(defun buffer-age ()
  "The age of the current drawable's back buffer, as GLX_EXT_buffer_age
   reports it."
  (cffi:with-foreign-object (value :unsigned-int)
    (%glx-query-drawable (%glx-current-display) (%glx-current-drawable)
                         +glx-back-buffer-age+ value)
    (cffi:mem-ref value :unsigned-int)))

(defun run-buffer-age (size &key (swap :driver) (limit 60) desktop out)
  "Type w3's characters at SIZE, and after each frame's swap query the age
   of the back buffer; report whether GLX_EXT_buffer_age is offered and the
   ages it reported."
  (with-masked-traps
    (with-run (term comp :w3 size :swap swap :pipe-fd fd)
      (glfw:make-context-current (term:unix-terminal-window term))
      (let* ((offered (buffer-age-offered-p))
             (stop (list t))
             (stats (panes:enable-frame-stats comp :capacity 65536))
             (feeder (%prepare-feeder :w3 0 0 stats stop fd *done-file* limit))
             (setting (setting term size swap (or desktop (desktop-compositor))))
             (ages (make-hash-table))
             (observer (make-instance 'observer :term term
                                                :fn (lambda () (incf (gethash (buffer-age) ages 0))))))
        (fs:reset-frame-stats stats)
        (when offered
          (gui:run-gui-loop (list feeder observer) :stop-flag stop))
        (panes:disable-frame-stats comp)
        (let* ((histogram (sort (loop :for age :being :the :hash-keys :of ages :using (hash-value n)
                                      :collect (cons age n))
                                #'< :key #'car))
               (result (append (list :mode :buffer-age) setting
                               (list :offered offered :ages histogram))))
          (format t "~&~%=== buffer age at ~(~a~), swap ~(~a~): GLX_EXT_buffer_age ~:[not offered~;offered~]~
                     ~@[; ages (age . frames) ~s~]~%"
                  size swap offered (and offered histogram))
          (when out (append-result result out))
          result)))))

;;; --------------------------------------------------------------------------
;;; The matrix (LEXTER-DRAFT-frame-costs-log-D2)
;;; --------------------------------------------------------------------------

(defun probe-renderer ()
  "The GL renderer's name, from a hidden window's context."
  (with-masked-traps
    (let ((window (glfw:create-window :width 64 :height 64 :visible nil :title "lexter probe"
                                      :context-version-major 3 :context-version-minor 3
                                      :opengl-profile :opengl-core-profile
                                      :opengl-forward-compat t)))
      (prog1 (gl:get-string :renderer)
        (glfw:destroy-window window)))))

(defun run-matrix (&key (limit *default-limit*) desktop out)
  "Every run and mode of the trimmed Shared Scenario for the driver and
   desktop at hand: on llvmpipe, the swap interval left to the driver, and
   elsewhere each of the driver's, 0, and 1; the idle workloads at the large
   size only (LEXTER-DRAFT-frame-costs-log-D2); then the area at every size,
   the scrolls of w4's and w5's text at every size, a line and a screen a
   frame, and as many bytes a frame as the run of that workload at that size
   parsed in a refresh; and the buffer age at the large size."
  (let* ((llvmpipe (search "llvmpipe" (probe-renderer)))
         (swaps (if llvmpipe '(:driver) '(:driver 0 1)))
         (desktop (or desktop (desktop-compositor))))
    (format t "~&Matrix: ~:[a hardware driver~;llvmpipe~], swap ~{~(~a~)~^, ~}, desktop compositor ~(~a~)~%"
            llvmpipe swaps desktop)
    (let ((rates (make-hash-table :test 'equal)))
      (dolist (swap swaps)
        (dolist (workload '(:w1 :w2))
          (run-workload workload :large :swap swap :limit limit :desktop desktop :out out))
        (dolist (workload '(:w3 :w4 :w5 :w6))
          (dolist (size (mapcar #'first *sizes*))
            (let ((result (run-workload workload size :swap swap :limit limit
                                                      :desktop desktop :out out)))
              (when (eq swap :driver)
                ;; A virtual X server reports no refresh rate: 60 Hz, the
                ;; frame interval of LEXTER-0034's rubric
                (setf (gethash (list workload size) rates)
                      (/ (* 1d6 (getf result :mb-per-second))
                         (let ((refresh (getf result :refresh)))
                           (if (and refresh (plusp refresh)) refresh 60)))))))))
      (dolist (size (mapcar #'first *sizes*))
        (run-area size :desktop desktop :out out))
      (dolist (workload '(:w4 :w5))
        (dolist (size (mapcar #'first *sizes*))
          (run-scrolls workload size
                       :rates (list :line :screen (gethash (list workload size) rates))
                       :desktop desktop :out out))))
    (run-buffer-age :large :desktop desktop :out out)))

;;; --------------------------------------------------------------------------
;;; The command line
;;; --------------------------------------------------------------------------

(defparameter *usage* "Usage: sbcl --non-interactive --load tools/bench-frames.lisp [OPTIONS]

  --workload W   w1 .. w6, or all (default all)
  --size S       small, medium, large, large-2x, or all (default all)
  --swap N       driver, 0, 1, or all (default driver)
  --limit SECS   the most a run may take (default 120)
  --mode M       run (default), area, scrolls, or buffer-age
  --matrix       every run and mode of the trimmed Shared Scenario
  --desktop D    on or off: the desktop compositor, when it cannot be read
  --out FILE     append each run's measurements to FILE
  --bytes-per-frame N
                 in the scrolls mode, a rate of N bytes a frame, beside a
                 line and a screen a frame
")

(defun %option (args name)
  (second (member name args :test #'string=)))

(defun %keyword (string)
  (intern (string-upcase string) :keyword))

(defun %choices (string all)
  (if (or (null string) (string= string "all")) all (list (%keyword string))))

(defun main (args)
  (let ((workloads (%choices (%option args "--workload") *workloads*))
        (sizes (%choices (%option args "--size") (mapcar #'first *sizes*)))
        (swaps (let ((s (%option args "--swap")))
                 (cond ((or (null s) (string= s "driver")) '(:driver))
                       ((string= s "all") '(:driver 0 1))
                       (t (list (parse-integer s))))))
        (limit (let ((s (%option args "--limit"))) (if s (parse-integer s) *default-limit*)))
        (mode (%keyword (or (%option args "--mode") "run")))
        (desktop (let ((s (%option args "--desktop"))) (and s (%keyword s))))
        (out (%option args "--out"))
        (bytes-per-frame (let ((s (%option args "--bytes-per-frame"))) (and s (parse-integer s)))))
    (glfw:initialize)
    (unwind-protect
         (cond ((member "--matrix" args :test #'string=)
                (run-matrix :limit limit :desktop desktop :out out))
               (t
                (ecase mode
                  (:run (dolist (swap swaps)
                          (dolist (workload workloads)
                            (dolist (size sizes)
                              (run-workload workload size :swap swap :limit limit
                                                          :desktop desktop :out out)))))
                  (:area (dolist (size sizes) (run-area size :desktop desktop :out out)))
                  (:scrolls (dolist (workload (intersection workloads '(:w4 :w5)))
                              (dolist (size sizes)
                                (run-scrolls workload size
                                             :rates (append '(:line :screen)
                                                            (and bytes-per-frame
                                                                 (list bytes-per-frame)))
                                             :desktop desktop :out out))))
                  (:buffer-age (dolist (size sizes)
                                 (dolist (swap swaps)
                                   (run-buffer-age size :swap swap :desktop desktop :out out)))))))
      (glfw:terminate))))

(defparameter *options*
  '("--workload" "--size" "--swap" "--limit" "--mode" "--matrix" "--desktop" "--out"
    "--bytes-per-frame"))

;;; Run from the command line when given an option; loaded with none, as
;;; into a REPL, the tool only prints its usage, and its functions wait.
(if (intersection *options* sb-ext:*posix-argv* :test #'string=)
    (main sb-ext:*posix-argv*)
    (format t "~a" *usage*))

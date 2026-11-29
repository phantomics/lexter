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
;;;;   w7  A vertical bar, four cells wide and as tall as the window, moving
;;;;       three cells a frame, for the eye to judge tearing by: a tear shows
;;;;       as a step in the bar's edge (LEXTER-DRAFT-frame-pacing-log).
;;;;   w8  cat of a generated file of pictures in 24-bit colour, each cell an
;;;;       upper half block in a foreground and background of its own, as a
;;;;       picture drawn in characters has, each picture drawn over the last
;;;;       from the top of the window (LEXTER-DRAFT-style-freeing-D5).
;;;;   w9  As w8, the pictures scrolling, one after another, into the history.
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
;;;; --mode pair runs two windows side by side in one loop, and --pacing the
;;;; runs by which the frame-pacing plan measures each phase
;;;; (LEXTER-DRAFT-frame-pacing-D4). And --matrix runs every run, and every
;;;; mode, of the trimmed Shared Scenario for the driver and desktop at hand
;;;; (LEXTER-DRAFT-frame-costs-log-D2).

(ql:quickload '(:lexter/panes :sb-posix) :silent t)

(defpackage #:lexter/bench-frames
  (:use #:cl)
  (:local-nicknames (#:fs #:lexter/frame-stats)
                    (#:panes #:lexter/panes)
                    (#:term #:lexter/unix-term)
                    (#:gui #:lexter/gui)
                    (#:model #:lexter/model))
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

(defparameter *workloads* '(:w1 :w2 :w3 :w4 :w5 :w6)
  "The workloads of the Shared Scenario. W7, the test of tearing, is run by
   name.")

(defparameter *bar-frames* 1200
  "The frames W7 draws, 20 seconds at 60 a second.")

(defparameter *seed* 34
  "The seed of every generated file and stream.")

(defparameter *idle-seconds* 30
  "How long the idle workloads, w1 and w2, run.")

(defparameter *stream-bytes* 20000000
  "The size of the files w4 and w5 cat.")

(defparameter *pictures* 12
  "The pictures w8 and w9 cat: at the large size, 18,000 cells each, every one
   in a style of its own, enough to fill a table of 65,536 styles more than
   three times (LEXTER-DRAFT-style-freeing-D5).")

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

(defparameter *pair-size* '(:half 100 75 1)
  "The size of each window of a pair: 100 by 75 cells, 800 by 1200 pixels, so
   that two fit side by side in the work area, the panel shown or not
   (LEXTER-DRAFT-frame-pacing-D4).")

(defun size-spec (size)
  (or (assoc size *sizes*)
      (and (eq size (first *pair-size*)) *pair-size*)
      (error "No size ~s; the sizes are ~{~(~a~)~^, ~}."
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

(defun picture-file (workload cols rows)
  "The file WORKLOAD, :W8 or :W9, cats in a window of COLS by ROWS cells:
   *PICTURES* pictures of COLS - 1 by ROWS upper half blocks, each block's
   foreground and background 24-bit colours from the seed, so that no two
   cells share a style; for w8 each picture from the window's top, drawn
   over the last, and for w9 each line ended by a line feed, so that the
   pictures scroll into the history. A line leaves the last column empty,
   since Lexter wraps on writing it where xterm waits for the next
   character, and a line feed would then make a blank line. Generated once,
   and kept in the cache."
  (let ((path (merge-pathnames (format nil "~(~a~)-~d-~d-~dx~d.txt" workload *seed* *pictures*
                                       cols rows)
                               *cache-directory*)))
    (unless (probe-file path)
      (ensure-directories-exist path)
      (format t "~&Generating ~a ...~%" (file-namestring path))
      (let ((rng (make-rng)))
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :external-format :utf-8)
          (dotimes (picture *pictures*)
            (when (eq workload :w8) (esc out "H"))
            (dotimes (row rows)
              (dotimes (col (1- cols))
                (esc out (format nil "38;2;~d;~d;~d;48;2;~d;~d;~dm"
                                 (next-random rng 256) (next-random rng 256) (next-random rng 256)
                                 (next-random rng 256) (next-random rng 256) (next-random rng 256)))
                (write-char (code-char #x2580) out))
              (esc out "0m")
              ;; In w8 the last line of a picture stays, so that it does not scroll
              (when (or (eq workload :w9) (< row (1- rows)))
                (write-char #\Return out)
                (write-char #\Newline out)))))))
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

(defun moving-bar (cols rows)
  "W7's items: *BAR-FRAMES* frames, each erasing every row and drawing a bar
   of four full blocks in it, three cells right of the last frame's, wrapping
   at the window's edge; the first hides the cursor."
  (coerce
   (loop :for frame :below *bar-frames*
         :for column := (mod (* 3 frame) (- cols 4))
         :collect (octets
                   (with-output-to-string (out)
                     (when (zerop frame) (esc out "?25l"))
                     (dotimes (row rows)
                       (esc out (1+ row) ";1H")
                       (esc out "2K")
                       (esc out (1+ row) ";" (1+ column) "H")
                       (write-string (make-string 4 :initial-element (code-char #x2588)) out)))))
   'vector))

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

(defvar *file-counter* 0
  "The number of the last pipe or marker file made, so that the terminals of
   one run, as the two of a pair, have files of their own.")

(defun cache-file (prefix)
  "A path in the cache for a file of the process's own, PREFIX and a number."
  (merge-pathnames (format nil "~a-~d-~d" prefix (sb-posix:getpid) (incf *file-counter*))
                   *cache-directory*))

(defun make-pipe ()
  "Make a named pipe in the cache, and open it for reading and writing, not
   blocking, so that opening waits for no reader and writing for no room.
   Returns its path and descriptor."
  (let ((path (cache-file "pipe")))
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

(defun place-window (term cols rows scale &key (x 0))
  "Remove the title bar of TERM's window, place it X pixels right of the
   corner of the work area, and size it to COLS by ROWS cells at SCALE, and
   check that the compositor has that size. A window manager may make a
   window that almost fills the screen fill it, as xfwm4 makes 1920 by 1184
   pixels 1920 by 1200, so the window may be larger than its cells, by less
   than a cell; the run records the window it had."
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
      (multiple-value-bind (left top) (work-area-origin)
        (glfw:set-window-position (+ left x) top window))
      (glfw:set-window-size width height window)
      (tick-for term 2 :until (lambda () (and (fits-p) (placed-p))))
      (unless (and (fits-p) (placed-p))
        (error "The window is ~{~d by ~d~} pixels and ~d by ~d cells, not ~d by ~d and ~d by ~d."
               (glfw:get-framebuffer-size window)
               (panes:compositor-cols comp) (panes:compositor-rows comp)
               width height cols rows)))))

(defun set-swap-interval (term swap)
  "Make TERM's frames wait for vertical blank, for SWAP 1, or not, for 0,
   through its compositor's setting SYNC-TO-MONITOR, T or NIL, which Lexter
   applies (LEXTER-DRAFT-frame-pacing-O1); :AUTO, or :DRIVER as the runs
   before Lexter chose named it, leaves Lexter's own choice."
  (let ((comp (term:unix-terminal-compositor term)))
    (case swap
      (0 (setf (panes:compositor-sync-to-monitor comp) nil))
      (1 (setf (panes:compositor-sync-to-monitor comp) t)))))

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
          :swap-interval (panes:compositor-swap-interval (term:unix-terminal-compositor term))
          :renderer (gl:get-string :renderer) :gl-version (gl:get-string :version)
          :refresh (refresh-rate)
          :monitor-refresh (panes::compositor-monitor-refresh (term:unix-terminal-compositor term))
          :revision (revision)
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
         :documentation ":IDLE, :ITEMS, :STREAM, or :TYPIST.")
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
   (limited :initform nil :reader feeder-limited)
   ;; The typist's thread, the lock of its write times, and whether it has
   ;; written every item, or is asked to stop
   (thread :initform nil)
   (lock :initform (sb-thread:make-mutex :name "typist"))
   (typed :initform nil)
   (abort :initform nil)
   (frames-at-end :initform nil)))

(defun %since-origin (stats)
  (- (fs:now-ns) (fs:frame-stats-origin stats)))

(defparameter *typist-interval* 0.05
  "Seconds between the threaded typist's characters: 20 a second.")

(defparameter *typist-characters* 300
  "The characters the threaded typist types: 15 seconds of typing.")

(defun %typist (feeder)
  "Type FEEDER's items, one every *TYPIST-INTERVAL* seconds from the first,
   whatever the dispatcher's loop is doing, as a person keeps typing while a
   terminal does not answer, recording each write's time."
  (with-slots (stats fd items index write-times lock typed abort) feeder
    (let ((start (fs:now-ns))
          (interval (round (* *typist-interval* 1d9))))
      (loop :for i :below (length items)
            :until abort
            :do (loop :while (and (not abort) (< (fs:now-ns) (+ start (* i interval))))
                      :do (sleep 0.0005))
                (let ((bytes (aref items i)) (written 0))
                  (loop :while (and (not abort) (< written (length bytes)))
                        :do (setf written (write-some fd bytes written))))
                (sb-thread:with-mutex (lock)
                  (push (%since-origin stats) write-times)
                  (setf index (1+ i))))
      (setf typed t))))

(defun %finish-feeder (feeder)
  "Stop FEEDER's typist, if it has one, and wait for its thread to end."
  (with-slots (thread abort) feeder
    (when thread
      (setf abort t)
      (sb-thread:join-thread thread :default nil)
      (setf thread nil))))

(defun %stop (feeder)
  (setf (car (feeder-stop feeder)) nil))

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
        (:typist
         (with-slots (thread typed frames-at-end) feeder
           (unless thread
             (setf thread (sb-thread:make-thread #'%typist :name "typist"
                                                            :arguments (list feeder))))
           ;; Done when every character is typed, processed, and drawn
           (when (and typed (>= (fs:frame-stats-byte-totals stats) (length items)))
             (if frames-at-end
                 (when (> (fs:frame-stats-frames stats) frames-at-end)
                   (%stop feeder))
                 (setf frames-at-end (fs:frame-stats-frames stats))))))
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

(defmethod gui:gui-next-deadline ((feeder feeder))
  "When FEEDER next needs a tick (LEXTER-DRAFT-frame-pacing-D3): at once while
   it has bytes to write, or the item it wrote has been shown, or its run is
   done; while it waits for the terminal, no later than its run's end, and
   when the idle workloads end; a stream written, every 50 ms, to see that
   it has ended."
  (with-slots (stats kind items index pending written target frames-at-write
               start idle-ns deadline)
      feeder
    (let* ((now (fs:now-ns))
           (until-end (max 0 (/ (- deadline now) 1d9))))
      (flet ((unwritten-p () (and pending (< written (length pending)))))
        (if (zerop until-end)
            0
            (ecase kind
              (:idle
               (if (unwritten-p)
                   0
                   (min until-end (max 0 (/ (- (+ start idle-ns) now) 1d9)))))
              (:items
               (if (or (>= index (length items))
                       (null pending)
                       (unwritten-p)
                       (and (>= (fs:frame-stats-byte-totals stats) target)
                            (> (fs:frame-stats-frames stats) frames-at-write)))
                   0
                   until-end))
              (:typist
               (with-slots (thread typed) feeder
                 (if (or (null thread)
                         (and typed (>= (fs:frame-stats-byte-totals stats) (length items))))
                     0
                     until-end)))
              (:stream
               (if (unwritten-p) 0 (min until-end 0.05)))))))))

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

(defun print-run-measures (result s)
  (progn
    (format s "~&~%=== ~(~a~) at ~(~a~) (~d by ~d cells, scale ~d, ~{~d by ~d~} pixels), swap ~(~a~), ~
               desktop compositor ~(~a~)~%"
            (getf result :workload) (getf result :size) (getf result :cols) (getf result :rows)
            (getf result :scale) (getf result :window) (getf result :swap)
            (getf result :desktop-compositor))
    (format s "~&  ~a; ~a; revision ~a~%" (getf result :renderer) (getf result :gl-version)
            (getf result :revision))
    (format s "~&  ~,1f s~:[~; (stopped at its limit)~], ~d ticks, ~d frames (~a a second; refresh ~d Hz, paced at ~,2f), ~
               ~d bytes (~a MB/s), ~d items~%"
            (getf result :seconds) (getf result :limited) (getf result :ticks) (getf result :frames)
            (%fmt (getf result :frames-per-second)) (getf result :refresh)
            (or (getf result :monitor-refresh) 0)
            (getf result :bytes) (%fmt (getf result :mb-per-second)) (getf result :items))
    (when (getf result :output-seconds)
      (format s "~&  While output arrived: ~,2f s, ~d frames (~a a second), at most ~a ms without a frame~%"
              (getf result :output-seconds) (getf result :output-frames)
              (%fmt (getf result :output-frames-per-second))
              (%ms (getf result :output-longest-gap))))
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

(defun print-run (result)
  (let ((s *standard-output*))
    (print-run-measures result s)
    (when (getf result :styles)
      (format s "~&  Styles: ~d held, ~d refused, ~d cells shown in the default style~
                 ~@[; ~d sweeps, freeing ~d styles~]~@[, ~{~,2f~^ ~} ms~]~%"
              (getf result :styles) (getf result :styles-refused)
              (getf result :default-style-cells) (getf result :sweeps)
              (getf result :styles-freed) (getf result :sweep-ms)))))

(defun %terminal-for (workload cols rows scale pipe done-file)
  "The terminal of a run of WORKLOAD, not initialized: a shell for w1, cat
   of the pipe for the tool's workloads, and for w4 and w5 a shell that waits
   for a line on the pipe, so that the file is not read before the
   statistics are on, then cats the file, marks its end by DONE-FILE, and
   sleeps."
  (multiple-value-bind (command args)
      (ecase workload
        (:w1 (values "/bin/sh" '("-i")))
        ((:w2 :w3 :w6 :w7) (values "cat" (list (namestring pipe))))
        ((:w4 :w5 :w8 :w9)
         (values "/bin/sh"
                 (list "-c" "read go < \"$2\"; cat \"$0\"; : > \"$1\"; exec sleep 1000000"
                       (namestring (if (member workload '(:w8 :w9))
                                       (picture-file workload cols rows)
                                       (stream-file workload)))
                       (namestring done-file)
                       (namestring pipe)))))
    (term:make-terminal command :args args :font-path *font-path*
                                :cols cols :rows rows :pixel-scale scale
                                :title (format nil "lexter bench ~(~a~)" workload))))

(defun %prepare-feeder (workload cols rows stats stop fd done-file limit &key typist)
  "The feeder of WORKLOAD. With TYPIST, W3 is typed by a thread of its own,
   *TYPIST-CHARACTERS* at *TYPIST-INTERVAL*, rather than a character for
   each frame."
  (let ((deadline (+ (fs:now-ns) (round (* limit 1d9)))))
    (when (and typist (eq workload :w3))
      (return-from %prepare-feeder
        (make-instance 'feeder :kind :typist :stats stats :stop stop :fd fd
                               :items (subseq (typed-characters) 0 *typist-characters*)
                               :deadline deadline)))
    (ecase workload
      (:w1 (make-instance 'feeder :kind :idle :stats stats :stop stop :fd fd
                                  :idle-ns (* *idle-seconds* 1000000000) :deadline deadline))
      (:w2 (let ((feeder (make-instance 'feeder :kind :idle :stats stats :stop stop :fd fd
                                                :idle-ns (* *idle-seconds* 1000000000)
                                                :deadline deadline)))
             (setf (slot-value feeder 'pending) (blinking-text))
             feeder))
      ((:w3 :w6 :w7) (make-instance 'feeder :kind :items :stats stats :stop stop :fd fd
                                            :items (case workload
                                                     (:w3 (typed-characters))
                                                     (:w6 (full-screens cols rows))
                                                     (:w7 (moving-bar cols rows)))
                                            :deadline deadline))
      ((:w4 :w5 :w8 :w9) (let ((feeder (make-instance 'feeder :kind :stream :stats stats :stop stop
                                                      :fd fd :done-file done-file
                                                      :deadline deadline)))
                   ;; The line the shell waits for
                   (setf (slot-value feeder 'pending) (octets (string #\Newline)))
                   feeder)))))

(defvar *done-file* nil "The marker file of the run in progress.")

(defun %collect-garbage ()
  "A full collection, so that every run starts with the garbage of the runs
   before it collected."
  (sb-ext:gc :full t))

(defmacro with-run ((term comp workload size &key (swap :auto) pipe-fd (x 0)) &body body)
  "Run BODY with TERM bound to an initialized terminal for WORKLOAD at SIZE,
   placed X pixels right of the work area's corner, its swap interval SWAP,
   and COMP to its compositor; PIPE-FD to the pipe's descriptor; and release
   them afterwards."
  (let ((name (gensym)) (cols (gensym)) (rows (gensym)) (scale (gensym)) (pipe (gensym))
        (done (gensym)))
    `(destructuring-bind (,name ,cols ,rows ,scale) (size-spec ,size)
       (declare (ignore ,name))
       (multiple-value-bind (,pipe ,pipe-fd) (make-pipe)
         (let* ((,done (cache-file "done"))
                (,term (progn (when (probe-file ,done) (delete-file ,done))
                              (%terminal-for ,workload ,cols ,rows ,scale ,pipe ,done)))
                (,comp (term:unix-terminal-compositor ,term)))
           (declare (ignorable ,comp))
           (unwind-protect
                (progn
                  (gui:gui-initialize ,term)
                  (place-window ,term ,cols ,rows ,scale :x ,x)
                  (set-swap-interval ,term ,swap)
                  ;; The shell's prompt, or cat's start
                  (tick-for ,term 1)
                  (let ((*done-file* ,done))
                    ,@body))
             (gui:gui-destroy ,term)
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
   the end of the first frame drawn by, or after, the first tick after it
   that processed output: with frames paced, a tick may read output and a
   later one draw it (LEXTER-DRAFT-frame-pacing-D2). Writes made before one
   tick, as the threaded typist's during a stall, share it."
  (let ((ticks (fs:held-ticks stats))
        (writes (sort (copy-list write-times) #'<))
        (result '())
        (index 0))
    (dolist (write writes (nreverse result))
      ;; The first tick after the write that read output
      (loop :while (and (< index ticks)
                        (not (and (>= (fs:tick-value stats :start index) write)
                                  (plusp (fs:tick-value stats :bytes index)))))
            :do (incf index))
      ;; The first frame drawn from it on
      (let ((drawn (loop :for i :from index :below ticks
                         :when (= 1 (fs:tick-value stats :drawn i)) :return i)))
        (when drawn
          (push (- (+ (fs:tick-value stats :start drawn) (fs:tick-value stats :total drawn))
                   write)
                result))))))

(defun output-span (stats)
  "What STATS measured while output arrived, from the start of the first tick
   that processed output to the end of the last: its nanoseconds, the frames
   drawn in it, and the longest time in it with no frame drawn, from its
   start, between frames, or to its end. NIL when no output was processed
   (LEXTER-DRAFT-frame-pacing-D4)."
  (let ((ticks (fs:held-ticks stats)) (first nil) (last nil))
    (dotimes (i ticks)
      (when (plusp (fs:tick-value stats :bytes i))
        (let ((start (fs:tick-value stats :start i)))
          (setf first (or first start)
                last (+ start (fs:tick-value stats :total i))))))
    (when first
      (let ((frames 0) (gap 0) (since first))
        (dotimes (i ticks)
          (let ((start (fs:tick-value stats :start i)))
            (when (and (<= first start last) (= 1 (fs:tick-value stats :drawn i)))
              (let ((end (+ start (fs:tick-value stats :total i))))
                (incf frames)
                (setf gap (max gap (- end since))
                      since end)))))
        (setf gap (max gap (- last since)))
        (list :nanoseconds (- last first) :frames frames :longest-gap gap)))))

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
     (let ((span (output-span stats)))
       (when span
         (let ((seconds (/ (getf span :nanoseconds) 1d9)))
           (list :output-seconds seconds
                 :output-frames (getf span :frames)
                 :output-frames-per-second (if (plusp seconds) (/ (getf span :frames) seconds) 0)
                 :output-longest-gap (ms (getf span :longest-gap))))))
     (when (member (feeder-kind feeder) '(:items :typist))
       (list :latency (ms-summary (latencies stats (feeder-write-times feeder))))))))

(defun style-measures (term)
  "What TERM's style table holds after a run (LEXTER-DRAFT-style-freeing-D5):
   its styles, the new styles it refused, being full, and the cells of the
   screen shown that hold a character in style 0, the default, as a refused
   style leaves them; and the sweeps it made, the styles they freed, and
   their times, once it makes them."
  (let* ((screen (term:terminal-screen term))
         (styles (and screen (model:screen-styles screen))))
    (when styles
      (let ((text (model::screen-text screen))
            (plain 0))
        (dotimes (i (lexter/manifests:text-array-count text))
          (multiple-value-bind (content style) (lexter/manifests:read-text-cell text i :content :style)
            (when (and (/= content 0) (/= content lexter/manifests:+continuation-marker+)
                       (zerop style))
              (incf plain))))
        (append (list :styles (model:style-table-count styles)
                      :styles-refused (model:style-table-refused styles)
                      :default-style-cells plain)
                (let ((sweeps (find-symbol "STYLE-TABLE-SWEEPS" :lexter/model)))
                  (when (and sweeps (fboundp sweeps))
                    (list :sweeps (funcall sweeps styles)
                          :styles-freed (funcall (find-symbol "STYLE-TABLE-FREED" :lexter/model) styles)
                          :sweep-ms (funcall (find-symbol "STYLE-TABLE-SWEEP-MS" :lexter/model) styles)))))))))

(defun run-workload (workload size &key (swap :auto) (limit *default-limit*) desktop out)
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
                                            (- cpu1 cpu0) (- switches1 switches0) feeder)
                                    (style-measures term))))
                (panes:disable-frame-stats comp)
                (print-run result)
                (when out (append-result result out))
                result))))))))

(defun probe-renderer ()
  "The GL renderer's name, from a hidden window's context."
  (with-masked-traps
    (let ((window (glfw:create-window :width 64 :height 64 :visible nil :title "lexter probe"
                                      :context-version-major 3 :context-version-minor 3
                                      :opengl-profile :opengl-core-profile
                                      :opengl-forward-compat t)))
      (prog1 (gl:get-string :renderer)
        (glfw:destroy-window window)))))

;;; --------------------------------------------------------------------------
;;; Two windows in one loop (LEXTER-DRAFT-frame-pacing-D4)
;;; --------------------------------------------------------------------------
;;;
;;; Two terminals, each of *PAIR-SIZE*, side by side, run workloads of their
;;; own in one dispatcher loop, as one Lexter serves several windows. The
;;; first window's workload decides when the run ends; the second's runs
;;; until then, or until its own end.

(defun run-pair (workload-a workload-b &key (swap :auto) (limit *default-limit*) desktop out)
  "Run WORKLOAD-A in one window and WORKLOAD-B in another, side by side, in
   one dispatcher loop, both with the swap interval SWAP, or, when SWAP is a
   list of two, each with its own, until WORKLOAD-A is done or LIMIT seconds
   have passed; print what each window measured, append the pair to the file
   OUT when given, and return it as a plist."
  (let ((width (* (second *pair-size*) 8))
        (swap-a (if (consp swap) (first swap) swap))
        (swap-b (if (consp swap) (second swap) swap)))
    (with-masked-traps
      (with-run (term-a comp-a workload-a (first *pair-size*) :swap swap-a :pipe-fd fd-a)
        (let ((done-a *done-file*))
          (with-run (term-b comp-b workload-b (first *pair-size*) :swap swap-b :pipe-fd fd-b :x width)
            (let* ((done-b *done-file*)
                   (stop (list t))
                   (capacity (max 4096 (* 1200 (ceiling limit))))
                   (stats-a (panes:enable-frame-stats comp-a :capacity capacity :gpu-timers t))
                   (stats-b (panes:enable-frame-stats comp-b :capacity capacity :gpu-timers t))
                   (feeder-a (%prepare-feeder workload-a (panes:compositor-cols comp-a)
                                              (panes:compositor-rows comp-a)
                                              stats-a stop fd-a done-a limit :typist t))
                   ;; The second window's end does not end the run
                   (feeder-b (%prepare-feeder workload-b (panes:compositor-cols comp-b)
                                              (panes:compositor-rows comp-b)
                                              stats-b (list t) fd-b done-b limit :typist t))
                   (desktop (or desktop (desktop-compositor)))
                   (setting-a (setting term-a (first *pair-size*) swap-a desktop))
                   (setting-b (setting term-b (first *pair-size*) swap-b desktop)))
              (%collect-garbage)
              (fs:reset-frame-stats stats-a)
              (fs:reset-frame-stats stats-b)
              (multiple-value-bind (cpu0 switches0) (rusage)
                (let ((start (fs:now-ns)))
                  (gui:run-gui-loop (list feeder-a term-a feeder-b term-b) :stop-flag stop)
                  (%finish-feeder feeder-a)
                  (%finish-feeder feeder-b)
                  (multiple-value-bind (cpu1 switches1) (rusage)
                    (let* ((seconds (/ (- (fs:now-ns) start) 1d9))
                           (cpu (- cpu1 cpu0)) (switches (- switches1 switches0))
                           (a (append (list :workload workload-a :pair-role :first) setting-a
                                      (report stats-a seconds cpu switches feeder-a)))
                           (b (append (list :workload workload-b :pair-role :second) setting-b
                                      (report stats-b seconds cpu switches feeder-b)))
                           (result (list :mode :pair :workloads (list workload-a workload-b) :swap swap
                                         :desktop-compositor desktop
                                         :renderer (getf setting-a :renderer)
                                         :revision (getf setting-a :revision)
                                         :date (getf setting-a :date)
                                         :seconds seconds :cpu-seconds cpu
                                         :switches-per-second (/ switches seconds)
                                         :windows (list a b))))
                      (panes:disable-frame-stats comp-a)
                      (panes:disable-frame-stats comp-b)
                      (format t "~&~%=== a pair: ~(~a~) beside ~(~a~), one loop; the process's CPU ~
                                 and switches are the pair's~%" workload-a workload-b)
                      (print-run a)
                      (print-run b)
                      (when out (append-result result out))
                      result)))))))))))

;;; --------------------------------------------------------------------------
;;; The set of runs of the frame-pacing plan (LEXTER-DRAFT-frame-pacing-D4)
;;; --------------------------------------------------------------------------

(defparameter *pacing-workloads* '(:w1 :w3 :w4 :w5 :w6)
  "The workloads of the plan's goals, at the large size.")

(defparameter *pacing-pairs* '((:w3 :w4) (:w6 :w6))
  "The pairs of the plan's goals: typing beside a stream, and two full-screen
   programs.")

(defun run-pacing (&key (limit *default-limit*) desktop out)
  "The runs by which the frame-pacing plan measures each phase, before and
   after (LEXTER-DRAFT-frame-pacing-D4), for the driver and desktop at hand:
   *PACING-WORKLOADS* at the large size, and *PACING-PAIRS*, with the swap
   interval Lexter chooses (LEXTER-DRAFT-frame-pacing-O1) and, but on
   llvmpipe, 0. Before Phase 3 of the plan, the first was the driver's."
  (let* ((llvmpipe (search "llvmpipe" (probe-renderer)))
         (swaps (if llvmpipe '(:auto) '(:auto 0)))
         (desktop (or desktop (desktop-compositor))))
    (format t "~&Pacing set: ~:[a hardware driver~;llvmpipe~], swap ~{~(~a~)~^, ~}, desktop compositor ~(~a~)~%"
            llvmpipe swaps desktop)
    (dolist (swap swaps)
      (dolist (workload *pacing-workloads*)
        (run-workload workload :large :swap swap :limit limit :desktop desktop :out out))
      (loop :for (first second) :in *pacing-pairs*
            :do (run-pair first second :swap swap :limit limit :desktop desktop :out out)))))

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

(defmethod gui:gui-next-deadline ((observer observer))
  (with-slots (term) observer
    (gui:gui-next-deadline term)))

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
                   (setting (setting term size :auto (or desktop (desktop-compositor))))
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

(defun run-buffer-age (size &key (swap :auto) (limit 60) desktop out)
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

(defun run-matrix (&key (limit *default-limit*) desktop out)
  "Every run and mode of the trimmed Shared Scenario for the driver and
   desktop at hand: on llvmpipe, the swap interval Lexter chooses, and
   elsewhere each of Lexter's choice, 0, and 1; the idle workloads at the large
   size only (LEXTER-DRAFT-frame-costs-log-D2); then the area at every size,
   the scrolls of w4's and w5's text at every size, a line and a screen a
   frame, and as many bytes a frame as the run of that workload at that size
   parsed in a refresh; and the buffer age at the large size."
  (let* ((llvmpipe (search "llvmpipe" (probe-renderer)))
         (swaps (if llvmpipe '(:auto) '(:auto 0 1)))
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
              (when (eq swap :auto)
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
  --swap N       auto, 0, 1, or all (default auto: Lexter's choice, which was
                 the driver's before it chose); in the pair mode,
                 A/B gives each window its own, as 1/0
  --limit SECS   the most a run may take (default 120)
  --mode M       run (default), area, scrolls, buffer-age, or pair
  --second W     in the pair mode, the second window's workload, beside
                 the first's, --workload (default w3 beside w4)
  --matrix       every run and mode of the trimmed Shared Scenario
  --pacing       the runs of the frame-pacing plan, for each phase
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
                 (flet ((one (s) (cond ((string= s "driver") :driver)
                                       ((string= s "auto") :auto)
                                       (t (parse-integer s)))))
                   (cond ((null s) '(:auto))
                         ((string= s "all") '(:auto 0 1))
                         ;; In the pair mode, each window's: 1/0
                         ((find #\/ s)
                          (let ((at (position #\/ s)))
                            (list (list (one (subseq s 0 at)) (one (subseq s (1+ at)))))))
                         (t (list (one s)))))))
        (limit (let ((s (%option args "--limit"))) (if s (parse-integer s) *default-limit*)))
        (mode (%keyword (or (%option args "--mode") "run")))
        (desktop (let ((s (%option args "--desktop"))) (and s (%keyword s))))
        (out (%option args "--out"))
        (bytes-per-frame (let ((s (%option args "--bytes-per-frame"))) (and s (parse-integer s))))
        (second-workload (%keyword (or (%option args "--second") "w4"))))
    (glfw:initialize)
    (unwind-protect
         (cond ((member "--matrix" args :test #'string=)
                (run-matrix :limit limit :desktop desktop :out out))
               ((member "--pacing" args :test #'string=)
                (run-pacing :limit limit :desktop desktop :out out))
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
                  (:pair (dolist (swap swaps)
                           (run-pair (if (%option args "--workload") (first workloads) :w3)
                                     second-workload
                                     :swap swap :limit limit :desktop desktop :out out)))
                  (:buffer-age (dolist (size sizes)
                                 (dolist (swap swaps)
                                   (run-buffer-age size :swap swap :desktop desktop :out out)))))))
      (glfw:terminate))))

(defparameter *options*
  '("--workload" "--size" "--swap" "--limit" "--mode" "--matrix" "--desktop" "--out"
    "--bytes-per-frame" "--second" "--pacing"))

;;; Run from the command line when given an option; loaded with none, as
;;; into a REPL, the tool only prints its usage, and its functions wait.
(if (intersection *options* sb-ext:*posix-argv* :test #'string=)
    (main sb-ext:*posix-argv*)
    (format t "~a" *usage*))

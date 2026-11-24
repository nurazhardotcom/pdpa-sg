;;; Build script for the pdpa-sg standalone engine.
;;; Run from the workspace root:
;;;   sbcl --non-interactive --load lisp/build.lisp
(in-package #:cl-user)

(setf sb-ext:*evaluator-mode* :compile)
(declaim (optimize (speed 3) (safety 1) (debug 0) (space 0)))

(require "asdf")

(let* ((this-file (or *load-truename* (truename "lisp/build.lisp")))
       (lisp-dir (make-pathname :directory (pathname-directory this-file)
                                :name nil :type nil))
       (root-dir (merge-pathnames "../" lisp-dir))
       (out-path (merge-pathnames "bin/pdpa-sg" root-dir)))
  (pushnew lisp-dir asdf:*central-registry* :test #'equal)
  (asdf:load-asd (merge-pathnames "pdpa-sg.asd" lisp-dir))
  (asdf:load-system :pdpa-sg)
  (ensure-directories-exist out-path)
  (format t "BUILD: loaded pdpa-sg ~A~%"
          (symbol-value (find-symbol "*TOOLKIT-VERSION*" "PDPA-SG")))
  (format t "BUILD: writing ~A~%" (namestring out-path))
  ;; :save-runtime-options t is the point of this build.  Its SBCL default is
  ;; nil, and with nil the saved runtime parses argv before the entry point
  ;; runs: it swallows --version and --help (which it answers with SBCL's own
  ;; banner and usage) while -V and -h fall through, so the binary looks half
  ;; alive.  With t, every argument reaches MAIN unchanged.
  (sb-ext:save-lisp-and-die (namestring out-path)
                             :toplevel (find-symbol "MAIN" "PDPA-SG")
                             :save-runtime-options t
                             :executable t
                             :purify t))

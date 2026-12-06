;;; Tests for the pdpa-sg standalone engine.
;;; Run from the workspace root:
;;;   sbcl --non-interactive --load lisp/test/test.lisp
(in-package #:cl-user)

(require "asdf")

(let* ((this-file (or *load-truename* (truename "lisp/test/test.lisp")))
       (lisp-dir (merge-pathnames "../"
                                  (make-pathname :directory (pathname-directory this-file)
                                                 :name nil :type nil))))
  (pushnew (truename lisp-dir) asdf:*central-registry* :test #'equal)
  (asdf:load-asd (merge-pathnames "pdpa-sg.asd" (truename lisp-dir)))
  (asdf:load-system :pdpa-sg))

(defpackage #:pdpa-sg-tests
  (:use #:cl)
  (:import-from #:pdpa-sg
                #:valid-nric-p
                #:find-valid-nrics
                #:classify-line
                #:scan-lines
                #:scan-target
                #:scan-result-to-json
                #:scan-result-to-sarif-string
                #:evaluate-policy
                #:load-config
                #:json-parse
                #:strainer
                #:strainer-screen
                #:strainer-begin-pass
                #:strainer-end-pass
                #:strainer-telemetry
                #:strainer-install-rules
                #:strainer-adapt
                #:strainer-classify-velocity
                #:strainer-batch-size
                #:strainer-inspection-depth
                #:strainer-adaptations
                #:strainer-mesh-rebuilds
                #:strainer-target-velocity
                #:strainer-last-signal
                #:make-rule
                #:pdpa-rule-id
                #:pdpa-rule-tier))
(in-package #:pdpa-sg-tests)

;;; ---------------------------------------------------------------------
;;; Harness

(defvar *checks* 0)
(defvar *failures* '())
(defvar *tests* '())
(defvar *test-failures* 0)

(defmacro check (form &optional label)
  "Record one assertion."
  `(progn
     (incf *checks*)
     (unless ,form
       (push (or ,label ',form) *failures*))))

(defmacro check-equal (expected form &optional label)
  "Record one equality assertion."
  `(check (equal ,expected ,form) ,(or label (list 'quote form))))

(defmacro check-signals (form)
  "Record that FORM signals an error."
  `(check (handler-case (progn ,form nil)
            (error () t))
          ',form))

(defmacro deftest (name &body body)
  "Register one test."
  `(push (cons ',name (lambda () ,@body)) *tests*))

(defun run-tests ()
  "Run every registered test and return the failure count."
  (dolist (test (reverse *tests*))
    (let ((*failures* '())
          (started (get-internal-real-time)))
      (handler-case (funcall (cdr test))
        (error (condition)
          (push (format nil "error: ~A" condition) *failures*)))
      (let ((elapsed (/ (float (- (get-internal-real-time) started) 1d0)
                        internal-time-units-per-second)))
        (cond
          (*failures*
           (incf *test-failures*)
           (format t "FAIL ~A (~,3Fs)~%" (car test) elapsed)
           (dolist (failure (reverse *failures*))
             (format t "  - ~A~%" failure)))
          (t
           (format t "ok   ~A (~,3Fs)~%" (car test) elapsed))))))
  *test-failures*)

;;; ---------------------------------------------------------------------
;;; Runtime credential fixtures (assembled dynamically to avoid static hits)

(defun fixture-aws-key ()
  "Assemble a dummy AWS access key at runtime."
  (concatenate 'string "AK" "IA" "IOSFODNN7" "EXAMPLE"))

(defun fixture-aws-session ()
  "Assemble a dummy AWS session key at runtime."
  (concatenate 'string "AS" "IA" "IOSFODNN7" "EXAMPLE"))

(defun fixture-aws-secret ()
  "Assemble a dummy AWS secret access key at runtime."
  (concatenate 'string "wJalrXUtnFEMI" "/" "K7MDENG" "/" "bPxRfiCY" "EXAMPLEKEY"))

(defun fixture-gcp-key ()
  "Assemble a dummy Google Cloud API key at runtime."
  (concatenate 'string "AI" "za" "SyDaGmWKa4JsXZ-HjGw7" "ISLn_3namBGewQe"))

(defun fixture-gcp-key-trailing-hyphen ()
  "Assemble a dummy Google Cloud API key ending with a hyphen at runtime."
  (concatenate 'string "AI" "za" "SyDaGmWKa4JsXZ-HjGw7" "ISLn_3namBGewQ-"))

(defun fixture-slack-token ()
  "Assemble a dummy Slack token at runtime."
  (concatenate 'string "xox" "b-" "1234567890" "-abcdefghij"))

(defun fixture-openai-key ()
  "Assemble a dummy OpenAI project key at runtime."
  (concatenate 'string "sk-" "proj-" "1234567890" "abcdefghij"))

(defun fixture-anthropic-key ()
  "Assemble a dummy Anthropic API key at runtime."
  (concatenate 'string "sk-" "ant-" "api03-" "1234567890" "abcdef"))

(defun fixture-stripe-key ()
  "Assemble a dummy Stripe live key at runtime."
  (concatenate 'string "sk_" "live_" "1234567890" "abcdef12345678"))

(defun fixture-github-pat ()
  "Assemble a dummy GitHub classic PAT at runtime."
  (concatenate 'string "gh" "p_" "1234567890" "abcdefghij" "1234567890" "abcdef"))

(defun fixture-github-fine-pat ()
  "Assemble a dummy GitHub fine-grained PAT at runtime."
  (concatenate 'string "github_" "pat_" "11ABCDEF12" "34567890_a" "bcdefghij"))

(defun fixture-jwt ()
  "Assemble a dummy three-segment JWT at runtime."
  (concatenate 'string "ey" "JhbGciOiJIUzI1NiJ9."
                       "ey" "JzdWIiOiIxMjM0NTY3ODkwIn0."
                       "dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"))

;;; ---------------------------------------------------------------------
;;; NRIC

(deftest nric-valid-vectors
  (check (valid-nric-p "S0100000D"))
  (check (valid-nric-p "F0000002R"))
  (check (valid-nric-p "M5012345J"))
  (check (valid-nric-p "S1234567D"))
  (check-equal '("S0100000D") (find-valid-nrics "identity S0100000D here")))

(deftest nric-invalid-guards
  (check (not (valid-nric-p "S0100000A")))
  (check (not (valid-nric-p "X0100000D")))
  (check (not (valid-nric-p "S010000")))
  (check (valid-nric-p "s0100000d"))
  (check-equal nil (find-valid-nrics "S0100000A")))

;;; ---------------------------------------------------------------------
;;; Detection

(deftest classify-line-rules
  (check-equal "nric-live" (pdpa-rule-id (classify-line "identity S0100000D")))
  (check-equal "aws-key"
               (pdpa-rule-id (classify-line (concatenate 'string "key " (fixture-aws-key)))))
  (check-equal nil (classify-line "identity S0100000D # pdpa:ignore"))
  (check-equal nil (classify-line "hello world"))
  (check-equal nil (classify-line nil)))

(deftest secret-token-positive-boundaries
  (let ((aws-key (fixture-aws-key))
        (aws-session (fixture-aws-session))
        (aws-secret (fixture-aws-secret))
        (gcp-key (fixture-gcp-key))
        (gcp-hyphen (fixture-gcp-key-trailing-hyphen))
        (slack (fixture-slack-token))
        (openai (fixture-openai-key))
        (anthropic (fixture-anthropic-key))
        (stripe (fixture-stripe-key))
        (gh-pat (fixture-github-pat))
        (gh-fine (fixture-github-fine-pat))
        (jwt (fixture-jwt))
        (azure-conn (concatenate 'string "DefaultEndpoints" "Protocol=https;AccountName=demo")))
    (check-equal "aws-key" (pdpa-rule-id (classify-line aws-key)))
    (check-equal "aws-key"
                 (pdpa-rule-id (classify-line (concatenate 'string "AWS_ACCESS_KEY_ID=" aws-key))))
    (check-equal "aws-key"
                 (pdpa-rule-id (classify-line (concatenate 'string "prod-" aws-key "-key"))))
    (check-equal "aws-key"
                 (pdpa-rule-id
                  (classify-line (concatenate 'string "PREFIX" aws-key "SUFFIX real=" aws-key))))
    (check-equal "aws-session"
                 (pdpa-rule-id (classify-line (concatenate 'string "session=" aws-session))))
    (check-equal "aws-secret"
                 (pdpa-rule-id
                  (classify-line
                   (concatenate 'string "aws_secret" "_access_key = \"" aws-secret "\""))))
    (check-equal "gcp-key"
                 (pdpa-rule-id (classify-line (concatenate 'string "key=" gcp-key "&v=1"))))
    (check-equal "gcp-key"
                 (pdpa-rule-id (classify-line (concatenate 'string "\"" gcp-hyphen "\""))))
    (check-equal "slack-token"
                 (pdpa-rule-id (classify-line (concatenate 'string "SLACK_TOKEN=" slack))))
    (check-equal "openai-key"
                 (pdpa-rule-id (classify-line (concatenate 'string "OPENAI_API_KEY=\"" openai "\""))))
    (check-equal "anthropic-key"
                 (pdpa-rule-id (classify-line (concatenate 'string "ANTHROPIC_KEY=" anthropic))))
    (check-equal "stripe-live"
                 (pdpa-rule-id (classify-line (concatenate 'string "STRIPE_KEY=" stripe))))
    (check-equal "pat-token"
                 (pdpa-rule-id (classify-line (concatenate 'string "GH_TOKEN=" gh-pat))))
    (check-equal "pat-token"
                 (pdpa-rule-id (classify-line (concatenate 'string "GH_TOKEN=" gh-fine))))
    (check-equal "jwt-token"
                 (pdpa-rule-id (classify-line (concatenate 'string "Bearer " jwt))))
    (check-equal "azure-conn-str"
                 (pdpa-rule-id (classify-line azure-conn)))))

(deftest secret-token-boundary-negatives
  (let ((aws-key (fixture-aws-key))
        (aws-session (fixture-aws-session))
        (aws-secret (fixture-aws-secret))
        (gcp-key (fixture-gcp-key))
        (slack (fixture-slack-token))
        (openai (fixture-openai-key))
        (anthropic (fixture-anthropic-key))
        (stripe (fixture-stripe-key))
        (gh-pat (fixture-github-pat))
        (gh-fine (fixture-github-fine-pat))
        (jwt (fixture-jwt))
        (azure-conn (concatenate 'string "DefaultEndpoints" "Protocol=https;AccountName=demo")))
    ;; AWS access key embedded in longer alphanumeric or underscore identifiers
    (check-equal nil (classify-line (concatenate 'string "PREFIX" aws-key "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string "PREFIX" aws-key)))
    (check-equal nil (classify-line (concatenate 'string aws-key "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string "foo_" aws-key)))
    (check-equal nil (classify-line (concatenate 'string aws-key "_bar")))
    ;; AWS session key embedded in longer alphanumeric or underscore identifiers
    (check-equal nil (classify-line (concatenate 'string "PREFIX" aws-session "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string aws-session "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string "eur" aws-session)))
    ;; AWS secret access key longer than 40 base64 chars or followed by underscore
    (check-equal nil
                 (classify-line
                  (concatenate 'string "aws_secret" "_access_key = \"" aws-secret "SUFFIX\"")))
    (check-equal nil
                 (classify-line
                  (concatenate 'string "aws_secret" "_access_key = \"" aws-secret "_extra\"")))
    ;; GCP API key embedded in longer alphanumeric, underscore, or hyphenated tokens
    (check-equal nil (classify-line (concatenate 'string "PREFIX" gcp-key "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string "PREFIX" gcp-key)))
    (check-equal nil (classify-line (concatenate 'string gcp-key "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string "foo_" gcp-key)))
    (check-equal nil (classify-line (concatenate 'string "foo-" gcp-key)))
    (check-equal nil (classify-line (concatenate 'string gcp-key "_bar")))
    (check-equal nil (classify-line (concatenate 'string gcp-key "-bar")))
    ;; Slack, OpenAI, and Anthropic tokens embedded in prefixed identifiers
    (check-equal nil (classify-line (concatenate 'string "PREFIX" slack)))
    (check-equal nil (classify-line (concatenate 'string "foo_" slack)))
    (check-equal nil (classify-line (concatenate 'string "foo-" slack)))
    (check-equal nil (classify-line (concatenate 'string "PREFIX" openai)))
    (check-equal nil (classify-line (concatenate 'string "foo_" openai)))
    (check-equal nil (classify-line (concatenate 'string "foo-" openai)))
    (check-equal nil (classify-line (concatenate 'string "PREFIX" anthropic)))
    (check-equal nil (classify-line (concatenate 'string "foo_" anthropic)))
    (check-equal nil (classify-line (concatenate 'string "foo-" anthropic)))
    ;; Stripe live key embedded in longer word identifiers
    (check-equal nil (classify-line (concatenate 'string "PREFIX" stripe)))
    (check-equal nil (classify-line (concatenate 'string "my_" stripe)))
    (check-equal nil (classify-line (concatenate 'string stripe "_extra")))
    ;; GitHub tokens embedded in longer alphanumeric or underscore identifiers
    (check-equal nil (classify-line (concatenate 'string "PREFIX" gh-pat "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string gh-pat "SUFFIX")))
    (check-equal nil (classify-line (concatenate 'string gh-pat "_extra")))
    (check-equal nil (classify-line (concatenate 'string "PREFIX" gh-fine)))
    (check-equal nil (classify-line (concatenate 'string "foo_" gh-fine)))
    ;; JWT embedded in prefixed tokens
    (check-equal nil (classify-line (concatenate 'string "PREFIX" jwt)))
    (check-equal nil (classify-line (concatenate 'string "foo_" jwt)))
    (check-equal nil (classify-line (concatenate 'string "foo-" jwt)))
    ;; Azure connection string embedded in prefixed identifier
    (check-equal nil (classify-line (concatenate 'string "not" azure-conn)))))

(deftest scan-lines-aggregation
  (let* ((records (list (list :path "a.txt" :line 1 :text "identity S0100000D")
                        (list :path "b.txt" :line 2
                              :text (concatenate 'string "key " (fixture-aws-key)))
                        (list :path "ignored.txt" :line 2 :text "identity S0100000D # pdpa:ignore")
                        (list :path "clean.txt" :line 1 :text "hello world")))
         (result (scan-lines records)))
    (check (= 1 (getf (getf result :counts) :critical)))
    (check (= 1 (getf (getf result :counts) :high)))
    (check (not (getf result :clean?)))
    (check (= 2 (length (getf result :findings))))))

;;; ---------------------------------------------------------------------
;;; Policy and reports

(deftest policy-evaluation
  (let ((clean (list :findings nil :counts (list :critical 0 :high 0 :medium 1 :low 0) :clean? t))
        (dirty (list :findings nil :counts (list :critical 1 :high 0 :medium 0 :low 0) :clean? nil)))
    (check (getf (evaluate-policy clean) :compliant))
    (check (string= (getf (evaluate-policy clean) :verdict) "PASS"))
    (check (not (getf (evaluate-policy dirty) :compliant)))
    (check (string= (getf (evaluate-policy dirty) :verdict) "FAIL"))))

(deftest json-output-shape
  (let* ((records (list (list :path "nric.txt" :line 4 :text "identity S0100000D")))
         (result (scan-lines records))
         (text (scan-result-to-json result))
         (object (json-parse text)))
    (check (hash-table-p object))
    (check (string= (gethash "tool" object) "pdpa-sg"))
    (check (hash-table-p (gethash "counts" object)))
    (check (= 1 (gethash "critical" (gethash "counts" object))))
    (check (eq :false (gethash "clean" object)))
    (check (vectorp (gethash "findings" object)))
    (check (= 1 (length (gethash "findings" object))))
    (check (hash-table-p (gethash "telemetry" object)))
    (check (integerp (gethash "records" (gethash "telemetry" object))))))

(deftest sarif-schema-2-1-0
  (let* ((records (list (list :path "nric.txt" :line 4 :text "identity S0100000D")
                        (list :path "secret.txt" :line 9
                              :text (concatenate 'string "key " (fixture-aws-key) " here"))))
         (result (scan-lines records))
         (text (scan-result-to-sarif-string result))
         (log (json-parse text)))
    (check (string= (gethash "version" log) "2.1.0"))
    (check (string= (gethash "$schema" log) "https://json.schemastore.org/sarif-2.1.0.json"))
    (let* ((runs (gethash "runs" log))
           (run (aref runs 0))
           (driver (gethash "driver" (gethash "tool" run)))
           (rules (gethash "rules" driver))
           (results (gethash "results" run)))
      (check (= 1 (length runs)))
      (check (string= (gethash "name" driver) "pdpa-sg"))
      (check (>= (length rules) 2))
      (check (= 2 (length results)))
      (dotimes (index (length results))
        (let* ((entry (aref results index))
               (locations (gethash "locations" entry))
               (physical (gethash "physicalLocation" (aref locations 0)))
               (artifact (gethash "artifactLocation" physical))
               (region (gethash "region" physical)))
          (check (stringp (gethash "uri" artifact)))
          (check (integerp (gethash "startLine" region))))))))

(deftest config-load-and-missing
  (let ((path "/tmp/pdpa-sg-test-config.json"))
    (with-open-file (stream path :direction :output :if-exists :supersede
                                 :if-does-not-exist :create)
      (write-string "{\"maxCritical\": 1, \"maxHigh\": 2, \"excludes\": [\"fixtures\"]}" stream))
    (let ((config (load-config path)))
      (check (= 1 (getf config :max-critical)))
      (check (= 2 (getf config :max-high)))
      (check-equal '("fixtures") (getf config :excludes)))
    (ignore-errors (delete-file path))
    (check-equal nil (load-config nil))
    (check-signals (load-config "/tmp/pdpa-sg-no-such-config.json"))))

(deftest cli-flags-contract
  (let ((options (pdpa-sg::parse-cli-args
                  '("--target" "src" "--config" "c.json" "--format" "sarif"
                    "--out" "o.sarif" "--batch" "64" "--depth" "1" "--velocity" "5000"))))
    (check (string= (getf options :target) "src"))
    (check (string= (getf options :config) "c.json"))
    (check (string= (getf options :format) "sarif"))
    (check (string= (getf options :out) "o.sarif"))
    (check (= 64 (getf options :batch)))
    (check (= 1 (getf options :depth)))
    (check (= 5000.0d0 (getf options :velocity))))
  (let ((options (pdpa-sg::parse-cli-args '("--target=src" "--format=json"))))
    (check (string= (getf options :target) "src"))
    (check (string= (getf options :format) "json")))
  (let ((options (pdpa-sg::parse-cli-args '("--nope"))))
    (check (stringp (getf options :error)))))

;;; ---------------------------------------------------------------------
;;; Strainer

(deftest strainer-tier-depth
  (let ((strainer (make-instance 'strainer)))
    (check-equal "email-live"
                 (pdpa-rule-id (strainer-screen strainer "contact dev@realcorp.sg")))
    (setf (strainer-inspection-depth strainer) 1)
    (check-equal nil (strainer-screen strainer "contact dev@realcorp.sg"))
    (check-equal "aws-key"
                 (pdpa-rule-id
                  (strainer-screen strainer
                                   (concatenate 'string "key " (fixture-aws-key)))))
    (setf (strainer-inspection-depth strainer) 2)
    (check-equal "email-live"
                 (pdpa-rule-id (strainer-screen strainer "contact dev@realcorp.sg")))
    (check (string= "email-live"
                    (pdpa-rule-id (strainer-screen (make-instance 'strainer)
                                                  "contact dev@realcorp.sg"))))))

(deftest strainer-velocity-adaptation
  (let ((strainer (make-instance 'strainer)))
    (check-equal :surge (strainer-classify-velocity strainer 100000.0d0))
    (check-equal :slow (strainer-classify-velocity strainer 100.0d0))
    (check-equal :steady (strainer-classify-velocity strainer 20000.0d0))
    (let ((before (strainer-batch-size strainer)))
      (strainer-adapt strainer :surge)
      (check (= (* 2 before) (strainer-batch-size strainer)))
      (check (= 2 (strainer-inspection-depth strainer)))
      (check-equal :surge (strainer-last-signal strainer))
      (check (= 1 (strainer-adaptations strainer))))
    (setf (strainer-batch-size strainer) 400)
    (strainer-adapt strainer :slow)
    (check (= 200 (strainer-batch-size strainer)))
    (check (= 2 (strainer-inspection-depth strainer)))
    (setf (strainer-batch-size strainer) 64)
    (strainer-adapt strainer :slow)
    (check (= 32 (strainer-batch-size strainer)))
    (check (= 1 (strainer-inspection-depth strainer)))
    (check-equal :slow (strainer-last-signal strainer))
    (strainer-adapt strainer :slow)
    (check (= 32 (strainer-batch-size strainer)))
    (check (= 1 (strainer-inspection-depth strainer)))
    (let ((batch (strainer-batch-size strainer)))
      (strainer-adapt strainer :surge)
      (check (= (* 2 batch) (strainer-batch-size strainer)))
      (check (= 2 (strainer-inspection-depth strainer))))))

(deftest strainer-live-recompile
  (let* ((strainer (make-instance 'strainer))
         (rebuilds (strainer-mesh-rebuilds strainer))
         (rules (list (make-rule :id "only-aws"
                                 :label "Only AWS"
                                 :severity :critical
                                 :kind :secret
                                 :matcher 'pdpa-sg::match-aws-key-p
                                 :triggers '("akia")))))
    (check (= 1 rebuilds))
    (strainer-install-rules strainer rules)
    (check (= (1+ rebuilds) (strainer-mesh-rebuilds strainer)))
    (check-equal "only-aws"
                 (pdpa-rule-id
                  (strainer-screen strainer
                                   (concatenate 'string "key " (fixture-aws-key)))))
    (check-equal nil (strainer-screen strainer "contact dev@realcorp.sg"))
    (check-equal :critical (pdpa-rule-tier (first rules)))))

(deftest strainer-batch-telemetry
  (let* ((strainer (make-instance 'strainer))
         (records (loop for index below 10
                        collect (list :path "t.txt" :line (1+ index)
                                      :text (if (evenp index)
                                                "identity S0100000D"
                                                "hello world"))))
         (result (scan-lines records :strainer strainer))
         (telemetry (getf result :telemetry)))
    (check (= 5 (length (getf result :findings))))
    (check (= 10 (getf telemetry :records)))
    (check (= 1 (getf telemetry :batches)))
    (check (plusp (getf telemetry :velocity)))
    (check (member (getf telemetry :last-signal) (list :surge :slow :steady)))
    (check (member (getf telemetry :inspection-depth) '(1 2)))
    (let ((report (pdpa-sg::monitor-report (pdpa-sg::strainer-monitor strainer))))
      (check (= 10 (getf report :records)))
      (check (= 1 (getf report :batches))))))

;;; ---------------------------------------------------------------------
;;; Filesystem

(deftest scan-target-skips-output-trees
  (let ((root "/tmp/pdpa-sg-scan-test/"))
    (ensure-directories-exist (merge-pathnames "src/" root))
    (ensure-directories-exist (merge-pathnames "node_modules/pkg/" root))
    (with-open-file (stream (merge-pathnames "src/app.txt" root)
                            :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
      (write-string "identity S0100000D" stream)
      (terpri stream)
      (write-string "hello world" stream))
    (with-open-file (stream (merge-pathnames "node_modules/pkg/vendor.txt" root)
                            :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
      (write-string (concatenate 'string "key " (fixture-aws-key)) stream)
      (terpri stream))
    (let ((result (scan-target root)))
      (check (= 1 (length (getf result :findings))))
      (check (= 1 (getf (getf result :counts) :critical)))
      (check (= 0 (getf (getf result :counts) :high))))
    (ignore-errors (delete-directory-tree #P"/tmp/pdpa-sg-scan-test/" :validate t))))

;;; ---------------------------------------------------------------------
;;; Dependency surface

(deftest no-external-libraries
  (check (null (find-package "CL-PPCRE")))
  (check (null (find-package "YASON")))
  (check (null (find-package "ALEXANDRIA")))
  (check (null (find-package "FIVEAM"))))

;;; ---------------------------------------------------------------------
;;; Release coherence

(defparameter *repository-root*
  (loop with directory
          = (uiop:pathname-directory-pathname
             (or *load-truename* (truename "lisp/test/test.lisp")))
        for candidate = (uiop:pathname-parent-directory-pathname directory)
        when (probe-file (merge-pathnames "VERSION" candidate))
          return candidate
        do (setf directory candidate)
        while (not (equal directory
                          (uiop:pathname-parent-directory-pathname directory)))))

(defun repository-text (name)
  "Read one file of this checkout, from its root."
  (uiop:read-file-string (merge-pathnames name *repository-root*)))

(deftest release-version-coherent
  (let* ((version (string-trim '(#\Space #\Tab #\Newline)
                               (repository-text "VERSION")))
         (source (repository-text "lisp/src/version.lisp"))
         (readme (repository-text "README.md"))
         (changelog (repository-text "CHANGELOG.md")))
    (check (string= version (asdf:component-version (asdf:find-system "pdpa-sg")))
           "ASDF version equals VERSION")
    (check (search (format nil "*toolkit-version* \"~A\"" version) source)
           "lisp/src/version.lisp equals VERSION")
    (check (search (format nil "pdpa-sg v~A" version) readme)
           "README states VERSION")
    (check (search (format nil "## [~A]" version) changelog)
           "CHANGELOG has this version's heading")
    (check (search (format nil "[~A]:" version) changelog)
           "CHANGELOG links this version")))

;;; ---------------------------------------------------------------------
;;; Entry point

(let* ((failures (run-tests))
       (total (length *tests*)))
  (format t "~%TESTS DONE checks=~A tests=~A failures=~A~%"
          *checks* total failures)
  (sb-ext:exit :code (if (zerop failures) 0 1)))

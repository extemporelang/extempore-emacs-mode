;;; extempore-mode-test.el --- Tests for extempore-mode  -*- lexical-binding: t -*-

;;; Commentary:

;; emacs -Q --batch -L . -l test/extempore-mode-test.el -f ert-run-tests-batch-and-exit
;;
;; The tests which evaluate need an Extempore: EXTEMPORE_TEST_PROGRAM names an
;; extempore binary with `extempore lsp', and EXTEMPORE_TEST_PORT the port of a
;; running Extempore's nREPL server.  Without them they are skipped.

;;; Code:

(require 'ert)
(require 'extempore-mode)

(defvar extempore-test-program (getenv "EXTEMPORE_TEST_PROGRAM"))
(defvar extempore-test-port
  (and (getenv "EXTEMPORE_TEST_PORT") (string-to-number (getenv "EXTEMPORE_TEST_PORT"))))

(ert-deftest extempore-xtm-files-open-in-extempore-mode ()
  (should (eq (assoc-default "song.xtm" auto-mode-alist #'string-match) 'extempore-mode)))

(ert-deftest extempore-summary-of-a-result ()
  (should (equal (extempore--summary '(:values ["1" "2"] :out "")) "=> 1  => 2"))
  (should (equal (extempore--summary '(:values [] :out "hi\nthere\n")) "hi"))
  (should (equal (extempore--summary '(:values [] :out "")) "evaluated"))
  (should (equal (extempore--summary '(:values [] :out "" :interrupted t)) "interrupted"))
  (should (equal (extempore--summary '(:values [] :out "" :error (:message "bad\nworse")))
                 "bad")))

(defun extempore-test--with-stub (body)
  "Call BODY with a stub binary and a project's root, in a directory below it.
No extempore is on variable `exec-path'."
  (let* ((dir (file-name-as-directory (make-temp-file "extempore-test" t)))
         (program (expand-file-name "build/extempore" dir))
         (project (expand-file-name "project/" dir))
         (default-directory (expand-file-name "songs/" project))
         (project-find-functions (list (lambda (_) (cons 'transient project))))
         (exec-path nil)
         (extempore-program "extempore")
         (extempore-path nil)
         (extempore-buffer "*extempore test*"))
    (make-directory default-directory t)
    (make-directory (file-name-directory program))
    (with-temp-file program (insert "#!/bin/sh\nexec sleep 60\n"))
    (set-file-modes program #o755)
    (unwind-protect
        ;; answer no to saving the binary
        (cl-letf (((symbol-function 'y-or-n-p) #'ignore))
          (funcall body program project))
      (extempore-test--kill-run)
      (delete-directory dir t))))

(defun extempore-test--kill-run ()
  "Kill the Extempore which `extempore-run' started, and its buffer."
  (when-let* ((process (get-buffer-process extempore-buffer)))
    (set-process-query-on-exit-flag process nil)
    (delete-process process))
  (when (get-buffer extempore-buffer) (kill-buffer extempore-buffer)))

(defun extempore-test--run (&optional binary directory)
  "Call `extempore-run' as a command, and give the directory it ran in.
BINARY and DIRECTORY answer its prompts for them; without an answer, a prompt
is a failure."
  (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "--no-audio"))
            ((symbol-function 'read-file-name)
             (lambda (&rest _) (or binary (ert-fail "asked for the binary"))))
            ((symbol-function 'read-directory-name)
             (lambda (&rest _) (or directory (ert-fail "asked for the directory")))))
    (call-interactively #'extempore-run)
    (should (comint-check-proc extempore-buffer))
    (prog1 (buffer-local-value 'default-directory (get-buffer extempore-buffer))
      (extempore-test--kill-run))))

(ert-deftest extempore-run-asks-once-for-a-binary-it-cannot-find ()
  (extempore-test--with-stub
   (lambda (program project)
     (should (equal (extempore-test--run program) project))
     (should (equal extempore-program program))
     (should (equal (extempore-test--run) project)))))

(ert-deftest extempore-run-needs-an-executable-file ()
  (extempore-test--with-stub
   (lambda (program _project)
     (should-error (extempore-test--run (file-name-directory program)) :type 'user-error)
     (should (equal extempore-program "extempore")))))

(ert-deftest extempore-run-chooses-the-directory ()
  (extempore-test--with-stub
   (lambda (program project)
     (let ((exec-path (list (file-name-directory program))))
       (should (equal (extempore-test--run) project))
       (let ((project-find-functions nil))
         (should (equal (extempore-test--run) default-directory)))
       (let ((extempore-path (directory-file-name (file-name-directory program))))
         (should (equal (extempore-test--run) (file-name-directory program)))
         (let ((current-prefix-arg '(4)))
           (should (equal (extempore-test--run nil project) project))))
       (should (equal extempore-program "extempore"))))))

(defun extempore-test--visit (file body)
  "Call BODY in a buffer visiting FILE, a name in the current directory."
  (with-current-buffer (find-file-noselect (expand-file-name file))
    (unwind-protect
        (funcall body)
      (set-buffer-modified-p nil)
      (kill-buffer))))

(ert-deftest extempore-eglot-asks-for-a-binary-only-as-a-command ()
  (extempore-test--with-stub
   (lambda (program _project)
     (extempore-test--visit
      "song.xtm"
      (lambda ()
        (let ((asked 0) (connected nil))
          (cl-letf (((symbol-function 'read-file-name)
                     (lambda (&rest _) (cl-incf asked) program))
                    ((symbol-function 'eglot--connect)
                     (lambda (&rest args) (setq connected (flatten-tree args)))))
            (should-error (eglot--guess-contact) :type 'user-error)
            (should (= asked 0))
            (call-interactively #'eglot)
            (should (member program connected))
            (call-interactively #'eglot)
            (should (= asked 1))
            (should (equal extempore-program program)))))))))

(defun extempore-test--program-in-a-new-emacs (custom-file)
  "The value of `extempore-program' in an Emacs which loads CUSTOM-FILE."
  (with-temp-buffer
    (call-process (expand-file-name invocation-name invocation-directory) nil '(t nil) nil
                  "-Q" "--batch" "-l" custom-file "-l" (locate-library "extempore-mode")
                  "--eval" "(princ extempore-program)")
    (buffer-string)))

(ert-deftest extempore-program-is-saved-only-if-wanted ()
  (dolist (save '(t nil))
    (extempore-test--with-stub
     (lambda (program _project)
       (let ((custom-file (expand-file-name "custom.el"))
             ;; without an init file, as in emacs -Q, nothing is saved
             (user-init-file (expand-file-name "init.el")))
         (unwind-protect
             (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) save)))
               (extempore-test--run program)
               (should (equal extempore-program program))
               (should (eq (file-exists-p custom-file) save))
               (when save
                 (should (equal (extempore-test--program-in-a-new-emacs custom-file)
                                program))))
           (dolist (property '(saved-value theme-value customized-value))
             (put 'extempore-program property nil))
           (when-let* ((buffer (find-buffer-visiting custom-file)))
             (kill-buffer buffer))))))))

(ert-deftest extempore-open-buffers-connect-once-the-binary-is-known ()
  (dolist (case '((nrepl extempore-run "a.xtm" "b.xtm")
                  ;; M-x eglot connects a.xtm, its own buffer, itself
                  (nrepl eglot "b.xtm")
                  (legacy extempore-run)))
    (extempore-test--with-stub
     (lambda (program _project)
       (extempore-test--visit
        "b.xtm"
        (lambda ()
          (extempore-test--visit
           "a.xtm"
           (lambda ()
             (let ((extempore-transport (car case))
                   (started nil))
               (cl-letf (((symbol-function 'eglot-ensure)
                          (lambda () (push (buffer-name) started)))
                         ((symbol-function 'eglot--connect) #'ignore)
                         ((symbol-function 'read-file-name) (lambda (&rest _) program)))
                 (if (eq (cadr case) 'eglot)
                     (call-interactively #'eglot)
                   (extempore-test--run program)
                   ;; the binary is known now, so nothing more to start
                   (extempore-test--run)))
               (should (equal (sort started #'string<) (cddr case))))))))))))

(ert-deftest extempore-repl-and-format-ask-for-a-binary ()
  (dolist (command '(extempore-repl extempore-format-buffer))
    (extempore-test--with-stub
     (lambda (program _project)
       (with-temp-file program (insert "#!/bin/sh\ncat\n"))
       (let ((extempore-buffer "*extempore repl*"))
         (with-temp-buffer
           (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) program)))
             (call-interactively command)))
         (should (equal extempore-program program))
         (extempore-test--kill-run))))))

(ert-deftest extempore-format-on-save-without-a-binary-still-saves ()
  (extempore-test--with-stub
   (lambda (_program _project)
     (extempore-test--visit
      "song.xtm"
      (lambda ()
        (let ((extempore-format-on-save t))
          (cl-letf (((symbol-function 'read-file-name)
                     (lambda (&rest _) (ert-fail "asked for the binary"))))
            (insert "(println 1)\n")
            (save-buffer)
            (should-not (buffer-modified-p))
            (should (file-exists-p buffer-file-name)))))))))

(ert-deftest extempore-program-can-be-relative-to-home ()
  (extempore-test--with-stub
   (lambda (program _project)
     (let ((process-environment
            (cons (concat "HOME=" (directory-file-name
                                   (file-name-directory
                                    (directory-file-name (file-name-directory program)))))
                  process-environment))
           (extempore-program "~/build/extempore"))
       (should (equal (extempore--program) program))
       (extempore-test--run)))))

(defconst extempore-test-indented
  "(define (f x)
  (cond
    ((> x 0)
     (xtc:aot:suppress-aot-do
      (sys:load \"a.xtm\")))
    (else
     (begin (println x)
            x))))

(def-instrument beep
  \"a sine wave\"
  (params
   (level 0.25 \"output level\")))

(let loop ((i 0)
           (acc '()))
  (when (< i 3)
    (loop (+ i 1) (cons i acc))))

(define notes '(60 63 62
                67 72))
"
  "Code as `extempore fmt' indents it, which this mode's indentation follows.")

(ert-deftest extempore-indents-as-extempore-fmt-does ()
  (with-temp-buffer
    (insert (replace-regexp-in-string "^ +" "" extempore-test-indented))
    (let ((extempore-transport 'legacy))
      (extempore-mode))
    (indent-region (point-min) (point-max))
    (should (equal (buffer-string) extempore-test-indented))))

(ert-deftest extempore-definition-bounds ()
  (with-temp-buffer
    (insert "(define a 1)\n\n(define (f x)\n  (* x 2))  \n")
    (let ((extempore-transport 'legacy))
      (extempore-mode))
    (goto-char (point-min))
    (search-forward "* x")
    (pcase-let ((`(,start . ,end) (extempore--definition-bounds)))
      (should (equal (buffer-substring start end) "(define (f x)\n  (* x 2))")))
    (goto-char (point-max))  ; after the last form
    (pcase-let ((`(,start . ,end) (extempore--definition-bounds)))
      (should (equal (buffer-substring start end) "(define (f x)\n  (* x 2))")))))

(ert-deftest extempore-legacy-transport-sends-a-form-per-line ()
  "And shows each reply, which ends with a NUL and may come in pieces."
  (let* ((extempore-transport 'legacy)
         (received "")
         (server (make-network-process
                  :name "fake eval server" :server t :host 'local :service t
                  :filter (lambda (proc string)
                            (setq received (concat received string))
                            (process-send-string proc "4")
                            (process-send-string proc "0\0"))))
         (port (process-contact server :service)))
    (unwind-protect
        (with-temp-buffer
          (extempore-mode)
          (insert "(define a\n  40)\n")
          (should-error (extempore-send-buffer) :type 'user-error)
          (extempore-connect "localhost" port)
          (should (equal mode-line-process (format " localhost:%d" port)))
          (extempore-send-buffer)
          (with-timeout (5 (ert-fail "nothing arrived"))
            (while (string-empty-p received)
              (accept-process-output nil 0.05)))
          (should (equal received "(define a\n  40)\r\n"))
          (with-timeout (5 (ert-fail "no reply shown"))
            (while (not (string-suffix-p
                         "\n40\n"
                         (with-current-buffer (get-buffer-create "*extempore output*")
                           (concat "\n" (buffer-string)))))
              (accept-process-output nil 0.05)))
          (extempore-disconnect)
          (should-not extempore-connection))
      (delete-process server))))

(defun extempore-test--with-server (text body)
  "Visit TEXT in an `extempore-mode' buffer with Eglot connected, and run BODY."
  (let* ((dir (make-temp-file "extempore-test" t))
         (file (expand-file-name "song.xtm" dir))
         (extempore-program extempore-test-program)
         (extempore-nrepl-port extempore-test-port)
         (eglot-sync-connect t))
    (with-temp-file file (insert text))
    (let ((buffer (find-file-noselect file)))
      (unwind-protect
          (with-current-buffer buffer
            (apply #'eglot (eglot--guess-contact))
            (funcall body))
        (with-current-buffer buffer
          (when (eglot-current-server)
            (eglot-shutdown (eglot-current-server))))
        (kill-buffer buffer)
        (delete-directory dir t)))))

(defun extempore-test--next-result ()
  "Wait for the next result shown in this buffer, and give its text."
  (extempore--clear-results)
  (with-timeout (60 (ert-fail "no result"))
    (while (null extempore--results)
      (accept-process-output nil 0.05)))
  (substring-no-properties (overlay-get (car extempore--results) 'after-string) 1))

(ert-deftest extempore-eval-through-the-language-server ()
  (skip-unless (and extempore-test-program extempore-test-port))
  (extempore-test--with-server
   "(define answer 40)\n\n(+ answer\n   2)\n\n(car 5)\n"
   (lambda ()
     (goto-char (point-min))
     (extempore-send-definition)
     (should (equal (extempore-test--next-result) "=> 40"))
     (search-forward "answer\n")
     (extempore-send-definition)
     (should (equal (extempore-test--next-result) "=> 42"))
     ;; an edit since the last change was sent is evaluated as it stands
     (goto-char (point-max))
     (insert "(* answer 2)\n")
     (backward-char 2)
     (extempore-send-definition)
     (should (equal (extempore-test--next-result) "=> 80"))
     ;; a region of whole lines is answered beside its last line of code
     (goto-char (point-min))
     (search-forward "(+ answer")
     (extempore-send-region (match-beginning 0)
                            (progn (search-forward "(car") (line-beginning-position)))
     (should (equal (extempore-test--next-result) "=> 42"))
     (should (= (line-number-at-pos (overlay-start (car extempore--results))) 4))
     (goto-char (point-min))
     (search-forward "(car")
     (extempore-send-definition)
     (should (string-match-p "car argument, 5, is an integer" (extempore-test--next-result))))))

(ert-deftest extempore-interrupt-a-runaway-loop ()
  (skip-unless (and extempore-test-program extempore-test-port))
  (extempore-test--with-server
   "(let loop ((i 0)) (loop (+ i 1)))\n\n(+ 1 2)\n"
   (lambda ()
     (goto-char (point-min))
     (extempore-send-definition)
     (sleep-for 0.5)
     (extempore-interrupt)
     (should (equal (extempore-test--next-result) "interrupted"))
     (search-forward "(+ 1")
     (extempore-send-definition)
     (should (equal (extempore-test--next-result) "=> 3")))))

(ert-deftest extempore-eval-buffer-marks-the-form-which-failed ()
  (skip-unless (and extempore-test-program extempore-test-port))
  (extempore-test--with-server
   "(define b 1)\n(car b)\n(+ 1 2)\n"
   (lambda ()
     (extempore-send-buffer)
     (should (string-match-p "car argument" (extempore-test--next-result)))
     (let ((overlay (car extempore--results)))
       (should (= (line-number-at-pos (overlay-start overlay)) 2))))))

(provide 'extempore-mode-test)

;;; extempore-mode-test.el ends here

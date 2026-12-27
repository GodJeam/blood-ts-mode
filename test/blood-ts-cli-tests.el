;;; blood-ts-cli-tests.el --- ERT tests for blood-ts-cli and transient  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 GodJeam
;; SPDX-License-Identifier: MIT

;;; Commentary:

;; Automated ERT tests for `blood-ts-cli' and `blood-ts-transient':
;; - Tree-sitter `test-at-point' extraction
;; - Namespace-aware symbol-at-point qualification
;; - `blood-ts-compilation-mode' regexp matching without duplicates
;; - `blood-ts-doc-mode' refresh preserving project root
;; - Opt-in Flymake backend yielding cleanly to Eglot
;; - Transient prefix registration and `blood guide list' parsing

;;; Code:

(require 'ert)
(require 'eieio)
(require 'blood-ts-test-helper)
(require 'blood-ts-cli)
(require 'blood-ts-transient)

(ert-deftest blood-ts-cli-test-test-name-at-point ()
  "Test-at-point extracts the enclosing test title and nil outside tests."
  (blood-ts-test--require-grammar)
  (with-temp-buffer
    (insert-file-contents (blood-ts-test--fixture "sample.blood"))
    (blood-ts-mode)
    (goto-char (point-min))
    (search-forward "assert item.total()")
    (should (equal (blood-ts-cli--test-name-at-point) "line total and status"))
    (search-forward "Greeter.greet(\"ada\")")
    (should (equal (blood-ts-cli--test-name-at-point) "greeter service works"))
    (goto-char (point-min))
    (search-forward "pub fn main()")
    (should-not (blood-ts-cli--test-name-at-point))))

(ert-deftest blood-ts-cli-test-symbol-at-point ()
  "Symbol-at-point qualifies bare symbols with the active namespace."
  (blood-ts-test--require-grammar)
  (with-temp-buffer
    (insert-file-contents (blood-ts-test--fixture "sample.blood"))
    (blood-ts-mode)
    (goto-char (point-min))
    (search-forward "l.qty * DEFAULT_PRICE")
    (backward-char 3)
    (should (equal (blood-ts-cli--symbol-at-point) "sample.DEFAULT_PRICE"))
    (goto-char (point-min))
    (search-forward "std.num.parse_u64")
    (backward-char 3)
    (should (equal (blood-ts-cli--symbol-at-point) "std.num.parse_u64"))
    (goto-char (point-min))
    (search-forward "Line.total")
    (backward-char 2)
    (should (equal (blood-ts-cli--symbol-at-point) "Line.total")))
  (blood-ts-test--with-buffer
      "namespace demo\npub fn f() {\n    let d = std.r#test.TempDir.with_prefix(\"p\")\n}\n"
    (search-forward "std.r#test.TempDir")
    (backward-char 6)
    (should (equal (blood-ts-cli--symbol-at-point)
                   "std.r#test.TempDir.with_prefix"))))

(ert-deftest blood-ts-cli-test-compilation-regexps ()
  "Compilation regexes match Blood arrows, test fails, and callers without dupes."
  (let ((output
         (concat
          "[check] rejected type_mismatch: expected `str`, found `u64` (demo.bad) at main.blood:14:29 (expr 0)\n"
          "  --> main.blood:14:29\n"
          "   |\n"
          "14 | pub fn bad(x: u64) -> str { x }\n"
          "   ╭╴lint.blood:82:5 ╶─────────── unused_local\n"
          "  fail cases=1: blood failure: assert failed in sample:t#abc (sample.blood:66)\n"
          "callers of sample.describe (2 direct):\n"
          "  sample.main  sample.blood:55\n"
          "  sample.line total and status  sample.blood:64\n")))
    (with-temp-buffer
      (insert output)
      (blood-ts-compilation-mode)
      (font-lock-ensure)
      (goto-char (point-min))
      (let (hits)
        (while (not (eobp))
          (let ((msg (get-text-property (point) 'compilation-message)))
            (when msg
              (let* ((loc (compilation--message->loc msg))
                     (fstruct (compilation--loc->file-struct loc))
                     (file (caar fstruct))
                     (line (compilation--loc->line loc))
                     (col (compilation--loc->col loc)))
                (unless (member (list file line col) hits)
                  (push (list file line col) hits)))))
          (forward-char 1))
        (setq hits (nreverse hits))
        ;; Exactly one hit for main.blood:14:29 (no double hit with `at ...').
        (should (equal hits
                       '(("main.blood" 14 29)
                         ("lint.blood" 82 5)
                         ("sample.blood" 66 nil)
                         ("sample.blood" 55 nil)
                         ("sample.blood" 64 nil))))))))

(ert-deftest blood-ts-cli-test-doc-buffer-preserves-root-and-refresh ()
  "Doc buffer stores project root in `default-directory' and refreshes cleanly."
  (let* ((refreshed 0)
         (root (file-name-as-directory (expand-file-name temporary-file-directory)))
         (buf-name "*blood-test-doc*"))
    (unwind-protect
        (progn
          (blood-ts-cli--show-doc-buffer
           buf-name "test title" "initial body\n" root
           (lambda () (setq refreshed (1+ refreshed))))
          (with-current-buffer buf-name
            (should (derived-mode-p 'blood-ts-doc-mode))
            (should (equal default-directory root))
            (blood-ts-doc-refresh)
            (should (eql refreshed 1))))
      (when (get-buffer buf-name)
        (kill-buffer buf-name)))))

(ert-deftest blood-ts-cli-test-flymake-yields-to-eglot ()
  "Opt-in Flymake backend yields cleanly when Eglot manages the buffer."
  (let ((called nil)
        (reported 'unset))
    (with-temp-buffer
      (setq-local eglot--managed-mode t)
      (blood-ts-flymake-check (lambda (diags &rest _)
                                (setq called t reported diags)))
      (should called)
      (should (null reported)))))

(ert-deftest blood-ts-cli-test-storeless-default-args ()
  "Store-scoped global flags are stripped only for storeless verbs."
  (let ((blood-ts-default-args
         '("--slot" "work" "--slot=alt" "--db" "/tmp/s" "--db=/tmp/s2"
           "--store-branch" "feat" "--store-branch=dev" "--frozen"
           "--read-only-store" "--all-errors")))
    (should (equal (blood-ts-cli--default-args "check")
                   blood-ts-default-args))
    (should (equal (blood-ts-cli--default-args "guide")
                   '("--all-errors")))
    (should (equal (blood-ts-cli--default-args "new")
                   '("--all-errors")))))

(ert-deftest blood-ts-cli-test-guide-topics-and-transient ()
  "Transient prefix is defined with exclusive flags and `blood guide list' parses."
  (should (commandp 'blood-ts-transient))
  (let ((prefix (get 'blood-ts-transient 'transient--prefix)))
    (should prefix)
    (should (member '("--release" "--dev") (oref prefix incompatible))))
  (when (executable-find blood-ts-program)
    (let ((topics (blood-ts-cli--guide-topics)))
      (should (assoc "std" topics))
      (should (assoc "ownership" topics)))))

(provide 'blood-ts-cli-tests)

;;; blood-ts-cli-tests.el ends here

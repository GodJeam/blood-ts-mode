;;; blood-ts-transient.el --- Transient menu for blood-ts-mode  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 GodJeam

;; Author: GodJeam <giuliomapelli2004@gmail.com>
;; Assisted-by: Antigravity:Gemini
;; Maintainer: GodJeam <giuliomapelli2004@gmail.com>
;; Keywords: languages blood tools
;; URL: https://github.com/GodJeam/blood-ts-mode

;; Permission is hereby granted, free of charge, to any person obtaining a copy
;; of this software and associated documentation files (the "Software"), to deal
;; in the Software without restriction, including without limitation the rights
;; to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
;; copies of the Software, and to permit persons to whom the Software is
;; furnished to do so, subject to the following conditions:
;;
;; The above copyright notice and this permission notice shall be included in
;; all copies or substantial portions of the Software.
;;
;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
;; IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
;; FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
;; AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
;; LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
;; OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
;; SOFTWARE.

;;; Commentary:

;; Magit-style Transient dispatcher (`M-x blood-ts-transient') for the Blood
;; command-line toolchain, built on Emacs's built-in `transient' library.

;;; Code:

(require 'transient)
(require 'blood-ts-cli)


;;; Flag helpers

(defun blood-ts-transient--args (allowed)
  "Return active transient flags filtered to those matching ALLOWED prefixes."
  (let ((args (transient-args 'blood-ts-transient)))
    (seq-filter (lambda (arg)
                  (seq-some (lambda (prefix)
                              (string-prefix-p prefix arg))
                            allowed))
                args)))

(defun blood-ts-transient--test-args ()
  "Return active transient flags applicable to `blood test'."
  (blood-ts-transient--args
   '("--release" "--dev" "--engine=" "--show-output"
     "--frozen" "--all-reaching" "--fail-fast")))

(defun blood-ts-transient-test-at-point ()
  "Run `blood-ts-test-at-point' with active transient flags."
  (interactive)
  (blood-ts-test-at-point (blood-ts-transient--test-args)))

(defun blood-ts-transient-test-file ()
  "Run `blood-ts-test-file' with active transient flags."
  (interactive)
  (blood-ts-test-file (blood-ts-transient--test-args)))

(defun blood-ts-transient-test ()
  "Run `blood-ts-test' with active transient flags."
  (interactive)
  (blood-ts-test (blood-ts-transient--test-args)))

(defun blood-ts-transient-test-failed ()
  "Run `blood-ts-test-failed' with active transient flags."
  (interactive)
  (blood-ts-test-failed (blood-ts-transient--test-args)))

(defun blood-ts-transient-check ()
  "Run `blood-ts-check' on the project with active transient flags."
  (interactive)
  (blood-ts-check nil (blood-ts-transient--args '("--frozen"))))

(defun blood-ts-transient-check-file ()
  "Run `blood-ts-check' on the current file with active transient flags."
  (interactive)
  (blood-ts-check t (blood-ts-transient--args '("--frozen"))))

(defun blood-ts-transient-lint ()
  "Run `blood-ts-lint' with active transient flags."
  (interactive)
  (blood-ts-lint nil (blood-ts-transient--args '("--frozen"))))

(defun blood-ts-transient-lint-fix ()
  "Run `blood-ts-lint-fix' with active transient flags."
  (interactive)
  (blood-ts-lint-fix (blood-ts-transient--args '("--frozen"))))

(defun blood-ts-transient-build ()
  "Run `blood-ts-build' with active transient flags."
  (interactive)
  (blood-ts-build nil (blood-ts-transient--args '("--dev" "--release" "--frozen"))))

(defun blood-ts-transient-run ()
  "Run `blood-ts-run' with active transient flags."
  (interactive)
  (blood-ts-run nil (blood-ts-transient--args '("--dev" "--release" "--frozen"))))

;;;###autoload (autoload 'blood-ts-transient "blood-ts-transient" nil t)
(transient-define-prefix blood-ts-transient ()
  "Command dispatcher for the Blood toolchain."
  :incompatible '(("--release" "--dev"))
  ["Flags"
   ("-r" "Release (-O3)" "--release")
   ("-d" "Dev (-O0)" "--dev")
   ("-v" "VM test engine" "--engine=vm")
   ("-o" "Show test output" "--show-output")
   ("-f" "Frozen store" "--frozen")
   ("-a" "All reaching tests" "--all-reaching")
   ("-x" "Fail fast" "--fail-fast")]
  [["Test"
    ("t" "Test at point" blood-ts-transient-test-at-point)
    ("T" "Test file" blood-ts-transient-test-file)
    ("a" "Test project" blood-ts-transient-test)
    ("F" "Re-run failed" blood-ts-transient-test-failed)]
   ["Check & Lint"
    ("c" "Check project" blood-ts-transient-check)
    ("C" "Check file" blood-ts-transient-check-file)
    ("l" "Lint" blood-ts-transient-lint)
    ("L" "Lint --fix" blood-ts-transient-lint-fix)]
   ["Build & Run"
    ("b" "Build" blood-ts-transient-build)
    ("r" "Run" blood-ts-transient-run)
    ("n" "New project" blood-ts-new)]
   ["Inspect & Docs"
    ("d" "Show docs" blood-ts-show-docs)
    ("R" "Show callers" blood-ts-show-callers)
    ("m" "Map signatures" blood-ts-map)
    ("g" "Guide" blood-ts-guide)]])

(provide 'blood-ts-transient)

;;; blood-ts-transient.el ends here

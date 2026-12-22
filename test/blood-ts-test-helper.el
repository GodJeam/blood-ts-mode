;;; blood-ts-test-helper.el --- Shared ERT helpers for blood-ts-mode  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 GodJeam
;; SPDX-License-Identifier: MIT

;;; Commentary:

;; Shared macros and helpers for `blood-ts-mode' ERT test suites.

;;; Code:

(require 'ert)
(require 'treesit)
(require 'blood-ts-mode)

(defconst blood-ts-test--dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory containing `blood-ts-mode' tests and fixtures.")

(defun blood-ts-test--fixture (name)
  "Return the absolute path to fixture file NAME."
  (expand-file-name (concat "fixtures/" name) blood-ts-test--dir))

(defun blood-ts-test--require-grammar ()
  "Skip the current test if the Blood tree-sitter grammar is unavailable."
  (unless (treesit-ready-p 'blood t)
    (ert-skip "Blood tree-sitter grammar is not installed")))

(defmacro blood-ts-test--with-buffer (content &rest body)
  "Insert CONTENT in a temporary `blood-ts-mode' buffer and run BODY."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,content)
     (let ((treesit-font-lock-level 4))
       (blood-ts-mode))
     (font-lock-ensure)
     (goto-char (point-min))
     ,@body))

(defun blood-ts-test--face-at (needle)
  "Return the face at the first occurrence of NEEDLE in the current buffer."
  (save-excursion
    (goto-char (point-min))
    (should (search-forward needle nil t))
    (get-text-property (match-beginning 0) 'face)))

(defun blood-ts-test--has-face-p (face expected)
  "Return non-nil if FACE equals or contains EXPECTED."
  (or (eq face expected)
      (and (listp face) (memq expected face))))

(defun blood-ts-test--reindent (content)
  "Re-indent CONTENT in `blood-ts-mode' and return the resulting string."
  (blood-ts-test--with-buffer content
    (indent-region (point-min) (point-max))
    (buffer-string)))

(provide 'blood-ts-test-helper)

;;; blood-ts-test-helper.el ends here

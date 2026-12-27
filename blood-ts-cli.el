;;; blood-ts-cli.el --- CLI, compilation, and docs helpers for blood-ts-mode  -*- lexical-binding: t; -*-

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

;; Interactive Emacs wrappers around the `blood' command-line toolchain:
;; - `blood-ts-compilation-mode' with ANSI color handling and error, test
;;   failure, and caller location regexes matching Blood's real output.
;; - Test, check, lint, build, run, and scaffolding commands, including
;;   `blood-ts-test-at-point' powered by tree-sitter.
;; - Semantic inspection helpers (`blood-ts-show-docs',
;;   `blood-ts-show-callers', `blood-ts-map', `blood-ts-guide') that
;;   complement `blood lsp'.
;; - An opt-in Flymake backend (`blood-ts-flymake-check') that automatically
;;   yields when Eglot is managing the buffer.

;;; Code:

(require 'ansi-color)
(require 'compile)
(require 'project)
(require 'seq)
(require 'subr-x)
(require 'treesit)
(require 'blood-ts-mode)

(declare-function flymake-make-diagnostic "flymake")
(declare-function treesit-node-at "treesit.c")
(declare-function treesit-node-type "treesit.c")
(declare-function treesit-node-start "treesit.c")
(declare-function treesit-parent-until "treesit")
(declare-function treesit-parser-root-node "treesit.c")


;;; Customization

(defgroup blood-ts-cli nil
  "Command-line toolchain integration for `blood-ts-mode'."
  :group 'blood-ts
  :prefix "blood-ts-")

(defcustom blood-ts-program "blood"
  "Executable name or path of the Blood toolchain binary."
  :type 'string
  :group 'blood-ts-cli)

(defcustom blood-ts-default-args nil
  "Global arguments prepended before every `blood' subcommand.
For example, `(\"--slot\" \"work\")' or `(\"--frozen\")'."
  :type '(repeat string)
  :group 'blood-ts-cli)

(defcustom blood-ts-test-default-args nil
  "Extra arguments appended to `blood test' invocations."
  :type '(repeat string)
  :group 'blood-ts-cli)

(defcustom blood-ts-save-some-buffers t
  "When non-nil, prompt to save modified buffers before running Blood commands."
  :type 'boolean
  :group 'blood-ts-cli)


;;; Compilation mode

(defvar blood-ts-compilation-error-regexp-alist-alist
  '((blood-arrow
     "^[ \t]*-->[ \t]+\\([^:\n]+\\.blood\\):\\([0-9]+\\):\\([0-9]+\\)"
     1 2 3)
    (blood-scalpel
     "^[ \t]*╭╴\\([^:\n]+\\.blood\\):\\([0-9]+\\):\\([0-9]+\\)"
     1 2 3)
    (blood-test-fail
     "fail .*(\\([^():\n]+\\.blood\\):\\([0-9]+\\))"
     1 2)
    (blood-caller
     "^[ \t]+.+  \\([^:\n ]+\\.blood\\):\\([0-9]+\\)$"
     1 2 nil 0)
    (blood-file-diag
     "^\\([^:\n ]+\\.blood\\):\\([0-9]+\\):\\([0-9]+\\): \\(?:\\(warning\\)\\|error\\)"
     1 2 3 (4)))
  "Error and location regexp alist for `blood-ts-compilation-mode'.")

(defvar blood-ts-compilation-error-regexp-alist
  '(blood-arrow blood-scalpel blood-test-fail blood-caller blood-file-diag)
  "Error regexp symbols enabled in `blood-ts-compilation-mode'.")

(defun blood-ts-compilation--colorize ()
  "Apply ANSI colors in the newly inserted region of a Blood compile buffer."
  (when (derived-mode-p 'blood-ts-compilation-mode)
    (ansi-color-compilation-filter)))

(define-compilation-mode blood-ts-compilation-mode "Blood-Compile"
  "Compilation mode for Blood toolchain output."
  (setq-local compilation-error-regexp-alist-alist
              blood-ts-compilation-error-regexp-alist-alist)
  (setq-local compilation-error-regexp-alist
              blood-ts-compilation-error-regexp-alist)
  (add-hook 'compilation-filter-hook #'blood-ts-compilation--colorize nil t))


;;; Read-only inspection buffer mode

(defvar-local blood-ts-doc--refresh-fn nil
  "Function of zero arguments called by `blood-ts-doc-refresh'.")

(defvar-keymap blood-ts-doc-mode-map
  :doc "Keymap for `blood-ts-doc-mode'."
  :parent special-mode-map
  "g" #'blood-ts-doc-refresh)

(define-derived-mode blood-ts-doc-mode special-mode "Blood-Doc"
  "Major mode for viewing Blood documentation, signatures, and guides."
  (setq-local truncate-lines nil)
  (visual-line-mode 1))

(defun blood-ts-doc-refresh ()
  "Refresh the current `blood-ts-doc-mode' buffer."
  (interactive)
  (if (functionp blood-ts-doc--refresh-fn)
      (funcall blood-ts-doc--refresh-fn)
    (user-error "Nothing to refresh in this buffer")))


;;; Internal helpers

(defun blood-ts-cli--ensure-program ()
  "Verify that `blood-ts-program' is executable."
  (unless (executable-find blood-ts-program)
    (user-error "Cannot find `%s' on PATH (customize `blood-ts-program')"
                blood-ts-program)))

(defun blood-ts-cli--project-root (&optional dir)
  "Return the Blood root for DIR, falling back to `project.el' or DIR."
  (let ((start (or dir default-directory)))
    (or (blood-ts-project-root start)
        (file-name-as-directory
         (expand-file-name
          (or (when-let* ((proj (project-current nil start)))
                (project-root proj))
              start))))))

(defun blood-ts-cli--relative-file (&optional root)
  "Return the current buffer's file relative to ROOT, or nil if outside ROOT."
  (when buffer-file-name
    (let* ((base (file-truename (or root (blood-ts-cli--project-root))))
           (file (file-truename buffer-file-name)))
      (when (string-prefix-p base file)
        (file-relative-name file base)))))

(defun blood-ts-cli--buffer-namespace ()
  "Return the active Blood `namespace' at point in the current buffer, or nil."
  (cond
   ((and (treesit-ready-p 'blood t) (treesit-parser-list))
    (let* ((root (treesit-parser-root-node (car (treesit-parser-list))))
           (pos (point))
           (active nil))
      (dolist (child (treesit-node-children root t))
        (when (and (equal (treesit-node-type child) "namespace_item")
                   (<= (treesit-node-start child) pos))
          (setq active (blood-ts-mode--defun-name child))))
      active))
   (t
    (save-excursion
      (when (re-search-backward
             "^[ \t]*namespace[ \t]+\\([A-Za-z0-9_#.]+\\)" nil t)
        (match-string-no-properties 1))))))

(defun blood-ts-cli--symbol-at-point ()
  "Return the dotted Blood symbol at point, qualified with namespace if bare."
  (let* ((bounds (save-excursion
                   (let ((end (progn
                                (skip-chars-forward "A-Za-z0-9_.#")
                                (point)))
                         (beg (progn
                                (skip-chars-backward "A-Za-z0-9_.#")
                                (point))))
                     (when (< beg end) (cons beg end)))))
         (raw (and bounds
                   (string-trim
                    (buffer-substring-no-properties (car bounds) (cdr bounds))
                    "[.#]+" "[.#]+"))))
    (when (and raw (not (string-empty-p raw)))
      (if (string-match-p "\\." raw)
          raw
        (if-let* ((ns (blood-ts-cli--buffer-namespace)))
            (concat ns "." raw)
          raw)))))

(defun blood-ts-cli--read-symbol (prompt)
  "Read a Blood symbol using PROMPT, defaulting to `blood-ts-cli--symbol-at-point'."
  (let ((default (blood-ts-cli--symbol-at-point)))
    (read-string (if default
                     (format "%s (default %s): " prompt default)
                   (format "%s: " prompt))
                 nil nil default)))

(defun blood-ts-cli--test-name-at-point ()
  "Return the title string of the enclosing `test'/`prop' block at point."
  (when (and (treesit-ready-p 'blood t) (treesit-parser-list))
    (when-let* ((node (treesit-node-at (point) 'blood))
                (test-node (treesit-parent-until
                            node
                            (lambda (n)
                              (equal (treesit-node-type n) "test_item"))
                            t)))
      (blood-ts-mode--defun-name test-node))))

(defconst blood-ts-cli--storeless-verbs '("guide" "new")
  "Blood subcommands that do not open a workspace store.")

(defun blood-ts-cli--default-args (verb)
  "Return `blood-ts-default-args' filtered for Blood subcommand VERB.
Store-scoped global flags (`--slot', `--db', `--store-branch', `--frozen',
`--read-only-store') are omitted for subcommands in
`blood-ts-cli--storeless-verbs'."
  (if (not (member verb blood-ts-cli--storeless-verbs))
      blood-ts-default-args
    (let ((rest blood-ts-default-args)
          kept)
      (while rest
        (let ((arg (pop rest)))
          (cond
           ((member arg '("--slot" "--db" "--store-branch"))
            (pop rest))
           ((or (member arg '("--frozen" "--read-only-store"))
                (string-prefix-p "--slot=" arg)
                (string-prefix-p "--db=" arg)
                (string-prefix-p "--store-branch=" arg)))
           (t
            (push arg kept)))))
      (nreverse kept))))

(defun blood-ts-cli--format-command (verb args)
  "Build a shell-escaped command string for `blood' VERB and ARGS."
  (mapconcat #'shell-quote-argument
             (append (list blood-ts-program)
                     (blood-ts-cli--default-args verb)
                     (list verb)
                     args)
             " "))

(defun blood-ts-cli--compile (verb args &optional root buffer-tag on-finish)
  "Run `blood' VERB with ARGS in `blood-ts-compilation-mode' under ROOT.
BUFFER-TAG names the compilation buffer; ON-FINISH is an optional function
of (BUFFER STATUS) called when compilation finishes."
  (blood-ts-cli--ensure-program)
  (when blood-ts-save-some-buffers
    (save-some-buffers (not compilation-ask-about-save)
                       compilation-save-buffers-predicate))
  (let* ((default-directory (or root (blood-ts-cli--project-root)))
         (cmd (blood-ts-cli--format-command verb args))
         (tag (or buffer-tag verb))
         (compilation-buffer-name-function
          (lambda (_) (format "*blood %s*" tag)))
         (buf (compilation-start cmd #'blood-ts-compilation-mode)))
    (when on-finish
      (with-current-buffer buf
        (add-hook 'compilation-finish-functions on-finish nil t)))
    buf))

(defun blood-ts-cli--call-sync (verb args &optional root)
  "Synchronously run `blood' VERB with ARGS under ROOT.
Return a cons cell (EXIT-CODE . OUTPUT)."
  (blood-ts-cli--ensure-program)
  (let ((default-directory (or root (blood-ts-cli--project-root)))
        (full-args (append (blood-ts-cli--default-args verb)
                           (list "--no-color" verb)
                           args)))
    (with-temp-buffer
      (let ((status (apply #'process-file blood-ts-program nil (list t t) nil
                           full-args)))
        (cons status (buffer-string))))))

(defun blood-ts-cli--show-doc-buffer (buf-name title body root refresh-fn)
  "Display BODY in a `blood-ts-doc-mode' buffer named BUF-NAME with TITLE.
Sets the buffer's `default-directory' to ROOT and binds REFRESH-FN for
`blood-ts-doc-refresh'."
  (let ((buf (get-buffer-create buf-name)))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (when title
          (insert (propertize title 'face 'bold) "\n"
                  (make-string (min 72 (length title)) ?-) "\n\n"))
        (insert body)
        (goto-char (point-min)))
      (blood-ts-doc-mode)
      (when root
        (setq-local default-directory root))
      (setq-local blood-ts-doc--refresh-fn refresh-fn))
    (display-buffer buf)))

(defun blood-ts-cli--guide-topics ()
  "Return an alist of (TOPIC . DESCRIPTION) parsed from `blood guide list'."
  (pcase-let ((`(,status . ,out) (blood-ts-cli--call-sync "guide" '("list"))))
    (let (topics)
      (when (eql status 0)
        (dolist (line (split-string out "\n" t))
          (when (string-match "^  \\([a-z0-9_-]+\\)[ \t]+\\(.+\\)$" line)
            (push (cons (match-string 1 line) (match-string 2 line)) topics))))
      (or (nreverse topics)
          '(("overview" . "Default overview")
            ("std" . "Compact typed everyday std signature card")
            ("language" . "Syntax, types, structs/enums, closures, visibility")
            ("ownership" . "Borrows, mut/move, linear types, views")
            ("effects" . "needs/fails/provide, try/catch, defer/errdefer")
            ("bytes" . "Bytes, [u8], str vs Vec<u8>, UTF-8")
            ("packages" . "package.blood, workspace.blood, blood pkg")
            ("concurrency" . "Tasks, PoolTasks, scoped parallelism, channels")
            ("testing" . "test blocks, assert, MemFs, blood test flags")
            ("traps" . "Common compiler/runtime traps and omissions"))))))


;;; Interactive commands

;;;###autoload
(defun blood-ts-test (&optional args)
  "Run `blood test' in the current Blood project.
With prefix argument (or explicit ARGS), append extra arguments."
  (interactive
   (list (when current-prefix-arg
           (split-string-and-unquote
            (read-string "Extra blood test args: ")))))
  (blood-ts-cli--compile "test" (append blood-ts-test-default-args args)))

;;;###autoload
(defun blood-ts-test-file (&optional args)
  "Run `blood test' scoped to the current file.
Optional ARGS are passed before the file target."
  (interactive)
  (let* ((root (blood-ts-cli--project-root))
         (rel (or (blood-ts-cli--relative-file root)
                  (user-error "Buffer is not visiting a file inside a Blood project"))))
    (blood-ts-cli--compile "test"
                           (append blood-ts-test-default-args args (list rel))
                           root)))

;;;###autoload
(defun blood-ts-test-at-point (&optional args)
  "Run the Blood `test' or `prop' block enclosing point.
Optional ARGS are forwarded to `blood test'."
  (interactive)
  (let* ((root (blood-ts-cli--project-root))
         (rel (blood-ts-cli--relative-file root))
         (name (or (blood-ts-cli--test-name-at-point)
                   (user-error "Point is not inside a Blood `test' or `prop' block"))))
    (blood-ts-cli--compile "test"
                           (append blood-ts-test-default-args
                                   args
                                   (list "-k" name "--exact")
                                   (when rel (list rel)))
                           root)))

;;;###autoload
(defun blood-ts-test-failed (&optional args)
  "Run failing Blood test cases via `blood test --failed'.
Optional ARGS are forwarded to `blood test'."
  (interactive)
  (blood-ts-cli--compile "test"
                         (append blood-ts-test-default-args args '("--failed"))))

;;;###autoload
(defun blood-ts-check (&optional file-only args)
  "Run `blood check' in the current Blood project.
With prefix argument FILE-ONLY, check only the current file.
Optional ARGS are passed to `blood check'."
  (interactive "P")
  (let* ((root (blood-ts-cli--project-root))
         (target (when file-only
                   (or (blood-ts-cli--relative-file root)
                       (user-error "Buffer is not visiting a project file")))))
    (blood-ts-cli--compile "check"
                           (append args (when target (list target)))
                           root)))

;;;###autoload
(defun blood-ts-lint (&optional fix args)
  "Run `blood lint' in the current Blood project.
With prefix argument FIX, pass `--fix' and reload unmodified project buffers.
Optional ARGS are passed to `blood lint'."
  (interactive "P")
  (let* ((root (blood-ts-cli--project-root))
         (full-args (append (when fix '("--fix")) args))
         (on-finish
          (when fix
            (lambda (_buf status)
              (when (string-prefix-p "finished" status)
                (dolist (b (buffer-list))
                  (with-current-buffer b
                    (when (and buffer-file-name
                               (not (buffer-modified-p))
                               (string-prefix-p (file-truename root)
                                                (file-truename buffer-file-name))
                               (not (verify-visited-file-modtime b)))
                      (revert-buffer t t t)))))))))
    (blood-ts-cli--compile "lint" full-args root nil on-finish)))

;;;###autoload
(defun blood-ts-lint-fix (&optional args)
  "Run `blood lint --fix' in the current Blood project.
Optional ARGS are passed to `blood lint'."
  (interactive)
  (blood-ts-lint t args))

;;;###autoload
(defun blood-ts-build (&optional dev args)
  "Run `blood build' in the current Blood project.
`blood build' optimizes by default; with prefix argument DEV, pass `--dev'.
Optional ARGS are passed to `blood build'."
  (interactive "P")
  (blood-ts-cli--compile "build"
                         (append (when dev '("--dev")) args)))

;;;###autoload
(defun blood-ts-run (&optional release args)
  "Run `blood run' in the current Blood project.
`blood run' uses `--dev' by default; with prefix argument RELEASE, pass
`--release'.  Optional ARGS are passed to `blood run'."
  (interactive "P")
  (blood-ts-cli--compile "run"
                         (append (when release '("--release")) args)))

;;;###autoload
(defun blood-ts-new (directory &optional kind)
  "Scaffold a new Blood project in DIRECTORY using `blood new'.
KIND may be \"bin\", \"lib\", or \"workspace\"."
  (interactive
   (list (read-directory-name "New Blood project directory: ")
         (completing-read "Project kind: " '("bin" "lib" "workspace")
                          nil t nil nil "bin")))
  (let* ((dir (expand-file-name directory))
         (flag (pcase kind
                 ("lib" '("--lib"))
                 ("workspace" '("--workspace"))
                 (_ nil)))
         (res (blood-ts-cli--call-sync
               "new" (append (list dir) flag)
               (file-name-directory (directory-file-name dir)))))
    (unless (eql (car res) 0)
      (user-error "Blood new failed: %s" (string-trim (cdr res))))
    (let ((entry (or (seq-some (lambda (name)
                                 (let ((path (expand-file-name name dir)))
                                   (when (file-exists-p path) path)))
                               '("main.blood" "lib.blood"
                                 "package.blood" "workspace.blood"))
                     dir)))
      (find-file entry)
      (message "Created Blood project in %s" dir))))

(defun blood-ts-cli--render-show-docs (symbol root)
  "Render `blood show --docs SYMBOL' under ROOT into `*blood-doc*'."
  (pcase-let ((`(,status . ,out)
               (blood-ts-cli--call-sync "show" (list "--docs" symbol) root)))
    (when (and (not (eql status 0))
               (string-match-p "not found" out))
      (user-error "%s" (string-trim out)))
    (blood-ts-cli--show-doc-buffer
     "*blood-doc*"
     (format "blood show --docs %s" symbol)
     out
     root
     (lambda () (blood-ts-cli--render-show-docs symbol root)))))

;;;###autoload
(defun blood-ts-show-docs (symbol)
  "Show signature and documentation for Blood SYMBOL via `blood show --docs'."
  (interactive (list (blood-ts-cli--read-symbol "Blood symbol")))
  (when (string-empty-p symbol)
    (user-error "No Blood symbol specified"))
  (blood-ts-cli--render-show-docs symbol (blood-ts-cli--project-root)))

;;;###autoload
(defun blood-ts-show-callers (symbol)
  "List callers of Blood SYMBOL in a navigable `blood-ts-compilation-mode' buffer."
  (interactive (list (blood-ts-cli--read-symbol "Callers of Blood symbol")))
  (when (string-empty-p symbol)
    (user-error "No Blood symbol specified"))
  (blood-ts-cli--compile "show" (list "--no-color" "--callers" symbol)
                         nil "callers"))

(defun blood-ts-cli--render-map (target root)
  "Render `blood map --sig TARGET' under ROOT into `*blood-map*'."
  (pcase-let ((`(,_status . ,out)
               (blood-ts-cli--call-sync "map" (list "--sig" target) root)))
    (blood-ts-cli--show-doc-buffer
     "*blood-map*"
     (format "blood map --sig %s" target)
     out
     root
     (lambda () (blood-ts-cli--render-map target root)))))

;;;###autoload
(defun blood-ts-map (&optional all-project)
  "Show signatures via `blood map --sig' for the current file.
With prefix argument ALL-PROJECT, map the whole project root."
  (interactive "P")
  (let* ((root (blood-ts-cli--project-root))
         (target (if all-project
                     "."
                   (or (blood-ts-cli--relative-file root) "."))))
    (blood-ts-cli--render-map target root)))

(defun blood-ts-cli--render-guide (topic root)
  "Render `blood guide TOPIC' under ROOT into a guide buffer."
  (let ((label (if (string-empty-p topic) "overview" topic)))
    (pcase-let ((`(,status . ,out)
                 (blood-ts-cli--call-sync "guide"
                                          (unless (string-empty-p topic)
                                            (list topic))
                                          root)))
      (unless (eql status 0)
        (user-error "Blood guide failed: %s" (string-trim out)))
      (blood-ts-cli--show-doc-buffer
       (format "*blood-guide: %s*" label)
       (format "blood guide %s" label)
       out
       root
       (lambda () (blood-ts-cli--render-guide topic root))))))

;;;###autoload
(defun blood-ts-guide (topic)
  "Display the offline Blood guide for TOPIC via `blood guide'."
  (interactive
   (let* ((topics (blood-ts-cli--guide-topics))
          (annot (lambda (cand)
                   (when-let* ((desc (cdr (assoc cand topics))))
                     (format "  %s" desc))))
          (completion-extra-properties `(:annotation-function ,annot)))
     (list (completing-read "Blood guide topic: "
                            (mapcar #'car topics) nil nil nil nil "overview"))))
  (blood-ts-cli--render-guide topic (blood-ts-cli--project-root)))


;;; Opt-in Flymake backend (yields cleanly to Eglot)

(defvar-local blood-ts-cli--flymake-proc nil
  "Active Flymake `blood check' process for the current buffer.")

;;;###autoload
(defun blood-ts-flymake-check (report-fn &rest _args)
  "Opt-in Flymake backend running `blood check --no-color' on the current file.
Calls REPORT-FN with parsed diagnostics.  Automatically yields when Eglot is
managing the current buffer so it never races with `blood lsp'."
  (if (or (bound-and-true-p eglot--managed-mode)
          (not buffer-file-name)
          (not (executable-find blood-ts-program)))
      (funcall report-fn nil)
    (when (process-live-p blood-ts-cli--flymake-proc)
      (kill-process blood-ts-cli--flymake-proc))
    (require 'flymake)
    (let* ((source (current-buffer))
           (root (blood-ts-cli--project-root))
           (rel (blood-ts-cli--relative-file root))
           (file-true (file-truename buffer-file-name))
           (default-directory root))
      (if (not rel)
          (funcall report-fn nil)
        (setq blood-ts-cli--flymake-proc
              (make-process
               :name "blood-ts-flymake"
               :noquery t
               :connection-type 'pipe
               :buffer (generate-new-buffer " *blood-ts-flymake*")
               :command (append (list blood-ts-program)
                                (blood-ts-cli--default-args "check")
                                (list "--no-color" "check" rel))
               :sentinel
               (lambda (proc _event)
                 (when (memq (process-status proc) '(exit signal))
                   (unwind-protect
                       (when (and (buffer-live-p source)
                                  (eq proc (buffer-local-value
                                            'blood-ts-cli--flymake-proc source)))
                         (with-current-buffer (process-buffer proc)
                           (goto-char (point-min))
                           (let (diags)
                             (while (re-search-forward
                                     "^\\[\\([^]]+\\)\\] rejected \\([^:\n]+\\): \\([^\n]+\\) at \\([^:\n ]+\\.blood\\):\\([0-9]+\\):\\([0-9]+\\)"
                                     nil t)
                               (let* ((code (match-string 2))
                                      (msg (format "%s: %s" code (match-string 3)))
                                      (f (expand-file-name (match-string 4) root))
                                      (line (string-to-number (match-string 5)))
                                      (col (string-to-number (match-string 6))))
                                 (when (and (file-exists-p f)
                                            (string-equal (file-truename f) file-true))
                                   (with-current-buffer source
                                     (save-excursion
                                       (goto-char (point-min))
                                       (forward-line (max 0 (1- line)))
                                       (let* ((beg (min (+ (line-beginning-position)
                                                           (max 0 (1- col)))
                                                        (line-end-position)))
                                              (end (min (1+ beg) (line-end-position))))
                                         (push (flymake-make-diagnostic
                                                source beg end :error msg)
                                               diags)))))))
                             (funcall report-fn (nreverse diags)))))
                     (kill-buffer (process-buffer proc)))))))))))

(provide 'blood-ts-cli)

;;; blood-ts-cli.el ends here

;;; blood-ts-mode-tests.el --- ERT tests for blood-ts-mode  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 GodJeam
;; SPDX-License-Identifier: MIT

;;; Commentary:

;; Automated ERT tests for `blood-ts-mode':
;; - Tree-sitter query compilation (drift check against `tree-sitter-blood')
;; - Four-level font-lock highlighting (including dotted names and raw identifiers)
;; - Indentation rules (blocks, match/catch, clauses, chains, block strings, manifests)
;; - Defun naming, Imenu categorization, comment syntax, project root, and Eglot contact

;;; Code:

(require 'ert)
(require 'imenu)
(require 'blood-ts-test-helper)


;;; Query validation (upstream drift detection)

(ert-deftest blood-ts-mode-test-font-lock-queries-compile ()
  "All font-lock queries compile cleanly against the installed Blood grammar."
  (blood-ts-test--require-grammar)
  (with-temp-buffer
    (insert "fn ok() { let x = 1 }\n")
    (let* ((parser (treesit-parser-create 'blood))
           (root (treesit-parser-root-node parser)))
      (dolist (entry blood-ts-mode--font-lock-settings)
        (treesit-query-capture root (car entry))))))


;;; Comments and syntax

(ert-deftest blood-ts-mode-test-comment-syntax ()
  "Blood comments use `//' and never `/* */'."
  (blood-ts-test--with-buffer "let x = 1\n"
    (should (equal comment-start "// "))
    (should (equal comment-end ""))
    (comment-region (point-min) (point-max))
    (should (equal (buffer-string) "// let x = 1\n"))))

(ert-deftest blood-ts-mode-test-syntax-propertize-raw-and-block-strings ()
  "Raw and block strings with odd quotes or backslashes keep `syntax-ppss' synced."
  (blood-ts-test--require-grammar)
  (blood-ts-test--with-buffer
      (concat
       "pub fn f() -> u64 {\n"
       "    let a = r#\"one \" quote\"#\n"
       "    let b = r\"trailing\\\"\n"
       "    let c = \"\"\"\n"
       "    odd \" quote inside block\n"
       "    \"\"\"\n"
       "    1\n"
       "}\n")
    (goto-char (point-min))
    (search-forward "let b")
    (should-not (nth 3 (syntax-ppss)))
    (search-forward "let c")
    (should-not (nth 3 (syntax-ppss)))
    (search-forward "odd ")
    (should (nth 3 (syntax-ppss)))
    (search-forward "    1")
    (should-not (nth 3 (syntax-ppss)))))


;;; Font-lock

(ert-deftest blood-ts-mode-test-font-lock-core ()
  "Font-lock highlights Blood constructs with expected standard faces."
  (blood-ts-test--require-grammar)
  (blood-ts-test--with-buffer
      (concat
       "namespace shop.cart\n"
       "/// Doc comment\n"
       "// Line comment\n"
       "@derive(Copy, Eq)\n"
       "pub struct Line {\n"
       "    pub qty: u64 = 1\n"
       "}\n"
       "pub layer Greeter.Plain: Greeter {\n"
       "    fn greet(name: str) -> str { name }\n"
       "}\n"
       "pub fn Line.total(l: Line) -> u64 {\n"
       "    let msg = \"hi $l (${l.qty + 1}) $$\\n\"\n"
       "    let ok = true\n"
       "    let opt = .Some(42)\n"
       "    let d = std.r#test.TempDir.with_prefix(\"p\")\n"
       "    l.qty\n"
       "}\n")
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "/// Doc comment")
             'font-lock-doc-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "// Line comment")
             'font-lock-comment-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "@derive(Copy, Eq)")
             'font-lock-preprocessor-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "pub struct")
             'font-lock-keyword-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "u64")
             'font-lock-builtin-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "Plain")
             'font-lock-type-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "Line.total")
             'font-lock-type-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "total")
             'font-lock-function-name-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "$l")
             'font-lock-variable-use-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "${")
             'font-lock-escape-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "$$")
             'font-lock-escape-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "\\n")
             'font-lock-escape-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "true")
             'font-lock-constant-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at ".Some")
             'font-lock-constant-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "42")
             'font-lock-number-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "with_prefix")
             'font-lock-function-call-face))))

(ert-deftest blood-ts-mode-test-font-lock-manifest ()
  "Font-lock highlights `package.blood' manifests cleanly."
  (blood-ts-test--require-grammar)
  (blood-ts-test--with-buffer
      "Package {\n    name: \"demo\",\n}\n"
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "Package")
             'font-lock-type-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "name")
             'font-lock-property-use-face))
    (should (blood-ts-test--has-face-p
             (blood-ts-test--face-at "demo")
             'font-lock-string-face))))


;;; Indentation

(ert-deftest blood-ts-mode-test-indent-blocks-and-match ()
  "Indentation handles structs, functions, match arms, and nested blocks."
  (blood-ts-test--require-grammar)
  (let* ((expected
          (concat
           "pub struct Point {\n"
           "    pub x: i64\n"
           "    pub y: i64\n"
           "}\n"
           "\n"
           "pub fn eval(x: Option<u64>) -> u64 {\n"
           "    match x {\n"
           "        .Some(v) => {\n"
           "            v + 1\n"
           "        }\n"
           "        .None => 0\n"
           "    }\n"
           "}\n"))
         (unindented (replace-regexp-in-string "^[ \t]+" "" expected)))
    (should (equal (blood-ts-test--reindent unindented) expected))))

(ert-deftest blood-ts-mode-test-indent-clauses-and-effects ()
  "Indentation handles multiline fn clauses, provide, try/catch, and race."
  (blood-ts-test--require-grammar)
  (let* ((expected
          (concat
           "pub fn fetch(path: str) -> str\n"
           "    needs { std.sys.Fs }\n"
           "    fails { std.sys.IoError }\n"
           "{\n"
           "    try {\n"
           "        std.sys.Fs.read_text(path)?\n"
           "    } catch {\n"
           "        std.sys.IoError { .. } => \"\"\n"
           "        std.Malformed { .. } => \"\"\n"
           "    }\n"
           "}\n"
           "\n"
           "test \"race\" {\n"
           "    provide { std.tasks.Tasks.Deterministic } {\n"
           "        race {\n"
           "            { \"a\" },\n"
           "            { \"b\" },\n"
           "        }\n"
           "    }\n"
           "}\n"))
         (unindented (replace-regexp-in-string "^[ \t]+" "" expected)))
    (should (equal (blood-ts-test--reindent unindented) expected))))

(ert-deftest blood-ts-mode-test-indent-method-chains ()
  "Chained multiline member calls indent flat at one offset."
  (blood-ts-test--require-grammar)
  (let* ((expected
          (concat
           "pub fn clean(s: str) -> str {\n"
           "    s\n"
           "        .trim()\n"
           "        .replace(\"a\", \"b\")\n"
           "}\n"))
         (unindented (replace-regexp-in-string "^[ \t]+" "" expected)))
    (should (equal (blood-ts-test--reindent unindented) expected))))

(ert-deftest blood-ts-mode-test-indent-preserves-block-string ()
  "Re-indenting preserves internal indentation inside `\"\"\"' block strings."
  (blood-ts-test--require-grammar)
  (let ((src
         (concat
          "pub fn doc() -> str {\n"
          "    \"\"\"\n"
          "      keep two extra spaces\n"
          "    and base indent\n"
          "    \"\"\"\n"
          "}\n")))
    (should (equal (blood-ts-test--reindent src) src))))

(ert-deftest blood-ts-mode-test-indent-manifest ()
  "Package manifest fields indent cleanly."
  (blood-ts-test--require-grammar)
  (let* ((expected
          (concat
           "Package {\n"
           "    name: \"demo\",\n"
           "    entry: \"demo.main\",\n"
           "}\n"))
         (unindented (replace-regexp-in-string "^[ \t]+" "" expected)))
    (should (equal (blood-ts-test--reindent unindented) expected))))


;;; Defun names and Imenu

(ert-deftest blood-ts-mode-test-imenu-and-defun-names ()
  "Imenu categorizes items and preserves dotted and test names."
  (blood-ts-test--require-grammar)
  (with-temp-buffer
    (insert-file-contents (blood-ts-test--fixture "sample.blood"))
    (blood-ts-mode)
    (let ((index (funcall imenu-create-index-function)))
      (should (assoc "Greeter.greet" (cdr (assoc "Fn" index))))
      (should (assoc "Greeter.Plain.greet" (cdr (assoc "Fn" index))))
      (should (assoc "Line.total" (cdr (assoc "Fn" index))))
      (should (assoc "describe" (cdr (assoc "Fn" index))))
      (should (assoc "Line" (cdr (assoc "Struct" index))))
      (should (assoc "Status" (cdr (assoc "Enum" index))))
      (should (assoc "Greeter" (cdr (assoc "Service" index))))
      (should (assoc "Greeter.Plain" (cdr (assoc "Layer" index))))
      (should (assoc "Quiet" (cdr (assoc "Bundle" index))))
      (should (assoc "DEFAULT_PRICE" (cdr (assoc "Const" index))))
      (should (assoc "sample" (cdr (assoc "Namespace" index))))
      (should (assoc "line total and status" (cdr (assoc "Test" index))))
      (should (assoc "greeter service works" (cdr (assoc "Test" index)))))))


;;; Project root detection and LSP contact

(ert-deftest blood-ts-mode-test-project-root-and-try ()
  "Project detection handles workspace precedence and nested Git packages."
  (let* ((tmp (make-temp-file "blood-proj-" t))
         (sub (expand-file-name "pkg/app/src" tmp)))
    (unwind-protect
        (progn
          (make-directory sub t)
          (write-region "Package { name: \"app\" }\n" nil
                        (expand-file-name "pkg/app/package.blood" tmp))
          ;; Without .git or workspace.blood, resolves to pkg/app/.
          (should (equal (file-truename (blood-ts-project-root sub))
                         (file-truename (expand-file-name "pkg/app/" tmp))))
          ;; An ordinary Blood source module named workspace.blood inside src/
          ;; must not hijack root discovery away from pkg/app/package.blood.
          (write-region "namespace app.workspace\npub fn init() {}\n" nil
                        (expand-file-name "workspace.blood" sub))
          (should (equal (file-truename (blood-ts-project-root sub))
                         (file-truename (expand-file-name "pkg/app/" tmp))))
          (let ((proj (blood-ts-mode--project-try sub)))
            (should proj)
            (should (equal (file-truename (cdr proj))
                           (file-truename (expand-file-name "pkg/app/" tmp)))))
          ;; With .git at outer tmp/, nested pkg/app/ still wins over .git.
          (make-directory (expand-file-name ".git" tmp) t)
          (let ((proj (blood-ts-mode--project-try sub)))
            (should proj)
            (should (equal (file-truename (cdr proj))
                           (file-truename (expand-file-name "pkg/app/" tmp)))))
          ;; When a genuine Workspace manifest shares the exact .git root,
          ;; project-root resolves to it and project-try defers to VC (nil).
          (write-region "// Root workspace\nWorkspace { members: [\"pkg/app\"] }\n" nil
                        (expand-file-name "workspace.blood" tmp))
          (should (equal (file-truename (blood-ts-project-root sub))
                         (file-truename (file-name-as-directory tmp))))
          (should-not (blood-ts-mode--project-try sub)))
      (delete-directory tmp t))))

(ert-deftest blood-ts-mode-test-dynamic-lsp-contact ()
  "Eglot contact helper dynamically reflects `blood-ts-mode-lsp-command'."
  (let ((blood-ts-mode-lsp-command '("/opt/blood" "lsp" "--db" "/tmp/db")))
    (should (equal (blood-ts-mode--lsp-contact nil nil)
                   '("/opt/blood" "lsp" "--db" "/tmp/db")))))

(provide 'blood-ts-mode-tests)

;;; blood-ts-mode-tests.el ends here

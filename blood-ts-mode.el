;;; blood-ts-mode.el --- Tree-sitter support for the Blood language  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 GodJeam

;; Author: GodJeam <giuliomapelli2004@gmail.com>
;; Assisted-by: Antigravity:Gemini
;; Maintainer: GodJeam <giuliomapelli2004@gmail.com>
;; Created: 2026-12-22
;; Version: 0.1.1
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages blood tree-sitter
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

;; Major mode for the Blood programming language powered by Emacs's built-in
;; tree-sitter library (`treesit').
;;
;; Blood is early pre-alpha and evolves rapidly; this package tracks the
;; official tree-sitter grammar at:
;;   https://github.com/anomalyco/tree-sitter-blood
;;
;; Features provided by this file:
;; - Four-level syntax highlighting matching Emacs's built-in `*-ts-mode'
;;   conventions (comments, definitions, keywords, types, strings with
;;   interpolation, attributes, operators, delimiters, and manifests).
;; - Tree-sitter indentation for Blood blocks, expressions, match/catch arms,
;;   declarations, multiline member chains, and multiline strings.
;; - Imenu categorization, defun navigation (`C-M-a' / `C-M-e'), and Emacs 30+
;;   outline and `treesit-thing-settings' support.
;; - Passive integration with `eglot' (`blood lsp'), `project.el'
;;   (`workspace.blood' / `package.blood'), and `treesit-auto'.
;;
;; To compile and install the Blood tree-sitter grammar, run:
;;   M-x blood-ts-install-grammar

;;; Code:

(require 'treesit)
(require 'rx)
(require 'seq)

(declare-function treesit-parser-create "treesit.c")
(declare-function treesit-parser-root-node "treesit.c")
(declare-function treesit-node-type "treesit.c")
(declare-function treesit-node-text "treesit.c")
(declare-function treesit-node-start "treesit.c")
(declare-function treesit-node-end "treesit.c")
(declare-function treesit-node-parent "treesit.c")
(declare-function treesit-node-children "treesit.c")
(declare-function treesit-node-field-name "treesit.c")
(declare-function treesit-node-child-by-field-name "treesit.c")
(declare-function treesit-library-abi-version "treesit.c")
(declare-function make-treesit-auto-recipe "treesit-auto")
(declare-function treesit-auto-recipe-lang "treesit-auto")
(declare-function blood-ts-transient "blood-ts-transient")
(declare-function blood-ts-test "blood-ts-cli")
(declare-function blood-ts-test-file "blood-ts-cli")
(declare-function blood-ts-test-at-point "blood-ts-cli")
(declare-function blood-ts-check "blood-ts-cli")
(declare-function blood-ts-lint "blood-ts-cli")
(declare-function blood-ts-build "blood-ts-cli")
(declare-function blood-ts-run "blood-ts-cli")
(declare-function blood-ts-show-docs "blood-ts-cli")
(declare-function blood-ts-show-callers "blood-ts-cli")
(declare-function blood-ts-map "blood-ts-cli")
(declare-function blood-ts-guide "blood-ts-cli")

(defvar eglot-server-programs)
(defvar project-find-functions)
(defvar treesit-auto-recipe-list)
(defvar treesit-auto-langs)
(defvar treesit-outline-predicate)
(defvar treesit-thing-settings)


;;; Customization

(defgroup blood-ts nil
  "Major mode for editing Blood code using tree-sitter."
  :group 'languages
  :prefix "blood-ts-")

(defcustom blood-ts-mode-indent-offset 4
  "Number of spaces for each indentation step in `blood-ts-mode'."
  :type 'natnum
  :safe #'natnump
  :group 'blood-ts)

(defcustom blood-ts-mode-grammar-url
  "https://github.com/anomalyco/tree-sitter-blood"
  "Git repository URL for the Blood tree-sitter grammar."
  :type 'string
  :group 'blood-ts)

(defcustom blood-ts-mode-grammar-revision "main"
  "Git branch or tag of the Blood tree-sitter grammar to install.
Passed to `treesit-language-source-alist' (which uses `git clone -b',
so it must be a branch or tag name rather than a raw commit SHA)."
  :type 'string
  :group 'blood-ts)

(defconst blood-ts-mode-tested-grammar-commit
  "53868306130cb4039580b2d12bf9d57684f93ab8"
  "Commit SHA of `anomalyco/tree-sitter-blood' tested with this release.")

(defcustom blood-ts-mode-lsp-command '("blood" "lsp")
  "Command list used by Eglot to start the Blood language server."
  :type '(repeat string)
  :group 'blood-ts)

(defconst blood-ts-mode--min-grammar-abi 15
  "Minimum tree-sitter ABI version required by `anomalyco/tree-sitter-blood'.")


;;; Grammar management

(defun blood-ts-mode--grammar-source ()
  "Return the `treesit-language-source-alist' entry for Blood."
  `(blood ,blood-ts-mode-grammar-url ,blood-ts-mode-grammar-revision "src"))

;;;###autoload
(defun blood-ts-install-grammar ()
  "Install or rebuild the Blood tree-sitter grammar.
Checks that Emacs's `libtree-sitter' supports the ABI required by
`anomalyco/tree-sitter-blood' before invoking
`treesit-install-language-grammar'."
  (interactive)
  (unless (and (fboundp 'treesit-available-p) (treesit-available-p))
    (user-error "This Emacs was not built with tree-sitter support"))
  (when (fboundp 'treesit-library-abi-version)
    (let ((abi (treesit-library-abi-version)))
      (when (< abi blood-ts-mode--min-grammar-abi)
        (user-error
         "Blood's pre-generated grammar requires tree-sitter ABI %d, but this Emacs has ABI %d (upgrade libtree-sitter >= 0.25)"
         blood-ts-mode--min-grammar-abi abi))))
  (let ((treesit-language-source-alist
         (cons (blood-ts-mode--grammar-source)
               (assq-delete-all 'blood (copy-alist treesit-language-source-alist)))))
    (treesit-install-language-grammar 'blood)))


;;; Syntax table

(defvar blood-ts-mode--syntax-table
  (let ((table (make-syntax-table)))
    ;; Blood only supports `//' and `///' line comments (`/* */' is refused).
    (modify-syntax-entry ?/ ". 12" table)
    (modify-syntax-entry ?\n ">" table)
    ;; Strings and ASCII character literals (`'\n'', `','').
    (modify-syntax-entry ?\" "\"" table)
    (modify-syntax-entry ?' "\"" table)
    (modify-syntax-entry ?\\ "\\" table)
    ;; Operators and punctuation.
    (modify-syntax-entry ?+ "." table)
    (modify-syntax-entry ?- "." table)
    (modify-syntax-entry ?= "." table)
    (modify-syntax-entry ?% "." table)
    (modify-syntax-entry ?& "." table)
    (modify-syntax-entry ?| "." table)
    (modify-syntax-entry ?^ "." table)
    (modify-syntax-entry ?! "." table)
    (modify-syntax-entry ?~ "." table)
    (modify-syntax-entry ?< "." table)
    (modify-syntax-entry ?> "." table)
    (modify-syntax-entry ?* "." table)
    (modify-syntax-entry ?? "." table)
    (modify-syntax-entry ?. "." table)
    (modify-syntax-entry ?: "." table)
    (modify-syntax-entry ?@ "'" table)
    (modify-syntax-entry ?_ "_" table)
    table)
  "Syntax table for `blood-ts-mode'.")

(defun blood-ts-mode--syntax-propertize (beg end)
  "Apply syntax properties to raw and block strings between BEG and END.
Marks interior quotes and backslashes as punctuation and bounds each token
with generic string fences so `syntax-ppss', `show-paren-mode', and
`rainbow-delimiters-mode' stay synchronized across `r#\"...\"#' and
`\"\"\"...\"\"\"' strings."
  (when (treesit-parser-list)
    (let* ((root (treesit-parser-root-node (car (treesit-parser-list))))
           (nodes (treesit-query-capture
                   root '([(raw_string) (block_string)] @str) beg end t)))
      (dolist (node nodes)
        (let ((s (treesit-node-start node))
              (e (treesit-node-end node)))
          (when (> (- e s) 1)
            (let ((open (max s beg))
                  (close (min e end)))
              (when (< open close)
                (put-text-property open close
                                   'syntax-table (string-to-syntax "."))))
            (when (and (>= s beg) (< s end))
              (put-text-property s (1+ s)
                                 'syntax-table (string-to-syntax "|")))
            (when (and (> e beg) (<= e end))
              (put-text-property (1- e) e
                                 'syntax-table (string-to-syntax "|")))))))))


;;; Font-lock

(defvar blood-ts-mode--keywords
  '("namespace" "struct" "enum" "const" "test" "prop"
    "trait" "impl" "type" "service" "shareable" "extern"
    "default" "layer" "bundle" "linear" "dyn"
    "requires" "ensures" "needs" "fails" "where"
    "let" "mut" "move" "view" "is" "in" "from"
    "catch" "provide" "defer" "errdefer" "fn"
    "if" "else" "match" "loop" "while" "for"
    "continue" "return" "break" "try" "assert" "fail"
    "scope" "fork" "all" "race" "race_ok" "with_timeout")
  "Blood language keywords for tree-sitter font-locking.")

(defvar blood-ts-mode--operators
  '("+" "-" "*" "/" "%" "&" "|" "^" "!" "~"
    ".." "..=" "..." "->" "=>"
    "==" "!=" "<=" ">=" "<<" ">>" "&&" "||" "??"
    "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>="
    "=" "<" ">" "?")
  "Blood operators for tree-sitter font-locking.")

(defun blood-ts-mode--fontify-interpolation (node override start end &rest _)
  "Fontify `${' and `}' delimiters of interpolation NODE.
OVERRIDE, START, and END are passed to `treesit-fontify-with-override'."
  (let ((beg (treesit-node-start node))
        (fin (treesit-node-end node)))
    (when (<= (+ beg 2) fin)
      (treesit-fontify-with-override
       beg (+ beg 2) 'font-lock-escape-face override start end)
      (treesit-fontify-with-override
       (1- fin) fin 'font-lock-escape-face override start end))))

(defun blood-ts-mode--name-children (node)
  "Return all named children of NODE with field name \"name\"."
  (seq-filter (lambda (child)
                (equal (treesit-node-field-name child) "name"))
              (treesit-node-children node t)))

(defun blood-ts-mode--fontify-name-children (node face override start end)
  "Fontify all `name' children of NODE with FACE.
OVERRIDE, START, and END are passed to `treesit-fontify-with-override'."
  (dolist (part (blood-ts-mode--name-children node))
    (treesit-fontify-with-override
     (treesit-node-start part) (treesit-node-end part)
     face override start end)))

(defun blood-ts-mode--fontify-fn-name (node override start end &rest _)
  "Fontify the dotted name segments of `fn_item' NODE.
Leading companion segments receive `font-lock-type-face' and the final
function name segment receives `font-lock-function-name-face'.
OVERRIDE, START, and END are passed to `treesit-fontify-with-override'."
  (let ((parts (blood-ts-mode--name-children node)))
    (while parts
      (let* ((part (car parts))
             (face (if (cdr parts)
                       'font-lock-type-face
                     'font-lock-function-name-face)))
        (treesit-fontify-with-override
         (treesit-node-start part) (treesit-node-end part)
         face override start end))
      (setq parts (cdr parts)))))

(defun blood-ts-mode--fontify-type-def-name (node override start end &rest _)
  "Fontify all dotted name segments of type/service/layer item NODE.
OVERRIDE, START, and END are passed to `treesit-fontify-with-override'."
  (blood-ts-mode--fontify-name-children
   node 'font-lock-type-face override start end))

(defun blood-ts-mode--fontify-const-name (node override start end &rest _)
  "Fontify all dotted name segments of `const_item' NODE.
OVERRIDE, START, and END are passed to `treesit-fontify-with-override'."
  (blood-ts-mode--fontify-name-children
   node 'font-lock-constant-face override start end))

(defvar blood-ts-mode--font-lock-settings
  (treesit-font-lock-rules
   :language 'blood
   :feature 'comment
   '((doc_comment) @font-lock-doc-face
     (line_comment) @font-lock-comment-face
     (shebang) @font-lock-comment-face)

   :language 'blood
   :feature 'definition
   '((fn_item) @blood-ts-mode--fontify-fn-name
     ([(struct_item) (enum_item) (trait_item) (type_item)
       (service_item) (layer_item) (bundle_item)])
     @blood-ts-mode--fontify-type-def-name
     (const_item) @blood-ts-mode--fontify-const-name
     (namespace_item [(identifier) (raw_identifier)] @font-lock-constant-face))

   :language 'blood
   :feature 'keyword
   `((visibility) @font-lock-keyword-face
     (quote_open) @font-lock-keyword-face
     [,@blood-ts-mode--keywords] @font-lock-keyword-face)

   :language 'blood
   :feature 'string
   '((string "\"" @font-lock-string-face)
     (string_content) @font-lock-string-face
     (string_dollar_raw) @font-lock-string-face
     (raw_string) @font-lock-string-face
     (block_string) @font-lock-string-face
     (bytes_string) @font-lock-string-face
     (c_string) @font-lock-string-face
     (char) @font-lock-string-face)

   :language 'blood
   :feature 'type
   '((scalar_type) @font-lock-builtin-face
     (self_type) @font-lock-builtin-face
     ((type_segment (identifier) @font-lock-builtin-face)
      (:match "\\`\\(?:simd\\|buf\\)\\'" @font-lock-builtin-face))
     (type_path) @font-lock-type-face
     (type_parameter name: [(identifier) (raw_identifier)] @font-lock-type-face)
     (manifest_item ["Package" "Workspace"] @font-lock-type-face))

   :language 'blood
   :feature 'attribute
   '((attribute) @font-lock-preprocessor-face
     (pin) @font-lock-preprocessor-face)

   :language 'blood
   :feature 'escape-sequence
   :override t
   '((escape_sequence) @font-lock-escape-face
     (string_dollar) @font-lock-escape-face
     (interpolation_name) @font-lock-variable-use-face
     (interpolation_expression) @blood-ts-mode--fontify-interpolation
     (dollar_hole) @font-lock-preprocessor-face)

   :language 'blood
   :feature 'number
   '((number) @font-lock-number-face)

   :language 'blood
   :feature 'constant
   '((boolean) @font-lock-constant-face
     (implicit_variant) @font-lock-constant-face
     (variant name: [(identifier) (raw_identifier)] @font-lock-constant-face)
     (construct_expr
      (path (path_segment [(identifier) (raw_identifier)] @font-lock-type-face)))
     (construct_expr
      (member_expr property: [(identifier) (raw_identifier)] @font-lock-type-face)))

   :language 'blood
   :feature 'function
   '((call_expr
      function: (primary (path (path_segment [(identifier) (raw_identifier)] @font-lock-function-call-face))))
     (call_expr
      function: (member_expr property: [(identifier) (raw_identifier)] @font-lock-function-call-face))
     (generic_call_expr
      function: (primary (path (path_segment [(identifier) (raw_identifier)] @font-lock-function-call-face))))
     (generic_call_expr
      function: (member_expr property: [(identifier) (raw_identifier)] @font-lock-function-call-face)))

   :language 'blood
   :feature 'property
   '((field name: [(identifier) (raw_identifier)] @font-lock-property-name-face)
     (field_initializer name: [(identifier) (raw_identifier)] @font-lock-property-use-face)
     (member_expr property: [(identifier) (raw_identifier)] @font-lock-property-use-face))

   :language 'blood
   :feature 'variable
   '((self) @font-lock-builtin-face
     (parameter name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (closure_parameter name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (block_params name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (loop_state name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (let_member name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (raw_identifier) @font-lock-variable-use-face)

   :language 'blood
   :feature 'bracket
   '((["(" ")" "[" "]" "{" "}"]) @font-lock-bracket-face)

   :language 'blood
   :feature 'delimiter
   '((["," ";" ":" "::" "."]) @font-lock-delimiter-face)

   :language 'blood
   :feature 'operator
   `([,@blood-ts-mode--operators] @font-lock-operator-face)

   :language 'blood
   :feature 'error
   :override t
   '((ERROR) @font-lock-warning-face))
  "Tree-sitter font-lock settings for `blood-ts-mode'.")

(defvar blood-ts-mode--font-lock-feature-list
  '((comment definition)
    (keyword string type)
    (attribute constant escape-sequence number)
    (bracket delimiter error function operator property variable))
  "Four-level font-lock feature list for `blood-ts-mode'.")


;;; Indentation

(defconst blood-ts-mode--indent-containers
  (rx bos
      (or "block" "match_expr" "struct_item" "enum_item" "variant"
          "service_item" "layer_item" "bundle_item" "trait_item" "impl_item"
          "construct_expr" "manifest_item" "brace_list"
          "try_expr" "catch_expr" "all_expr" "race_expr" "provide_expr"
          "list_expr" "map_literal" "repeat_expr" "comprehension"
          "parameters" "type_parameters" "type_arguments"
          "call_expr" "generic_call_expr" "tuple_expr" "tuple_type"
          "attribute" "loop_expr" "continue_expr"
          "with_timeout_expr" "scope_expr")
      eos)
  "Regexp matching tree-sitter container nodes whose children are indented.")

(defun blood-ts-mode--in-multiline-string-p (node parent bol &rest _)
  "Return non-nil when BOL lies on a continuation line inside a string.
Checks both NODE and PARENT because `treesit-simple-indent' passes nil as
NODE and the string token as PARENT on interior lines of a leaf string."
  (let ((target (or (and node
                         (member (treesit-node-type node)
                                 '("block_string" "raw_string"))
                         node)
                    (and parent
                         (member (treesit-node-type parent)
                                 '("block_string" "raw_string"))
                         parent))))
    (and target (> bol (treesit-node-start target)))))

(defvar blood-ts-mode--indent-rules
  `((blood
     ;; Never alter indentation of continuation lines inside `"""' or raw strings.
     (blood-ts-mode--in-multiline-string-p no-indent 0)

     ;; Top-level declarations and comments sit at column 0.
     ((parent-is "\\`source_file\\'") column-0 0)

     ;; Closing delimiters align with the opening line.
     ((node-is "\\`[])}>]\\'") parent-bol 0)

     ;; Standalone `else' and `catch' align with their opening expression.
     ((node-is "\\`\\(?:else\\|catch\\)\\'") parent-bol 0)

     ;; A block starting on its own line aligns with its owning construct.
     ((and (node-is "\\`block\\'")
           (parent-is "\\`\\(?:fn_item\\|test_item\\|if_expr\\|while_expr\\|for_expr\\|loop_expr\\|provide_expr\\|scope_expr\\|fork_expr\\|with_timeout_expr\\|try_expr\\|quote_expr\\)\\'"))
      parent-bol 0)

     ;; Signature clauses (`needs', `fails', `where', `requires', `ensures', `from')
     ;; wrapped onto continuation lines indent one level under the header.
     ((node-is "\\`\\(?:needs\\|fails\\|where\\|requires\\|ensures\\|from\\)_clause\\'")
      parent-bol blood-ts-mode-indent-offset)

     ;; Chained member calls on continuation lines stay flat at one indent level.
     ((and (node-is "\\`\\.\\'")
           (parent-is "\\`\\(?:member\\|applied_member\\)_expr\\'"))
      standalone-parent blood-ts-mode-indent-offset)

     ;; Children of braced, bracketed, and parenthesized containers.
     ((parent-is ,blood-ts-mode--indent-containers)
      parent-bol blood-ts-mode-indent-offset)

     ;; Wrapped arm bodies, bindings, and binary expressions.
     ((parent-is "\\`\\(?:match_arm\\|catch_arm\\|let_statement\\|let_member\\|const_item\\|type_item\\|assignment_expr\\|binary_expr\\|field_initializer\\|field\\|parameter\\)\\'")
      parent-bol blood-ts-mode-indent-offset)

     ;; Blank / incomplete lines while typing inside a container.
     (no-node parent-bol blood-ts-mode-indent-offset)))
  "Tree-sitter indentation rules for `blood-ts-mode'.")


;;; Navigation, Imenu, and Outline

(defconst blood-ts-mode--defun-type-regexp
  (rx bos
      (or "fn_item" "test_item" "struct_item" "enum_item"
          "trait_item" "impl_item" "service_item" "layer_item"
          "bundle_item" "type_item" "const_item" "namespace_item")
      eos)
  "Regexp matching top-level Blood definition node types.")

(defun blood-ts-mode--node-bare-path (node)
  "Return the dotted name across all `name' field children of NODE."
  (let ((parts (blood-ts-mode--name-children node)))
    (when parts
      (mapconcat (lambda (child) (treesit-node-text child t))
                 parts "."))))

(defun blood-ts-mode--unquote-string (text)
  "Strip surrounding double quotes from TEXT when present."
  (if (and (>= (length text) 2)
           (eq (aref text 0) ?\")
           (eq (aref text (1- (length text))) ?\"))
      (substring text 1 -1)
    text))

(defun blood-ts-mode--defun-name (node)
  "Return the human-readable name of Blood definition NODE."
  (pcase (treesit-node-type node)
    ("fn_item"
     (when-let* ((own (blood-ts-mode--node-bare-path node)))
       (let* ((parent (treesit-node-parent node))
              (owner (and parent
                          (member (treesit-node-type parent)
                                  '("service_item" "layer_item"
                                    "trait_item" "impl_item"))
                          (blood-ts-mode--defun-name parent))))
         (if (and owner (not (string-prefix-p (concat owner ".") own)))
             (format "%s.%s" owner own)
           own))))
    ("test_item"
     (when-let* ((name-node (treesit-node-child-by-field-name node "name")))
       (blood-ts-mode--unquote-string (treesit-node-text name-node t))))
    ("impl_item"
     (let ((trait (treesit-node-child-by-field-name node "trait"))
           (type  (treesit-node-child-by-field-name node "type")))
       (cond
        ((and trait type)
         (format "%s for %s"
                 (treesit-node-text trait t)
                 (treesit-node-text type t)))
        (trait (treesit-node-text trait t))
        (type  (treesit-node-text type t)))))
    ("namespace_item"
     (let ((parts (seq-filter
                   (lambda (child)
                     (member (treesit-node-type child)
                             '("identifier" "raw_identifier")))
                   (treesit-node-children node t))))
       (when parts
         (mapconcat (lambda (child) (treesit-node-text child t))
                    parts "."))))
    (_
     (or (blood-ts-mode--node-bare-path node)
         (when-let* ((name-node (treesit-node-child-by-field-name node "name")))
           (treesit-node-text name-node t))))))

(defvar blood-ts-mode--imenu-settings
  `(("Fn"        "\\`fn_item\\'"        nil nil)
    ("Test"      "\\`test_item\\'"      nil nil)
    ("Struct"    "\\`struct_item\\'"    nil nil)
    ("Enum"      "\\`enum_item\\'"      nil nil)
    ("Trait"     "\\`trait_item\\'"     nil nil)
    ("Impl"      "\\`impl_item\\'"      nil nil)
    ("Service"   "\\`service_item\\'"   nil nil)
    ("Layer"     "\\`layer_item\\'"     nil nil)
    ("Bundle"    "\\`bundle_item\\'"    nil nil)
    ("Type"      "\\`type_item\\'"      nil nil)
    ("Const"     "\\`const_item\\'"     nil nil)
    ("Namespace" "\\`namespace_item\\'" nil nil))
  "Imenu categorization rules for `blood-ts-mode'.")

(defconst blood-ts-mode--thing-settings
  `((blood
     (sexp (not ,(rx bos (or "{" "}" "[" "]" "(" ")" "," ";") eos)))
     (list ,(rx bos (or "block" "list_expr" "tuple_expr" "tuple_type"
                        "parameters" "type_parameters" "type_arguments"
                        "construct_expr" "brace_list" "match_expr")
                eos))
     (sentence ,(rx bos (or "statement" "let_statement" "defer_statement"
                            "match_arm" "catch_arm" "field" "variant")
                    eos))
     (text ,(rx bos (or "line_comment" "doc_comment" "string"
                        "raw_string" "block_string")
                eos))))
  "Tree-sitter `treesit-thing-settings' for `blood-ts-mode' (Emacs 30+).")


;;; Project detection and LSP helpers

(defun blood-ts-mode--workspace-manifest-p (file)
  "Return non-nil if FILE is a Blood `Workspace { ... }' manifest.
Blood allows ordinary source modules named `workspace.blood' inside a
package; only files whose first non-comment token starts a `Workspace'
manifest define a workspace root."
  (and (file-regular-p file)
       (file-readable-p file)
       (with-temp-buffer
         (insert-file-contents file nil 0 4096)
         (goto-char (point-min))
         (while (or (looking-at "[ \t\r\n]+")
                    (looking-at "//[^\n]*\n?")
                    (looking-at "#![^\n]*\n?"))
           (goto-char (match-end 0)))
         (looking-at "Workspace[ \t\r\n]*{"))))

(defun blood-ts-project-root (&optional dir)
  "Return the enclosing Blood workspace or package root for DIR, or nil.
Prefers a genuine `Workspace { ... }' `workspace.blood' manifest over
`package.blood' so multi-package workspaces resolve to the workspace root
while ordinary source files named `workspace.blood' are ignored."
  (let ((start (or dir default-directory)))
    (when-let* ((root
                 (or (locate-dominating-file
                      start
                      (lambda (d)
                        (blood-ts-mode--workspace-manifest-p
                         (expand-file-name "workspace.blood" d))))
                     (locate-dominating-file start "package.blood"))))
      (file-name-as-directory (expand-file-name root)))))

(defun blood-ts-mode--project-try (dir)
  "Find the enclosing Blood project for `project-find-functions' at DIR.
When a Git repository shares the exact Blood root, returns nil so
`project-try-vc' handles it with full VC integration; when a Blood package
is nested inside an unrelated Git repository (or has no Git repository at
all), returns a transient project rooted at the Blood manifest so Eglot and
`blood lsp' discover `package.blood' reliably."
  (when-let* ((root (blood-ts-project-root dir)))
    (let ((git-root (locate-dominating-file dir ".git")))
      (unless (and git-root (file-equal-p root git-root))
        (cons 'transient root)))))

(defun blood-ts-mode--lsp-contact (&rest _)
  "Return the Eglot server command from `blood-ts-mode-lsp-command'."
  blood-ts-mode-lsp-command)


;;; Keymap

(autoload 'blood-ts-transient "blood-ts-transient" nil t)
(autoload 'blood-ts-test "blood-ts-cli" nil t)
(autoload 'blood-ts-test-file "blood-ts-cli" nil t)
(autoload 'blood-ts-test-at-point "blood-ts-cli" nil t)
(autoload 'blood-ts-test-failed "blood-ts-cli" nil t)
(autoload 'blood-ts-check "blood-ts-cli" nil t)
(autoload 'blood-ts-lint "blood-ts-cli" nil t)
(autoload 'blood-ts-lint-fix "blood-ts-cli" nil t)
(autoload 'blood-ts-build "blood-ts-cli" nil t)
(autoload 'blood-ts-run "blood-ts-cli" nil t)
(autoload 'blood-ts-new "blood-ts-cli" nil t)
(autoload 'blood-ts-show-docs "blood-ts-cli" nil t)
(autoload 'blood-ts-show-callers "blood-ts-cli" nil t)
(autoload 'blood-ts-map "blood-ts-cli" nil t)
(autoload 'blood-ts-guide "blood-ts-cli" nil t)

(defvar-keymap blood-ts-mode-map
  :doc "Keymap for `blood-ts-mode'."
  :parent prog-mode-map
  "C-c C-c" #'blood-ts-transient
  "C-c C-t" #'blood-ts-test-at-point
  "C-c C-f" #'blood-ts-test-file
  "C-c C-a" #'blood-ts-test
  "C-c C-k" #'blood-ts-check
  "C-c C-l" #'blood-ts-lint
  "C-c C-b" #'blood-ts-build
  "C-c C-r" #'blood-ts-run
  "C-c C-d" #'blood-ts-show-docs
  "C-c C-u" #'blood-ts-show-callers
  "C-c C-m" #'blood-ts-map
  "C-c C-g" #'blood-ts-guide)


;;; Major mode

;;;###autoload
(define-derived-mode blood-ts-mode prog-mode "Blood"
  "Major mode for editing Blood source files, powered by tree-sitter.

\\{blood-ts-mode-map}"
  :group 'blood-ts
  :syntax-table blood-ts-mode--syntax-table

  ;; Comments (`//' and `///' only; Blood rejects `/* */').
  (setq-local comment-start "// "
              comment-end ""
              comment-start-skip "//+\\s-*"
              comment-multi-line nil
              comment-line-break-function #'comment-indent-new-line
              adaptive-fill-regexp "[ \t]*///?[ \t]*"
              paragraph-start (concat "\\s-*\\(?:///\\s-*\\)?$\\|" page-delimiter)
              paragraph-separate paragraph-start)

  ;; Whitespace & electric indentation.
  (setq-local indent-tabs-mode nil
              tab-width blood-ts-mode-indent-offset
              electric-indent-chars
              (append "{}()[]," electric-indent-chars))

  ;; Ensure the Blood grammar source is registered.
  (unless (assq 'blood treesit-language-source-alist)
    (add-to-list 'treesit-language-source-alist
                 (blood-ts-mode--grammar-source)))

  (if (treesit-ready-p 'blood t)
      (progn
        (treesit-parser-create 'blood)

        ;; Syntax propertization for raw and block strings.
        (setq-local syntax-propertize-function
                    #'blood-ts-mode--syntax-propertize)

        ;; Font-lock.
        (setq-local treesit-font-lock-settings
                    blood-ts-mode--font-lock-settings)
        (setq-local treesit-font-lock-feature-list
                    blood-ts-mode--font-lock-feature-list)

        ;; Indentation.
        (setq-local treesit-simple-indent-rules
                    blood-ts-mode--indent-rules)

        ;; Navigation and Imenu.
        (setq-local treesit-defun-type-regexp
                    blood-ts-mode--defun-type-regexp)
        (setq-local treesit-defun-name-function
                    #'blood-ts-mode--defun-name)
        (setq-local treesit-simple-imenu-settings
                    blood-ts-mode--imenu-settings)

        ;; Emacs 30+ outline and structured thing navigation.
        (when (boundp 'treesit-outline-predicate)
          (setq-local treesit-outline-predicate
                      blood-ts-mode--defun-type-regexp))
        (when (boundp 'treesit-thing-settings)
          (setq-local treesit-thing-settings
                      blood-ts-mode--thing-settings))

        (treesit-major-mode-setup))
    (message
     "Blood tree-sitter grammar is not installed; run M-x blood-ts-install-grammar")))


;;; Passive integrations

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.blood\\'" . blood-ts-mode))

(with-eval-after-load 'eglot
  (unless (assq 'blood-ts-mode eglot-server-programs)
    (add-to-list 'eglot-server-programs
                 '(blood-ts-mode . blood-ts-mode--lsp-contact))))

(add-hook 'project-find-functions #'blood-ts-mode--project-try -10)

(with-eval-after-load 'treesit-auto
  (when (fboundp 'make-treesit-auto-recipe)
    (unless (seq-some (lambda (r)
                        (and (fboundp 'treesit-auto-recipe-lang)
                             (eq (treesit-auto-recipe-lang r) 'blood)))
                      treesit-auto-recipe-list)
      (add-to-list 'treesit-auto-recipe-list
                   (make-treesit-auto-recipe
                    :lang 'blood
                    :ts-mode 'blood-ts-mode
                    :url blood-ts-mode-grammar-url
                    :revision blood-ts-mode-grammar-revision
                    :source-dir "src"
                    :ext "\\.blood\\'")))
    (add-to-list 'treesit-auto-langs 'blood)))

(provide 'blood-ts-mode)

;;; blood-ts-mode.el ends here

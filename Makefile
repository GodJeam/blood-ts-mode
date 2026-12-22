EMACS ?= emacs
BATCH = $(EMACS) -Q --batch -L . -L test

PKG_FILES  = blood-ts-mode.el blood-ts-cli.el blood-ts-transient.el
TEST_FILES = test/blood-ts-test-helper.el test/blood-ts-mode-tests.el test/blood-ts-cli-tests.el
ALL_EL     = $(PKG_FILES) $(TEST_FILES)
CACHE_DIR = .cache

.PHONY: all check compile checkdoc test grammar lint clean

all: check

check: compile checkdoc test

compile:
	@$(BATCH) --eval '(progn (setq byte-compile-error-on-warn t) (dolist (f (quote ($(foreach f,$(ALL_EL),"$(f)" )))) (unless (byte-compile-file f) (kill-emacs 1))))'
	@rm -f *.elc test/*.elc

checkdoc:
	@$(BATCH) --eval '(progn (require (quote checkdoc)) (let ((checkdoc-diagnostic-buffer "*Warnings*")) (dolist (f (quote ($(foreach f,$(PKG_FILES),"$(f)" )))) (checkdoc-file f)) (when (get-buffer "*Warnings*") (with-current-buffer "*Warnings*" (let ((txt (string-trim (buffer-string)))) (when (> (length txt) 0) (princ txt) (terpri) (kill-emacs 1)))))) (princ "checkdoc: clean\n"))'

test:
	@$(BATCH) \
	  --eval '(when (and (boundp (quote treesit-extra-load-path)) (file-directory-p "$(CURDIR)/$(CACHE_DIR)/tree-sitter")) (add-to-list (quote treesit-extra-load-path) "$(CURDIR)/$(CACHE_DIR)/tree-sitter"))' \
	  --eval '(when (and (boundp (quote treesit-extra-load-path)) (file-directory-p (expand-file-name "~/.config/emacs/tree-sitter"))) (add-to-list (quote treesit-extra-load-path) (expand-file-name "~/.config/emacs/tree-sitter")))' \
	  -l test/blood-ts-mode-tests.el \
	  -l test/blood-ts-cli-tests.el \
	  -f ert-run-tests-batch-and-exit

grammar:
	@mkdir -p $(CACHE_DIR)/tree-sitter
	@$(BATCH) -l blood-ts-mode --eval '(let ((treesit-language-source-alist (list (blood-ts-mode--grammar-source)))) (treesit-install-language-grammar (quote blood) "$(CURDIR)/$(CACHE_DIR)/tree-sitter"))'

lint:
	@mkdir -p $(CACHE_DIR)/elpa
	@$(BATCH) --eval '(progn (require (quote package)) (setq package-user-dir "$(CURDIR)/$(CACHE_DIR)/elpa") (setq package-archives (quote (("melpa" . "https://melpa.org/packages/") ("gnu" . "https://elpa.gnu.org/packages/")))) (package-initialize) (unless (package-installed-p (quote package-lint)) (package-refresh-contents) (package-install (quote package-lint))) (require (quote package-lint)) (setq package-lint-main-file "$(CURDIR)/blood-ts-mode.el") (let ((has-error nil)) (dolist (f (quote ($(foreach f,$(PKG_FILES),"$(CURDIR)/$(f)" )))) (with-current-buffer (find-file-noselect f) (dolist (e (package-lint-buffer)) (when (eq (nth 2 e) (quote error)) (setq has-error t)) (princ (format "%s:%d:%d: [%s] %s\n" (file-name-nondirectory f) (nth 0 e) (nth 1 e) (nth 2 e) (nth 3 e)))))) (when has-error (kill-emacs 1)) (princ "package-lint: 0 errors\n")))'

clean:
	@rm -rf *.elc test/*.elc $(CACHE_DIR) test/fixtures/.blood

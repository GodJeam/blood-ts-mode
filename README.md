# blood-ts-mode

Tree-sitter major mode, Eglot LSP wiring, and toolchain workflow for the [Blood](https://github.com/anomalyco/blood) programming language in GNU Emacs.

> [!WARNING]
> **Pre-alpha:** [Blood](https://github.com/anomalyco/blood) is early pre-alpha with no backward compatibility before 1.0, and this package shares the same pre-alpha status (`0.x`). Breaking changes in Blood's syntax, grammar, or CLI may require updates here.

## Tested Against

| Component | Version / Revision |
|---|---|
| Blood toolchain | `v0.0.23` |
| Tree-sitter grammar | [`anomalyco/tree-sitter-blood`](https://github.com/anomalyco/tree-sitter-blood) @ `53868306130c` (ABI 15) |
| GNU Emacs | `29.1+` (tested on `30.2`, `libtree-sitter` ABI 15) |
| External Elisp deps | **None** (uses built-in `treesit`, `eglot`, `project`, `compile`, `transient`) |

## Feature Matrix

| Capability | Source | Notes |
|---|---|---|
| Syntax highlighting (4 levels) | `blood-ts-mode.el` (Tree-sitter) | Dotted names (`Line.total`, `Greeter.Plain`), `$var` / `${expr}` interpolation, `@derive`, `r#raw`, `service`/`layer`/`bundle`/`provide`, `package.blood` & `workspace.blood` manifests |
| Indentation | `blood-ts-mode.el` (Tree-sitter) | 4-space offset, blocks, `match`/`catch`, `needs`/`fails` clauses, chained `.method()`, preserves multiline `"""` / `r#"..."#` |
| Imenu, Defun, Outline | `blood-ts-mode.el` (Tree-sitter) | Categorized Imenu (`Fn`, `Test`, `Struct`, `Enum`, `Trait`, `Impl`, `Service`, `Layer`, `Bundle`, `Type`, `Const`, `Namespace`), `C-M-a`/`C-M-e`, Emacs 30+ `outline` & `treesit-thing-settings` |
| Project root detection | `blood-ts-mode.el` (`project.el`) | Resolves `workspace.blood` (preferred) and `package.blood`, including packages nested inside unrelated Git repos |
| Diagnostics, Hover, Go-to-Def, Symbols | `blood lsp` via `eglot` | Registered automatically in `eglot-server-programs`; `blood lsp` does not implement completion, references, rename, code actions, or formatting yet |
| Test / Check / Lint / Build / Run | `blood-ts-cli.el` | `blood-ts-compilation-mode` with ANSI colors & clickable errors, `blood-ts-test-at-point`, `blood-ts-lint-fix`, `blood-ts-new` |
| Docs, Callers, Signatures, Guide | `blood-ts-cli.el` | `blood-ts-show-docs` (auto-qualifies with active `namespace`), `blood-ts-show-callers` (clickable!), `blood-ts-map`, `blood-ts-guide` |
| Interactive menu | `blood-ts-transient.el` | Magit-style Transient dispatcher (`C-c C-c`) using Emacs's built-in `transient` |
| Non-Eglot Flymake | `blood-ts-cli.el` (opt-in) | `blood-ts-flymake-check` yields automatically when Eglot manages the buffer |

## Requirements

1. **GNU Emacs 29.1+** built with Tree-sitter support (`(treesit-available-p)` returns `t`).
2. **`libtree-sitter` >= 0.25 (ABI 15)**, because `anomalyco/tree-sitter-blood` publishes ABI 15 parser artifacts. Check your Emacs ABI with:
   ```elisp
   (treesit-library-abi-version) ; should be >= 15
   ```
3. A **C compiler** (`cc`, `clang`, or `gcc`) to compile the grammar once via `M-x blood-ts-install-grammar`.
4. The **[Blood toolchain](https://github.com/anomalyco/blood#get-started)** (`blood` on `PATH`, plus Clang 16+ for native builds).

## Installation

### Emacs 30+ (`use-package` with built-in `:vc`)

```elisp
(use-package blood-ts-mode
  :vc (:url "https://github.com/GodJeam/blood-ts-mode" :rev :newest)
  :mode "\\.blood\\'")
```

### Local checkout

```elisp
(use-package blood-ts-mode
  :ensure nil
  :load-path "~/Workspace/blood-ts-mode"
  :mode "\\.blood\\'")
```

### `straight.el`

```elisp
(use-package blood-ts-mode
  :straight (:host github :repo "GodJeam/blood-ts-mode")
  :mode "\\.blood\\'")
```

### Install the Tree-sitter Grammar

Run once inside Emacs:

```text
M-x blood-ts-install-grammar
```

This checks your `libtree-sitter` ABI version, clones `anomalyco/tree-sitter-blood`, compiles `libtree-sitter-blood.so`/`.dylib`, and installs it into Emacs's `tree-sitter/` directory.

## Configuration Recipes

`blood-ts-mode` registers `eglot-server-programs`, `project-find-functions`, and `treesit-auto` passively without forcing any personal preferences. Pick the integrations you use:

### Eglot (`blood lsp`)

```elisp
(add-hook 'blood-ts-mode-hook #'eglot-ensure)
```

> **Tip for Corfu / `cape` users:** Because `blood lsp` does not yet implement `textDocument/completion`, consider keeping `cape-dabbrev` in your buffer-local `completion-at-point-functions` when `(derived-mode-p 'blood-ts-mode)` so in-buffer symbol completion continues working alongside Eglot.

### Personal Transient shortcut (`which-key`)

```elisp
(use-package blood-ts-mode
  :mode "\\.blood\\'"
  :bind (:map blood-ts-mode-map
         ("C-c b" . blood-ts-transient)))
```

### `nerd-icons` (Doom Modeline, Treemacs, Dired)

```elisp
(with-eval-after-load 'nerd-icons
  (add-to-list 'nerd-icons-extension-icon-alist
               '("blood" nerd-icons-mdicon "nf-md-water" :face nerd-icons-red))
  (add-to-list 'nerd-icons-mode-icon-alist
               '(blood-ts-mode nerd-icons-mdicon "nf-md-water" :face nerd-icons-red)))
```

### Flymake without Eglot (opt-in)

If you prefer not to run `blood lsp`, enable the CLI-backed Flymake checker (it automatically becomes a no-op whenever Eglot is active, avoiding Flymake races):

```elisp
(add-hook 'blood-ts-mode-hook
          (lambda ()
            (add-hook 'flymake-diagnostic-functions #'blood-ts-flymake-check nil t)))
```

### Customization Variables

| Variable | Default | Purpose |
|---|---|---|
| `blood-ts-mode-indent-offset` | `4` | Spaces per indentation level |
| `blood-ts-mode-grammar-url` | `"https://github.com/anomalyco/tree-sitter-blood"` | Tree-sitter grammar repository |
| `blood-ts-mode-grammar-revision` | `"main"` | Branch or tag used by `blood-ts-install-grammar` |
| `blood-ts-mode-lsp-command` | `'("blood" "lsp")` | Command passed to Eglot |
| `blood-ts-program` | `"blood"` | Path or name of the `blood` executable |
| `blood-ts-default-args` | `nil` | Global flags prepended to every `blood` command (e.g. `'("--slot" "work")`) |
| `blood-ts-test-default-args` | `nil` | Extra flags appended to `blood test` invocations |
| `blood-ts-save-some-buffers` | `t` | Prompt to save modified buffers before running CLI commands |

## Default Keybindings (`blood-ts-mode-map`)

All built-in bindings follow Emacs's `C-c C-*` major-mode convention:

| Key | Command | Description |
|---|---|---|
| `C-c C-c` | `blood-ts-transient` | Open the Blood Transient command menu |
| `C-c C-t` | `blood-ts-test-at-point` | Run the `test` / `prop` block enclosing point |
| `C-c C-f` | `blood-ts-test-file` | Run tests for the current file |
| `C-c C-a` | `blood-ts-test` | Run tests for the project (`C-u` prompts for extra args) |
| `C-c C-k` | `blood-ts-check` | Run `blood check` (`C-u` checks current file only) |
| `C-c C-l` | `blood-ts-lint` | Run `blood lint` (`C-u` passes `--fix` and reverts clean buffers) |
| `C-c C-b` | `blood-ts-build` | Run `blood build` (`C-u` passes `--dev`) |
| `C-c C-r` | `blood-ts-run` | Run `blood run` (`C-u` passes `--release`) |
| `C-c C-d` | `blood-ts-show-docs` | Show signature and docs via `blood show --docs` |
| `C-c C-u` | `blood-ts-show-callers` | List callers via `blood show --callers` (clickable) |
| `C-c C-m` | `blood-ts-map` | Show signatures via `blood map --sig` (`C-u` maps whole project) |
| `C-c C-g` | `blood-ts-guide` | Open an offline `blood guide` topic with completion annotations |

Additional interactive commands: `blood-ts-test-failed`, `blood-ts-lint-fix`, `blood-ts-new`, `blood-ts-install-grammar`.

## Development & Testing

```sh
make grammar   # Compile libtree-sitter-blood into .cache/tree-sitter/
make check     # Run byte-compile (warnings=errors), checkdoc, and ERT tests
make lint      # Run MELPA package-lint
make clean     # Remove compiled artifacts and caches
```

GitHub Actions runs byte-compilation, `checkdoc`, `package-lint`, and ERT tests on Emacs 29.4 and 30.1 on every push/PR, plus a weekly drift check compiling `anomalyco/tree-sitter-blood@main` against every font-lock query.

## License

MIT License — see [LICENSE](LICENSE).

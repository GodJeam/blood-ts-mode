# Changelog

All notable changes to `blood-ts-mode` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and while Blood is in pre-alpha this project uses `0.x.y` releases.

## [0.1.2] - 2026-12-25

Tested against Blood `v0.0.23` and `anomalyco/tree-sitter-blood` (`53868306130c`).

### Fixed
- `blood-ts-mode.el`: require a `Workspace { ... }` manifest header in
  `workspace.blood` during root detection so ordinary `workspace.blood` source
  modules are not mistaken for workspace manifests.
- `blood-ts-transient.el`: mark `--release` and `--dev` as mutually
  `:incompatible` in `blood-ts-transient`, matching Blood `v0.0.23`'s
  exclusive build mode validation.
- `blood-ts-cli.el`: filter store-only global flags (`--slot`, `--db`,
  `--store-branch`, `--frozen`) out of `blood-ts-default-args` for storeless
  subcommands (`guide`, `new`), which reject them in Blood `v0.0.23`.
- `blood-ts-cli.el`: recognize Blood `v0.0.23` Scalpel TTY diagnostic headers
  (`╭╴file.blood:line:col`) in `blood-ts-compilation-mode`.

### Changed
- Updated `blood-ts-default-args` examples and tests from deprecated `--db` to
  `--slot`, and updated `README.md` compatibility metadata to Blood `v0.0.23`.

## [0.1.1] - 2026-12-23

### Fixed
- `blood-ts-mode.el`: added `blood-ts-mode--syntax-propertize` for `raw_string`
  (`r#"..."#`) and `block_string` (`"""..."""`) tokens so `syntax-ppss`,
  `show-paren-mode`, and `rainbow-delimiters-mode` stay synchronized across
  odd internal quotes and trailing backslashes.
- `blood-ts-mode.el`: qualified nested `fn_item` names inside `service`,
  `layer`, `trait`, and `impl` blocks in `blood-ts-mode--defun-name` and Imenu
  (e.g. `Greeter.greet`, `Greeter.Plain.greet`).
- `blood-ts-cli.el`: preserved `r#` raw identifiers (such as
  `std.r#test.TempDir`) in `blood-ts-cli--symbol-at-point`.

### Changed
- Added `Assisted-by:` attribution headers to source files for MELPA compliance.

## [0.1.0] - 2026-12-23

Initial pre-alpha release, tested against Blood `v0.0.19` and
`anomalyco/tree-sitter-blood` (`53868306130c`).

### Added
- `blood-ts-mode.el`: Tree-sitter major mode for `.blood`, `package.blood`,
  and `workspace.blood` files (Emacs 29.1+, zero external dependencies).
  - Four-level font-lock highlighting covering dotted companion/layer names,
    string interpolation (`$var`, `${expr}`, `$$`), attributes, raw
    identifiers, effects/concurrency keywords, and package manifests.
  - Tree-sitter indentation rules, `//` / `///` comment setup, categorized
    Imenu, defun navigation, and Emacs 30+ outline / `treesit-thing-settings`.
  - `blood-ts-install-grammar` with ABI 15 verification.
  - Passive `eglot`, `project.el` (including nested packages inside Git repos),
    and `treesit-auto` integration.
- `blood-ts-cli.el`: `blood-ts-compilation-mode` (ANSI colors + clickable
  compiler errors, test assertion failures, and caller locations),
  `blood-ts-doc-mode`, workflow commands (`blood-ts-test`,
  `blood-ts-test-file`, `blood-ts-test-at-point`, `blood-ts-test-failed`,
  `blood-ts-check`, `blood-ts-lint`, `blood-ts-lint-fix`, `blood-ts-build`,
  `blood-ts-run`, `blood-ts-new`), semantic CLI helpers (`blood-ts-show-docs`,
  `blood-ts-show-callers`, `blood-ts-map`, `blood-ts-guide`), and an opt-in
  Eglot-safe Flymake backend (`blood-ts-flymake-check`).
- `blood-ts-transient.el`: Built-in Transient dispatcher (`blood-ts-transient`).
- Automated ERT suite, `Makefile`, and GitHub Actions CI with weekly
  tree-sitter upstream drift checks.

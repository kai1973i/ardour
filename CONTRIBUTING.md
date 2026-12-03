# Contributing

This repository is upstream Ardour plus a Windows cross-build workspace
(`AGENTS.md`, `ARCHITECTURE.md`, `tools/x-win/`). Two kinds of changes exist:
school changes to the cross-build scaffolding and, rarely, portability fixes in
the source tree. The rules differ.

## Repository conventions (apply to all code)

* C and C++ files use `.c` and `.cc`; headers sit next to their implementation
  in the component's include directory.
* Indentation is **tabs**; the editor configuration (`.dir-locals.el`) sets a
  79-column fill width.
* Time and tempo logic lives in `libs/temporal/` — use its types and
  `TempoMap` instead of ad-hoc sample/beat conversions.
* UI code uses the in-tree toolkit in `libs/tk/` (YTK). Do not assume an
  external GTK installation provides the project's UI.
* Build with Waf from the repository root. Default build is debug; use
  `--optimize` for release. Unit tests: `./waf configure --test`, then
  `./waf --targets=libardour-tests` and `libs/ardour/run-tests.sh`
  (see `.github/copilot-instructions.md`).
* Do not reformat, re-indent or "clean up" code you did not change. Diffs stay
  reviewable.

## Workflow

1. Branch from `master`; never commit directly to `master` in this workspace.
2. One topic per branch. For cross-build work keep one library or one
   mechanical concern per commit so failures can be bisected.
3. Commit messages: imperative subject, subsystem prefix as used in the
   history (`WIN:`, `pbd:`, `mingw:`), then a body that explains **why**.
   Example from this repository: `pbd: fix Windows build with GCC 16 (wchar_t
   in string_compose)`.
4. Never commit build output, downloaded tarballs, `build/`, toolchain trees or
   logs. Keep the workspace prefixes outside the repository
   (`$HOME/win-stack-w64`, `$HOME/win-src`, `$HOME/win-build`).
5. Do not commit or push unless the task asks for it.

## Cross-build changes

* Follow `AGENTS.md` (B1–B13). Those rules are binding, not advisory.
* Never weaken a configure check (`drmingw`, `boost >= 1.68`, `rubberband >= 3`,
  `sndfile` RF64, SIMD detection) to make a build pass. Fix the dependency.
* Do not modify `.github/workflows/windows-build.yml`: the MSYS2 CI path stays
  as the reference for the native Windows build.
* Library versions are pinned in the stack table (version, source URL,
  checksum). When you bump a pin, update the checksum, note the reason in
  `progress.md`, and mention it in the commit body.
* Portability patches to third-party or upstream sources are last resorts:
  keep them minimal, explain them in the commit message, and list them in
  `NOTES.md`.
* Deviations from the default feature set (`--no-dr-mingw`, `--no-vst3`,
  `--with-backends=…`, `--no-nls`) need a feature matrix entry: option,
  reason, effect on the shipped application.

## Documentation duty

Long tasks are only reproducible if their state is written down:

* `progress.md` — append a dated entry after each milestone or decision.
* `PLAN.md` — adjust phases when the approach changes.
* `TODO.md` — add and tick items; new findings that are not acted on go here.
* `NOTES.md` — record technical facts with file references (they save the next
  person a full re-read of `wscript`).

Keep the working notes in German (as established for this workspace) and the
project-facing documents in English.

## Review checklist

- [ ] Scope: the change does what was asked, nothing else.
- [ ] Conventions: tabs, 79 columns, `.c`/`.cc`, no reformatting.
- [ ] Build path: no MSYS2, no host `.pc` files, no host headers.
- [ ] Checks intact: no weakened configure tests, no removed feature flags.
- [ ] Evidence: build log, `file`/`objdump` output where a binary is claimed.
- [ ] Documentation: `progress.md`/`TODO.md` updated; pins and deviations noted.
- [ ] Commit: imperative subject with subsystem prefix, why in the body.

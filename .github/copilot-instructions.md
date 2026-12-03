# Copilot instructions for Ardour

## Build and tests

Ardour uses the repository's Waf build system. Run `./waf` from the repository
root. The build requires a full Git checkout with revision/tag information;
GitHub-generated release archives are not supported (see `README-GITHUB.txt`).

### Windows

Use the MSYS2 **UCRT64** environment with the MinGW-w64 toolchain. This is the
Windows path exercised by CI; the required MSYS2 packages are listed in
`.github/workflows/windows-build.yml`. From the UCRT64 shell, at the repository
root:

```sh
./waf configure --dist-target=mingw
./waf -j$(nproc)
```

Keep the build and dependency environment within UCRT64 rather than mixing it
with another MSYS2 environment or native MSVC libraries. The repository has an
`msvc` Waf target, but the current Windows CI build validates MinGW, not MSVC.

### Unit tests

Enable tests during configuration, then build and run the libardour test
executable:

```sh
./waf configure --test
./waf --targets=libardour-tests
cd libs/ardour
./run-tests.sh
```

To build and run one test executable, configure with `--single-tests` and use
its Waf target and matching name with the test runner. For example:

```sh
./waf configure --test --single-tests
./waf --targets=unit-test-session
cd libs/ardour
./run-tests.sh --single session
```

`--single` selects a test executable by name fragment, not an individual test
case. The available individual executables are declared in `libs/ardour/wscript`.
See `doc/unit_tests.txt` for the project test instructions.

## Architecture

See `doc/architecture.md` for the application layers, subsystem boundaries,
and component responsibilities. `doc/mainpage.md` provides a more detailed
source-tree tour.

## Codebase conventions

- C and C++ source files use `.c` and `.cc`; headers are generally alongside
  their implementation under component-specific include directories.
- C/C++ indentation uses tabs, and the repository's editor configuration sets
  a 79-column fill width (`.dir-locals.el`).
- Ardour's time and tempo model is centralized in `libs/temporal/`; use its
  time types and `TempoMap` rather than introducing ad-hoc sample/beat
  conversions. See `doc/mainpage.md` and the time-model documentation linked
  there.
- The localized GTK-derived toolkit is in `libs/tk/` (YTK). UI work should use
  the repository's toolkit and helpers, rather than assuming an external GTK
  installation provides the project's UI implementation.

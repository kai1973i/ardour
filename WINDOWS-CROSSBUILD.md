# Ardour — Windows cross-build workspace (Linux → Windows x86_64)

This checkout is the Ardour source tree prepared for building Windows binaries
**on a Linux host, without MSYS2**. It is a working workspace, not a fork of the
application: application code is upstream Ardour, the cross-build scaffolding
lives next to it.

> The upstream project README is the file `README` (it only points at
> ardour.org). This file adds the workspace overview, the setup and the map of
> the documents below; it is deliberately **not** called `README.md` so the
> upstream `README` stays the repository's front page on GitHub.
> `README-GITHUB.txt` still applies: a release tarball without git tags cannot
> be configured.

## Status

| Area | State |
|---|---|
| Analysis of build system, dependencies, Windows code paths | done (see the analysis document) |
| Agent rules for this work | `AGENTS.md` |
| Host environment bootstrap | `tools/x-win/cross-env.sh` |
| Dependency-stack builder | planned, **not written yet** (`TODO.md`) |
| Ardour cross build (M0–M5) | not started; no toolchain in the analysis sandbox |
| Packaging (NSIS) | existing scripts only, untested for this path |

## Documents

| File | Purpose |
|---|---|
| `WINDOWS-CROSSBUILD.md` | This file: overview, host setup, build steps |
| `AGENTS.md` | Binding rules for any agent working on the cross build (B1–B13) |
| `ARCHITECTURE.md` | Build-time architecture: host layer, target stack, Waf tree, bundle |
| `CONTRIBUTING.md` | Conventions, commit/branch workflow, review checklist |
| `PLAN.md` | Approach, phases, exit criteria, decision points |
| `TODO.md` | Open work items, ordered |
| `NOTES.md` | Technical findings with file references |
| `progress.md` | Dated progress log, current milestone status |
| `doc/architecture.md` | Application internals (upstream) |
| `doc/mainpage.md` | Source tree tour (upstream) |
| `.github/copilot-instructions.md` | Upstream build/test/architecture notes |

Language policy: `WINDOWS-CROSSBUILD`, `CONTRIBUTING`, `ARCHITECTURE` and `AGENTS` are
English to match the repository; the working notes (`PLAN`, `TODO`, `NOTES`,
`progress`) are German, like the analysis document they belong to.

## Host setup (Linux)

The build path is a native mingw-w64 cross toolchain with **posix** threads plus
a self-built dependency stack. Debian/Ubuntu names:

```sh
sudo apt-get install build-essential python3 git pkg-config \
    meson ninja-build cmake autoconf automake libtool gettext \
    bison flex nasm yasm \
    gcc-mingw-w64-x86_64-posix g++-mingw-w64-x86_64-posix

# the -posix variants must be the ones in effect (win32 threads do not work)
sudo update-alternatives --set x86_64-w64-mingw32-gcc \
    /usr/bin/x86_64-w64-mingw32-gcc-posix
sudo update-alternatives --set x86_64-w64-mingw32-g++ \
    /usr/bin/x86_64-w64-mingw32-g++-posix
```

Ubuntu/Debian mingw-w64 targets **MSVCRT**. MSYS2 UCRT64 (the CI path) targets
UCRT — never mix the two, see `AGENTS.md` B3.

> None of this was executed here: the analysis environment had no root access
> and no mingw-w64 packages. The setup is derived from the source tree, the CI
> workflow and `tools/x-win/compile.sh`.

## Build steps

```sh
# version detection needs tags; this clone has none
git fetch --tags https://github.com/Ardour/ardour.git

# toolchain variables, pkg-config isolation, prefix layout, sanity checks
. tools/x-win/cross-env.sh

# dependency stack into $WIN_STACK_PREFIX (see TODO.md — builder not written yet)
tools/x-win/stack-build.sh --plan

# Ardour itself
./waf configure $ARDOUR_CONFIGURE_FLAGS
./waf -j"$(nproc)"

# bundle (existing historical script, expects a completed stack)
tools/x-win/package.sh
```

`ARDOUR_CONFIGURE_FLAGS` (exported by `cross-env.sh`) is:

```text
--keepflags --dist-target=mingw
--also-include=$WIN_STACK_PREFIX/include --also-libdir=$WIN_STACK_PREFIX/lib
--boost-include=$WIN_STACK_PREFIX/include
--with-backends=portaudio,dummy
--prefix=$WIN_STACK_PREFIX --libdir=$WIN_STACK_PREFIX/lib
```

Release builds need `--optimize`; the Waf default is a debug build.

## Repository layout (relevant parts)

```text
WINDOWS-CROSSBUILD.md      this overview (upstream README stays in README)
AGENTS.md                  rules for cross-build work
ARCHITECTURE.md            build-time architecture
CONTRIBUTING.md            conventions and workflow
PLAN.md TODO.md NOTES.md   plan, open items, findings
progress.md                dated progress log
wscript                    Waf root build script (children, mingw target)
libs/tk/                   in-tree GTK2/GDK/pixbuf/C++ wrapper forks (ytk, ydk, …)
libs/backends/             alsa, coreaudio, dummy, jack, portaudio, pulseaudio
tools/x-win/               Linux → Windows scripts (compile, package, cross-env)
gtk2_ardour/               GTK frontend, Windows bundle code, icon
.github/workflows/         Windows CI (MSYS2 UCRT64, native — not cross)
```

## Caveats

* `libs/tk/*` replaces GTK+ 2, gdk-pixbuf and the gtkmm family: do not build
  external GTK, gtkmm or gdk-pixbuf for the cross stack.
* Dr. Mingw is mandatory in `configure` unless `--no-dr-mingw` is passed.
* The Windows VST/VST3 scanners and the exec-wrapper can only be linked, never
  exercised, in a cross build.
* `tools/x-win/compile.sh` and `package.sh` assume a finished stack; they are
  reference material for flags and bundling, not a working MSYS2-free pipeline.

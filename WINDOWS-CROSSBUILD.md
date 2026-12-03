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
| Toolchain | fetched without root; PE32+ hello-world links (M0) |
| Dependency-stack builder | `tools/x-win/stack-build.sh`, 44 pins; M2 built (glib/gio), M3 in progress |
| Runnable Windows application | `tools/x-win/build-demo.sh` → `demo.exe` (PE32+ GUI); runs under Wine 10, 150 self-test ticks, 150 paints, exit 0 |
| CI (GitHub Actions) | `.github/workflows/windows-cross-demo.yml` — baut den Demo-Stack und startet `demo.exe` unter Wine |
| Ardour cross build (M0–M5) | M2 reached, `./waf configure` not run |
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

# dependency stack into $WIN_STACK_PREFIX
tools/x-win/stack-build.sh --plan
tools/x-win/stack-build.sh --fetch
tools/x-win/stack-build.sh --build zlib libffi pcre2 libiconv gettext pixman \
    libpng cairo glib

# demo application built against the stack (not Ardour itself)
tools/x-win/build-demo.sh ~/win-demo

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

## Runnable demo application

`tools/x-win/build-demo.sh` builds `tools/x-win/demo/demo.c` against the stack,
bundles every DLL the result imports and prints the evidence:

```sh
. tools/x-win/cross-env.sh
tools/x-win/build-demo.sh ~/win-demo
```

The application is a plain Win32 window painted through cairo's win32 surface
and animated by a glib timeout that runs inside the Win32 message pump; gio
counts the DLLs beside the executable and writes `demo-stack.log` when the
window closes. ESC quits, dragging with the left button changes the wave
amplitude, and `--self-test[=N]` runs N timer ticks (default 90) before it
closes itself through the same `WM_DESTROY` path, so a run can be checked
without a user. It needs no GTK, so it works before the `libs/tk` stage and
shows that the stack links into a real program, not only into libraries.

Result of the last run (2026-12-03):

```text
demo.exe: PE32+ executable (GUI) x86-64, for MS Windows, 19 sections

imports: GDI32 KERNEL32 msvcrt USER32 libcairo-2 libgio-2.0-0
         libglib-2.0-0 libgobject-2.0-0
bundled: libcairo-2, libffi-8, libgio-2.0-0, libglib-2.0-0, libgmodule-2.0-0,
         libgobject-2.0-0, libiconv-2, libintl-8, libpixman-1-0, libpng16,
         libwinpthread-1, libzlib
```

Every non-system import resolves inside that directory; `build-demo.sh` fails
if one does not.

### Running it on the build host (Wine)

The application was started **on this host** under Wine 10, without root and
without MSYS2: a portable Wine build plus `Xvfb` from the distribution's
packages, extracted into private directories. Wine 9.0 was tried first and is
unusable here; the details are in `NOTES.md`, "Wine auf dem Buildhost".

```sh
# once: portable Wine and a virtual display (see NOTES.md for the package list)
tar -xJf wine-10.0-amd64.tar.xz -C ~/wine-10
Xvfb :99 -screen 0 1280x800x24 -nolisten tcp -xkbdir <extract>/usr/share/X11/xkb &

# N timer ticks, then the window closes itself through WM_DESTROY
DISPLAY=:99 WINEPREFIX=~/.wine-demo ~/wine-10/bin/wine64 \
    ~/win-demo/demo.exe --self-test=150
echo $?                                  # 0
cat ~/win-demo/demo-stack.log
```

Result of the last run (2026-12-03, fresh build into an empty directory):

```text
$ wine64 demo.exe --self-test=150 ; echo $?
0

$ cat demo-stack.log
demo application, cross built for Windows x86_64
mode: self-test
glib   2.80.4
cairo  1.18.0
dlls beside the executable: 12
timer ticks: 150
paints: 150 (cairo errors: 0)
last cairo status: no error has occurred
frames drawn: 150
```

The interactive path was exercised as well: the window came up, `xdotool`
dragged with the left button (the footer then reported `amplitude 0.36`) and
sent ESC; the process exited with status 0 and wrote

```text
mode: interactive
timer ticks: 89
paints: 91 (cairo errors: 0)
frames drawn: 89
```

What this proves: the process starts under Wine, creates its window and the
cairo win32 surface, the glib timeout runs (one tick per paint), cairo reports
no error, and gio writes the report on exit through the normal `WM_DESTROY`
path. What it does not prove: behaviour on real Windows, sound, or anything
about Ardour itself. Screenshots of both runs are in `artifacts/`
(`wine-demo-selftest.png`, `wine-demo-interactive.png`), untracked.

## CI: the demo build and run on GitHub Actions

`.github/workflows/windows-cross-demo.yml` repeats the two results above on an
`ubuntu-24.04` runner, so the evidence is not a one-off from a private host.
It is a separate workflow: `.github/workflows/windows-build.yml` (the MSYS2
build on `windows-latest`) stays untouched (`AGENTS.md` B7).

| Job | What it does |
|---|---|
| `scripts` | `bash -n` on `tools/x-win/*.sh`, `py_compile` of `check-options.py`, shellcheck as an advisory step |
| `demo` | installs the mingw-w64 (posix) toolchain and host tools, builds the nine libraries `demo.exe` needs (`zlib libffi pcre2 libiconv gettext glib libpng pixman cairo`), builds the demo with its DLLs, prints `file` and `objdump -p`, then runs `demo.exe --self-test=150` under portable Wine 10 and `xvfb-run` |

The run itself is checked by `tools/x-win/verify-demo-run.sh`, which is also
usable by hand:

```sh
xvfb-run -a -s "-screen 0 1280x800x24" \
    tools/x-win/verify-demo-run.sh ~/win-build/demo 150
```

It requires exit status 0, the gio-written `demo-stack.log`, exactly the
expected `mode: self-test`, `timer ticks`, `paints: N (cairo errors: 0)`,
`last cairo status: no error has occurred` and `frames drawn` lines, plus glib
and cairo versions. A log that is missing or does not match fails the job, so
a green CI run means the program really ran, not only that it linked.

With `DEMO_SCREENSHOT=<file.xwd>` the script grabs the X root window while the
window is up; the workflow converts it to `wine-demo.png` and uploads it with
the log, the exe and the DLLs as `windows-cross-demo`.

Scope: the workflow builds only the subset the demo needs and does not run
`./waf configure`; the Ardour stack (M3/M4) is not part of it.

Triggers are a push to any branch that touches `tools/x-win/**` or the workflow
file itself, a pull request against `master`, and `workflow_dispatch` for manual
runs. The very first dispatch attempt answered `Workflow
'windows-cross-demo.yml' not found`, because GitHub registers workflows from the
default branch; after the push runs had registered it, the same call with
`ref=freebuff/…` starts a run, and run 47217239002 came from exactly that. The
push trigger stays anyway: it is what produces the first run on a branch, and
the documented guarantee for dispatch comes with the merge into `master`.

A fresh Wine prefix cannot be used directly. In an empty prefix Wine 10 hangs
in `rundll32 setupapi,InstallHinfSection ... wine.inf` for minutes and never
starts the application, so `verify-demo-run.sh` first spends a bounded warm-up
(`timeout 90 wine64 wineboot -u`, then `wineserver -k`) and only then runs the
demo; the prefix is usable long before `wineboot` returns.

The workflow is proven by a real run, not only by a local one:

| | |
|---|---|
| Run | [47219279502](https://github.com/kai1973i/ardour/actions/runs/47219279502) on `kai1973i/ardour`, commit `1a11e54318`, event `workflow_dispatch` |
| `script checks` | success, 22:37:25–22:37:58 UTC (33 s) |
| `cross build and Wine run` | success, 22:37:25–22:44:04 UTC (6:39 min); stack build 3:48 min, gate 1:41 min |
| Artifact `windows-cross-demo` | 5.8 MB, 25 files: `demo-stack.log` (`timer ticks: 150`, `paints: 150 (cairo errors: 0)`, `frames drawn: 150`, glib 2.80.4, cairo 1.18.0), `wine-demo.png` (1280×800, 47,831 bytes, valid PNG), `wine-demo.xwd`, `demo.exe` + 11 DLLs, nine build logs |

That run was started on the branch head through the manual trigger, so both
triggers are proven. Commits that only touch this documentation come after it;
they leave `.github/` and `tools/` untouched (`git diff 1a11e54318 HEAD --
.github tools` is empty), so the branch head runs the code this run tested.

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
.github/workflows/         Windows CI: windows-build.yml (MSYS2 UCRT64,
                           native) and windows-cross-demo.yml (Linux cross
                           build plus Wine run of the demo)
```

## Caveats

* `libs/tk/*` replaces GTK+ 2, gdk-pixbuf and the gtkmm family: do not build
  external GTK, gtkmm or gdk-pixbuf for the cross stack.
* Dr. Mingw is mandatory in `configure` unless `--no-dr-mingw` is passed.
* The Windows VST/VST3 scanners and the exec-wrapper can only be linked, never
  exercised, in a cross build.
* `tools/x-win/compile.sh` and `package.sh` assume a finished stack; they are
  reference material for flags and bundling, not a working MSYS2-free pipeline.
* Ubuntu's mingw-w64 packages ship `libwinpthread-1.dll` but no `libgcc` or
  `libstdc++` runtime DLL, so `cross-env.sh` links both statically
  (`RUNTIME_LINK_FLAGS`). Without that, cairo's C++ dwrite backend makes every
  binary need `libstdc++-6.dll`, which this toolchain does not have.
* `libwinpthread-1.dll` therefore stays a real import and must be shipped.
* The Wine run needs `WINESERVER`-less portable Wine 10 and an X server whose
  `xkbcomp` is reachable at `/usr/bin/xkbcomp`; Wine 9.0 creates windows with a
  nonsense client area here and never paints.

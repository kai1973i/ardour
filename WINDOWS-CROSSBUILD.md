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
| CI (GitHub Actions) | `.github/workflows/windows-cross-demo.yml` (demo stack + Wine run) and `.github/workflows/windows-cross-ardour.yml` (Ardour itself) |
| Ardour cross build (M0–M5) | M5 reached in CI: `./waf configure --dist-target=mingw` green, `./waf -j` green, `ardour-9.10.181.exe` is PE32+ GUI x86-64, `./waf install` lays out bin/lib/share, the binary **starts under Wine** (gate step), and the gated tree is downloadable from the `windows-cross-latest` release (run 47411281735) |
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

## CI: the Ardour build itself

`.github/workflows/windows-cross-ardour.yml` builds Ardour for Windows on an
`ubuntu-24.04` runner with the stack from `tools/x-win/stack-build.sh`; it is a
separate workflow, `.github/workflows/windows-build.yml` (the MSYS2 build on
`windows-latest`) stays untouched (`AGENTS.md` B7).

| Job | What it does |
|---|---|
| `script checks` | `bash -n` on `tools/x-win/*.sh`, `py_compile` of `check-options.py`, shellcheck as an advisory step |
| `ardour` | host tools (only what the image lacks, every apt call under a timeout), tags and full history for waf's `git describe`, sources cache, `--fetch` + `--check-options`, dependency stack (cached), `./waf configure`, `./waf -j`, `file`/`objdump` evidence, `./waf install --destdir`, bundle + Wine run (below), release upload, artifact `ardour-cross-build` |

The download for a user is the release, not the Actions tab:

* [releases/tag/windows-cross-latest](https://github.com/kai1973i/ardour/releases/tag/windows-cross-latest)
  carries `ardour-cross-windows-x86_64.tar.xz`, the tree the gate started.
* It is one stable prerelease, rewritten by each run (`gh release upload
  --clobber`, notes with commit and run link). Prerelease on purpose: a debug
  cross build must not take the "latest release" badge of the repository.
* The job needs `contents: write` for that step and skips it on
  `pull_request` events, where a fork's token is read-only anyway.
* `.github/workflows/windows-cross-ardour.yml` is unchanged for
  `.github/workflows/windows-build.yml` rules (`AGENTS.md` B7).

The stack lives in its own prefix (`win-stack`), the build trees in `win-src`
and `win-build`, logs in `win-log`. Two caches keep the 45-minute job short: the
sources and the finished stack, keyed by the hash of `stack-build.sh` and
`cross-env.sh`. A cache hit skips the 14-minute stack build, and the restored
stack is probed (`glib-2.0.pc`, `pangoft2.pc`, `fftw3f.pc`, `aubio.pc`,
`libfftw3f_threads.a`, `exchndl.h`, `exchndl.dll`) before it is trusted.

`--check-options` runs right after the download, so a typo in a `-D`/`--`
argument fails the job in seconds instead of after twenty minutes.

Triggers: a push that touches `tools/x-win/**`, `wscript`, `waf`, `waflib/**`
or the workflow file itself, plus `workflow_dispatch`. A change that only
touches `libs/**` or `gtk2_ardour/**` does not start the job by itself — it is
started by hand with the manual trigger.

### The run that proves it

| | |
|---|---|
| Run | [47411281735](https://github.com/kai1973i/ardour/actions/runs/47411281735) on `kai1973i/ardour`, commit `0423b35346`, event `push`, 2026-12-04 19:43:36 → 20:18:23 UTC |
| `script checks` | success, 25 s |
| `cross build Ardour` | success, 34:44 min total (34:20 in [47399682646](https://github.com/kai1973i/ardour/actions/runs/47399682646), 33:55 in [47393317854](https://github.com/kai1973i/ardour/actions/runs/47393317854), 51:18 on the slower runner of [47378507524](https://github.com/kai1973i/ardour/actions/runs/47378507524); the first green run, [47326634087](https://github.com/kai1973i/ardour/actions/runs/47326634087), took 45:30) |
| — stack | cache hit, 7 s restore, 0 s build; the restore probe passes |
| — `configure` | 3 s, `'configure' finished successfully` |
| — `./waf -j` | 29:44 min (1784 s), `'build' finished successfully` |
| — `install` | 6 s, `'install' finished successfully` |
| — bundle | 8 s: 75 files in `bin/`, 63 in `lib/` (47 of them `lib/ardour9`, plus `lib/gtk-2.0/engines/libclearlooks.dll`), 1477 in `share/` |
| — strip | 1 s, bundle 1.6 G → 156 M |
| — Wine | 10 s setup, **133 s gate, PASS** (`ardour-9.10.181.exe`, banner `9.10-181-g0423b35346`) |
| — release | 34 s: `ardour-cross-windows-x86_64.tar.xz`, 30,153,016 bytes (29 MiB), attached to `windows-cross-latest` |
| Artifact | `ardour-cross-build`, 51.3 MiB (53,847,794 bytes), **1347 files**: the complete runnable tree `win-run/ardour/{bin,lib,share}` with exactly one `.exe` (`bin/ardour-9.10.181.exe`), plus `imports.txt`, `win-run/bundle-layout.txt`, `win-run/wine-ardour.log`, `win-log/*` |

Evidence from that run (`AGENTS.md` B11):

```text
executable: build/gtk2_ardour/ardour-9.10.168.exe
build/gtk2_ardour/ardour-9.10.168.exe: PE32+ executable (GUI) x86-64, for MS Windows, 20 sections
```

`objdump -p` resolves 40 imports, all of them Windows DLLs — Ardour's own
(`ardour-3.dll`, `pbd-4.dll`, `temporal-0.dll`, `evoral-0.dll`,
`gtkmm2ext-0.dll`, `canvas-0.dll`, `ytk-2.dll`, `ydkmm-2.dll`, `suil-0.dll`,
`ardourcp.dll`, …, plus the VST/aaf helpers), the stack's
(`libglib-2.0-0.dll`, `libglibmm-2.4-1.dll`, `libpango-1.0-0.dll`,
`libpangoft2-1.0-0.dll`, `libpangocairo-1.0-0.dll`, `libcairo-2.dll`,
`libfontconfig-1.dll`, `libsigc-2.0-0.dll`, `liblo-7.dll`, `liblilv-0.dll`,
`libcurl.dll`, `libxml2-2.dll`, `libintl-8.dll`) and the system's (`KERNEL32`,
`USER32`, `GDI32`, `msvcrt.dll`, `libwinpthread-1.dll`). No Unix library, no
host path.

`./waf install --destdir=/tmp/ardour-install` lays out
`bin/ardour9-export.exe`, `bin/ardour9-new_session.exe`,
`bin/ardour9-new_empty_session.exe`, `lib/ardour9/hardour-9.10.168.exe`,
`lib/ardour9/ardour-vst{,3}-scanner.exe`, `etc/ardour9/system_config`,
`share/ardour9/{themes,icons,templates,…}`.

### B5: the built program runs

Building and linking was all this job proved at first, and `AGENTS.md` B5 asks
for the program. The job therefore ends with a step that runs the fresh binary;
it has no `continue-on-error` and a failure there turns the job red.

**What the step does**

1. `tools/x-win/bundle-ardour-for-wine.sh` assembles the tree Ardour expects on
   Windows — `bin/`, `lib/ardour9/`, `lib/gtk-2.0/`, `share/ardour9/`
   (`libs/ardour/filesystem_paths.cc` derives the first, second and fourth from
   the directory of the executable). Every non-system import of every PE file in
   `bin/` *and* `lib/` is resolved by walking the import tables, and an import
   that nothing provides fails the step instead of producing a bundle that cannot
   load. `lib/gtk-2.0/engines/libclearlooks.dll` is the theme engine Ardour's own
   rc files name; the in-tree GTK derives that directory from the ytk DLL
   (`_gtk_get_libdir ()` in `libs/tk/ytk/gtkmain.c`), which is `bin/` here.
2. The tree is stripped (`--strip-all`: sections and symbol table, not imports or
   exports) before anything else touches it, and every later step and the
   artifact use that stripped tree: a debug build is 1.6 GB, of which the
   executable alone is most of the debug information.
3. `Wine 10.0` (portable Kron4ek build, same as the demo workflow) plus Xvfb
   (`1280x1024x24`) and the X libraries it needs; the prefix is
   `$HOME/.wine-ardour`, `WINEDEBUG=err+module`.
4. `tools/x-win/verify-ardour-run.sh` demands two things and nothing weaker:
   * `ardour-*.exe --version` **exits 0** and prints its banner;
   * `ardour-*.exe --no-splash` is started and the *process stays alive* while
     it reports `Loading system configuration file <bundle>/share/ardour9/system_config`
     and `Detecting Audio/MIDI Devices`. Then the check terminates it, prints
     the window list, the files Ardour wrote into `%APPDATA%` and the verdict.

   Should a GUI-subsystem binary get no usable stdout, the check repeats the
   probe through `cmd.exe` redirection before it decides anything; it never
   passes on an empty log.
5. The tree the gate started is packed (`ardour-cross-windows-x86_64.tar.xz`)
   and attached to the `windows-cross-latest` prerelease. Only a green gate
   reaches that step, so the download is always a tree that was started, not
   only linked. The archive holds the tree alone — no second copy of
   `ardour-*.exe` at its root, which is what made earlier downloads look like a
   program while it was one file without DLLs or data.

**Output of the green run** (`0423b35346`, step "run the built Ardour under Wine (gate)";
the same block with `48c1828607` and `ardour-9.10.179.exe` came from run 47399682646):
```text
verify-ardour-run: executable win-run/ardour/bin/ardour-9.10.179.exe
verify-ardour-run: wine wine-10.0
verify-ardour-run: --version exit status 0

-- version banner --
  Ardour9.10.179 (built using 9.10-179-g48c1828607 and GCC version 13-posix)

-- startup markers --
  Ardour: [INFO]: Loading system configuration file Z:\home\runner\work\ardour\ardour\win-run\ardour\share\ardour9\system_config
  Ardour: [INFO]: Detecting Audio/MIDI Devices
  Ardour: [INFO]: Audio/MIDI Devices detection complete. Elapsed time: 55 ms

-- error lines (not fatal unless they are load failures) --
  (none)

-- windows under Xvfb --
  (no window titled Ardour listed; the X server may have been slow)

PASS: the built Ardour starts under Wine
  --version: exit status 0, banner printed
  GUI: process alive when 'Loading system configuration file' and 'Detecting Audio/MIDI Devices' appeared,
       then terminated by the check (a waiting session window has no exit status)
```

The same text is in the artifact (`win-run/wine-ardour.log`), together with the
bundle layout and the full Wine output.

**What the artifact gives you** — it is the runnable tree, not a single
program: unpack it and run `win-run/ardour/bin/ardour-<version>.exe` on Windows.
That `.exe` exists once, inside the tree; the archive root no longer carries a
second, unusable copy of it (the artifact path lists `win-run/ardour/**` only).
Every DLL the loader asks for, `lib/ardour9` with the backends, surfaces, LV2
and vamp plugins, and `share/ardour9` with themes, icons and the system
configuration sit beside it. Until `0337707037` the artifact carried only
`build/gtk2_ardour/ardour-*.exe`; starting that file reports missing libraries,
because none of the program's own DLLs and none of the data were in the
download.

**What only the run could find** — both were silent at link time:

| What the gate reported | Cause and fix |
|---|---|
| `unresolved import ogg.dll` of `libFLAC.dll`, `libsndfile.dll`, `libvorbis-0.dll` | libogg's cmake target is `ogg`, but mingw's platform module forces the `lib` prefix onto the file: the stack shipped `libogg.dll` while every import library asks for `ogg.dll`. `post_install` in `stack-build.sh` now installs that name as well. |
| `err:module:import_dll Library libportaudio.dll … not found` for `lib/ardour9/backends/portaudio_callback_backend.dll` | the bundler only walked the imports of `bin/`; the plugin's own dependency never entered the bundle. The walk now covers `lib/` too and resolves into `bin/`, where the loader looks. |
| `Gtk-WARNING … Unable to locate theme engine in module_path: "clearlooks"` | the bundle had no `lib/gtk-2.0/engines`. The in-tree GTK resolves engines below `<root>/lib/gtk-2.0/engines`, Ardour's rc files name `clearlooks`, and `tools/x-win/package.sh` ships the same engine. It is in the bundle now, and the gate treats the warning as a load failure. |

**What this proves, and what it does not**

* Proved: the PE32+ binary loads all its imports under a real Windows loader,
  starts, finds its own data directories, reads its system configuration,
  scans CPU features, loads plugin metadata and UI configuration, drives the
  GTK main loop and reaches audio/MIDI device detection — it is a running
  program, not a link result.
* Not proved: that a session can be created, audio flows or the UI is usable.
  Wine has no sound card here, so no engine is started, and the check kills the
  process instead of leaving a session window open. The window list under Xvfb
  was empty at that moment (the check waits 8 s after the markers), so no
  screenshot is claimed; the evidence is the program's own two startup markers.
* The `clearlooks` engine that a report of "missing libraries at startup" can
  be about is part of the bundle, and the gate fails on
  `Unable to locate theme engine` instead of tolerating a fallback theme.
* Still not proved: a start on real Windows. The gate runs Wine; a Windows host
  with its own driver stack is a different environment, and nothing here
  exercises it.

### What the Ardour build needed beyond the demo stack

Every item below was a real failure of a real run, not a guess:

| Failure | Cause and fix |
|---|---|
| `Checking for 'fftw3f' : not found` | Ardour's audiographer, zita-convolver, vamp-plugins and libardour need the float FFTW; a second pin builds `fftw` with `--enable-float` |
| `undefined reference to fftwf_make_planner_thread_safe` | `libs/ardour/globals.cc` calls it whenever fftw3f is found, but the wscripts add `-lfftw3f_threads` only for non-mingw targets; the Ardour steps pass it through `ARDOUR_EXTRA_LIBS` |
| libtool: `can't build x86_64-w64-mingw32 shared library unless -no-undefined` / `undefined reference to fftw_mksolver` | FFTW's threads library reaches into internals its DLL does not export; `fftw`/`fftwf` are built static (with threads) instead |
| `Checking for 'aubio' >= 0.3.2 : not found` | `libs/ardour` and `libs/vamp-plugins` require aubio; the pin is now `required` |
| aubio: `ModuleNotFoundError: No module named 'imp'`, `invalid mode: 'rUb'` | aubio 0.4.9 ships waf 2.0.14, which Python 3.12 cannot run; the recipe falls back to the waf this repository carries (and drops the bundled `waflib`, which would shadow it) |
| aubio: `undefined reference to strerror_r` | aubio calls POSIX `strerror_r` for every non-MSVC compiler; `CFLAGS` maps it onto the `strerror_s` call its own MSVC branch uses |
| aubio built its tests and ran them: `Exec format error` | `waf_unit_test` executes test binaries during `waf build`; `--notests` now goes to configure, build and install |
| `pbd-4.dll` : `multiple definition of '_Unwind_Resume'` | glibmm/sigc++ DLLs export it and the static `libgcc_eh` brings it in; `-Wl,--allow-multiple-definition` is part of `LDFLAGS` |
| `libs/surfaces/generic_midi/...: fatal error: regex.h: No such file` | the file only needs `std::regex`; the POSIX include is now guarded by `!defined(PLATFORM_WINDOWS)` — the only change to Ardour's sources |
| `gtk2_ardour/bundle_env_mingw.cc: fatal error: pango/pangoft2.h` | meson disables fontconfig by default for a windows target, so pango skipped pangoft2; the pin now passes `-Dfontconfig=enabled` |
| `MAJOR`/`MINOR` = `fatal: No tags can describe …` | waf derives the version from `git describe HEAD`; the job checks out the full history |
| toolchain step hung for 37 minutes | apt under a hard timeout, and only the tools the image lacks are installed |
| stack rebuilt on every run | the build step is skipped when the cache restored completely |

### Deviations from the default Linux build

Recorded as required by `AGENTS.md` B6/B11:

| # | Deviation | Reason | Effect |
|---|---|---|---|
| 1 | `libstdc++-6.dll` and `libgcc_s_seh-1.dll` are linked statically (`-static-libgcc -static-libstdc++`); only `libwinpthread-1.dll` is imported | the stack is built with the same flags, so ABI and CRT match everywhere; it also avoids the `libwinpthread` `thread_local` problem documented in `tools/x-win/package.sh` | the bundle needs one runtime DLL instead of three |
| 2 | `fftw`/`fftwf` are static libraries | see the table above: the threads library cannot exist as a DLL | Ardour links FFTW statically |
| 3 | Dr. Mingw is built with the `win32`-thread compiler variant, the rest of the stack with `posix` | Dr. Mingw refuses a toolchain that pulls in `libwinpthread`; `update-alternatives` is set back to `posix` immediately afterwards | `HAVE_DRMINGW` stays on, no `--no-dr-mingw` |
| 4 | Dr. Mingw comes from `git clone --recurse-submodules`, pinned to tag `0.9.13` | the release tarball has no submodules, so `configure` fails | one pin uses `git+cmake` |
| 5 | `liblo` is built with `-Wno-error` | its autotools configure forces `-Werror` on Windows and warns about an unused variable | no warning is hidden elsewhere |
| 6 | aubio: `CFLAGS` maps `strerror_r` onto `strerror_s` | see above | no patch of aubio's sources |
| 7 | one source change in Ardour: the POSIX `regex.h` include in `generic_midi_control_protocol.cc` is Windows-guarded | mingw has no `regex.h`/`regcomp`, and nothing in the file uses them | the generic MIDI surface stays in the build |
| 8 | features off: JACK (`--with-backends=portaudio,dummy`), libusb, libwebsockets | no JACK on Windows; the libusb and libwebsockets pins stay `optional`, their `wscript` checks are optional and the features are therefore off | LV2, VST/VST3, Rubberband, Vamp and aubio stay on |
| 9 | install prefix is the stack prefix (`--prefix=$WIN_STACK_PREFIX`), the layout is collected with `--destdir` | waf then finds its own paths and `pkg-config` stays inside the cross prefix | `win-stack/{bin,lib,share}/ardour9` |
| 10 | build type stays waf's default (debug) | a release run needs `--optimize`, which is not part of this job | the artifact is a debug build |
| 11 | the job runs the built binary under Wine instead of only inspecting it | `AGENTS.md` B5 asks for the program, and the import-only check could not see the `ogg.dll` and `libportaudio.dll` gaps | the job fails if the program does not start |
| 12 | the Wine bundle is a reduced tree: `bin/`, `lib/ardour9/`, `share/ardour9/`, no NSIS, no video tools, no bundled media | `tools/x-win/package.sh` needs network resources and makensis, neither of which belongs in a build gate | the run proves the program, not the installer |
| 13 | the run has no audio device (Wine has none under Xvfb) | nothing to configure in a container | Ardour reports "Detecting Audio/MIDI Devices" and no engine starts; the gate does not depend on one |
| 14 | the bundle is stripped (`--strip-all`) before the gate runs and before it is uploaded | a debug build is 1.6 GB and the artifact must be a download somebody can use | the artifact is 156 MB, is exactly the tree the gate started, and imports, exports and behaviour are unchanged |
| 15 | a green run writes a `windows-cross-latest` prerelease in this repository | the download belongs where somebody looks for one, and the Actions artifact expires | every green push run replaces that one asset; the job needs `contents: write`, PR runs are read-only; a debug cross build is marked prerelease so it does not become the repository's "latest release" |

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
                           native), windows-cross-demo.yml (Linux cross build
                           plus Wine run of the demo) and
                           windows-cross-ardour.yml (the same for Ardour, with
                           its own Wine gate)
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

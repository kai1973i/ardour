# AGENTS.md — Ardour on Windows, built on Linux (cross-compile)

Scope: work that produces a Windows x86_64 build of Ardour **from a Linux host**,
ideally without MSYS2. Read `.github/copilot-instructions.md` (build, tests,
style) and `doc/architecture.md` first; this file only adds the rules for the
cross-build.

The reasoning behind these rules is in the document
"Ardour: Linux→Windows-Cross-Build ohne MSYS2 – Analyse und Agenten-Bedingungen".
The rules below are the binding part.

## Environment facts you must work with

* Ardour builds with Waf: `./waf configure … && ./waf`. Default build type is
  **debug**; release needs `--optimize`.
* Windows is a first-class Waf target: `--dist-target=mingw`. It sets
  `PLATFORM_WINDOWS`, `COMPILER_MINGW`, `WINDOWS_VST_SUPPORT`, adds the
  PortAudio backend, links `ws2_32 winmm dbghelp pthread intl`, uses `windres`
  for `gtk2_ardour/windows_icon.rc` and links with `-mwindows`.
* `wscript` derives the program version from `git describe HEAD`. A clone
  without tags cannot be configured. CI does
  `git fetch --tags https://github.com/Ardour/ardour.git`.
* The toolkit (GTK2, GDK, gdk-pixbuf, the C++ wrappers, suil) ships **in this
  repository** under `libs/tk/`. Never build external GTK/gtkmm/gdk-pixbuf.
  The cross stack only needs glib/gio, pango/pangocairo, cairo, libpng,
  libjpeg, freetype, fontconfig, sigc++-2.0, glibmm-2.4, cairomm-1.0,
  pangomm-1.4 plus the audio/plugin libraries.
* `tools/x-win/compile.sh` and `package.sh` are the historical Linux cross
  scripts; they assume a finished stack in `$PREFIX` that only
  `ardour-build-tools` (MSYS2) produced. That gap is the task.

## Hard rules

**B1 — Target.** Result is a native Windows x86_64 GUI application (PE32+)
built on Linux, with no MSYS2 component in the build path (no MSYS2 runtime,
shell, toolchain, or `pacman` prefix as compiler/linker source). Prebuilt MSYS2
packages are allowed as a library source only with explicit approval, and never
for C++ libraries.

**B2 — Toolchain.** Only `x86_64-w64-mingw32-*` with **posix** threads. Export
`CC CXX CPP AR LD NM AS STRIP WINRC RANLIB DLLTOOL` explicitly. The `CC` path
must still contain `x86_64-w64`: `wscript` decides the SIMD defines and
`BUILD_SSE_OPTIMIZATIONS` from that substring. No 32-bit target, no MSVC target.

**B3 — CRT consistency.** Toolchain and every library in the stack target the
same CRT (Debian/Ubuntu mingw-w64 is MSVCRT, MSYS2 UCRT64 is UCRT). Ship
`libstdc++-6.dll`, `libgcc_s_seh-1.dll`, `libwinpthread-1.dll`; static linking
of these only as a documented decision.

**B4 — Isolation.** Cross stack in its own prefix (e.g. `$HOME/win-stack-w64`).
`PKG_CONFIG_LIBDIR` and `PKG_CONFIG_PATH` point there and nowhere else. Native
host tools (glib generators, pango, fontconfig) go into a separate host prefix,
never into the cross prefix. Evidence: no `/usr` include/lib paths in link lines.

**B5 — No target execution at configure time.** Cross checks compile only
(`execute=False`). `--test`, `cppunit` and `run-tests.sh` are not acceptance
criteria. Wine is an optional smoke test, never a build gate.

**B6 — No feature removal as an error fix.** If a dependency is missing, build
it. Options such as `--no-dr-mingw`, `--no-vst3`, `--with-backends=…`,
`--no-nls` are allowed but must be recorded as a feature matrix (on/off,
reason, effect) and approved.

**B7 — Do not weaken checks.** Leave the `drmingw` check, `boost >= 1.68`,
`rubberband >= 3` detection, the `sndfile` RF64 check and the SIMD defines
alone. Do not modify `.github/workflows/windows-build.yml`.

**B8 — Reproducibility.** One idempotent script builds the stack in a fixed
order with pinned versions and per-library logs; a second step configures and
builds Ardour. No hand-made one-off steps, no undocumented environment
variables.

**B9 — Version.** Ensure a describable tag before configuring. Do not rewrite
`set_version()`.

**B10 — Branding and defaults.** Program name stays `Ardour`, no Mixbus
specifics, no changes to telemetry/licence defaults (`PHONE_HOME` stays on),
no artifact renaming.

**B11 — Evidence.** Success requires: (a) build log ending without errors,
(b) `file` reports `PE32+ executable (GUI) x86-64`, (c) `objdump -p` shows
resolved imports (no Unix DLLs, libstdc++/libgcc/libwinpthread present),
(d) `./waf install` with the expected `bin/ lib/ share/` layout, (e) a list of
all deviations. Say plainly when something was built but never started.

**B12 — Stop and ask.** Escalate instead of improvising when (a) a dependency
cannot reasonably be built without MSYS2 packages (realistic case: Dr. Mingw),
(b) a CRT switch would be needed, (c) a behaviour-changing patch in
`libs/tk/*` or `libs/ardour` becomes necessary, (d) MSYS2 freedom conflicts
with "identical to CI".

**B13 — Third-party markers.** Leave unrelated markers and comments in the
sources untouched, including the marker line in `wscript`. Removing or
"fixing" them is not part of a build task.

## Forbidden

* MSYS2/Cygwin/WSL, MSVC, or a Windows toolchain under Wine as the build path.
* Mixing host `.pc` files or host headers into the cross build.
* Patching third-party libraries without a note in your report.
* Commits or pushes that were not asked for.
* Claiming success from "configure ran" or "compiler found".

## Milestones and gates

| Stage | Content | Gate |
|---|---|---|
| M0 | Toolchain, pkg-config, meson/ninja, cmake, autotools, gettext, yasm | `$CC -v` shows target `x86_64-w64-mingw32`, `--enable-threads=posix`, `--enable-tls`; a Win32 hello-world links to PE32+ |
| M1 | Configure reaches the first real dependency gap | `./waf configure --dist-target=mingw` passes compiler, `winres` and boost checks |
| M2 | zlib, libffi, pcre2, libiconv, gettext, expat, libxml2, glib/gio (with `gio-windows-2.0.pc`) | `x86_64-w64-mingw32-pkg-config --exists glib-2.0 gio-windows-2.0` |
| M3 | libpng, libjpeg, freetype, fontconfig, pixman, cairo, pango, sigc++2, glibmm2.4, cairomm1.0, pangomm1.4 | `libs/tk/ydk-pixbuf`, `ztk`, `ydk`, `ytk`, `ytkmm` build standalone |
| M4 | sndfile, libsamplerate, fftw, taglib, libarchive, libcurl, liblo, vamp, rubberband, aubio, serd/sord/sratom/lilv/lv2, libusb, libwebsockets, portaudio, boost | `./waf configure --dist-target=mingw` completely green, with `HAVE_DRMINGW` or a documented `--no-dr-mingw` |
| M5 | Full build and bundle | `./waf -j` green, `./waf install DESTDIR=…`, `file`/`objdump` evidence, optional Wine run |

## Commands

```sh
# 1. tags (needed by waf's version detection)
git fetch --tags https://github.com/Ardour/ardour.git

# 2. environment (verifies toolchain, isolates pkg-config, refuses MSYS2 in PATH)
. tools/x-win/cross-env.sh

# 3. dependency stack: plan first, no build by default
tools/x-win/stack-build.sh                 # prints the pinned order
tools/x-win/stack-build.sh --fetch         # download and check sources
#    after every pin change: verify the -D/-- arguments against the sources
tools/x-win/stack-build.sh --check-options # meson/waf findings fail, exit 1
tools/x-win/stack-build.sh --build glib …  # build selected libraries
tools/x-win/stack-build.sh --all --confirm-all
tools/x-win/build-demo.sh                 # demo app against the stack, with
                                          # bundled DLLs and B11 evidence

# 4. Ardour itself
./waf configure $ARDOUR_CONFIGURE_FLAGS
./waf -j"$(nproc)"
```

## Known pitfalls

1. CRT mismatch between toolchain and libraries (MSVCRT vs UCRT).
2. `win32` instead of `posix` threads → `pthread`/TLS problems.
3. Renamed or wrapped compilers break the `x86_64-w64` substring check.
4. Host `.pc` files leaking through `PKG_CONFIG_PATH`.
5. glib/pango/fontconfig need native generator tools during a cross build.
6. C++ ABI of glibmm/cairomm/pangomm/sigc++ must match Ardour's toolchain and
   exception/debug flags (no `_GLIBCXX_DEBUG` on one side only).
7. `libwinpthread-1.dll` `thread_local` use-after-free (workaround documented
   in `tools/x-win/package.sh`).
8. Dr. Mingw (`exchndl.h`, `mgwhelp`) is mandatory in configure unless
   `--no-dr-mingw` is passed.
9. Missing git tags make `./waf configure` fail immediately.
10. `libs/fst` scanners and the exec-wrapper cannot be exercised by a cross
    build; they are link-time only.

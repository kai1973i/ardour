# Notizen — technische Befunde

Kurzreferenz für die nächste Sitzung. Jede Aussage ist aus dem Quellcode
abgeleitet (Datei in Klammern); Läufe sind als solche markiert.

## Build-System

- Version kommt aus `git describe HEAD` (`wscript`, `set_version()`); ohne Tag
  bricht `configure` ab. Geprüft: dieser Klon hat keine Tags
  (`fatal: No names found`). CI: `git fetch --tags https://github.com/Ardour/ardour.git`.
- Standard ist ein **Debug**-Build (`debug_by_default=True`); Release mit
  `--optimize`.
- `--dist-target=mingw` lädt `winres`, erzeugt `gtk2_ardour/windows_icon.rc`
  aus `gtk2_ardour/icons/<Name>.ico` (`create_resource_file()`).
- SIMD-Erkennung hängt am Compilernamen: `re.search('x86_64-w64', CC)`
  (`wscript`, FPU-Abschnitt). Umbenannte/umgewickelte Compiler ändern das
  Verhalten stillschweigend.
- `MINGW_NATIVE_TLS` wird über `gcc -v` (Suche nach `--enable-tls`) gesetzt.

## Windows-Zweig

- Defines: `PLATFORM_WINDOWS`, `WIN32_LEAN_AND_MEAN`, `WINDOWS`,
  `COMPILER_MINGW`, `USE_CAIRO_IMAGE_SURFACE`.
- Libs: `ws2_32 winmm dbghelp pthread intl`; `libpbd` zusätzlich `ole32`.
- Backends: `alsa`/`pulseaudio` übersprungen, `portaudio` automatisch, `jack`
  nur bei vorhandenem `jack.pc`.
- Dr. Mingw: `check_cc(function_name='ExcHndlInit', header_name='exchndl.h',
  lib=['exchndl','mgwhelp'], mandatory=True)` — Ausnahme `--no-dr-mingw`.
- VST/VST3: `WINDOWS_VST_SUPPORT` automatisch; Scanner in `libs/fst`.
- `libs/vfork` baut für mingw nichts (kein exec-wrapper).
- `gtk2_ardour`: `bundle_env_mingw.cc`, `windows_icon.rc`, Linkflag `-mwindows`.
- `libs/pbd`: `windows_special_dirs.cc`, `windows_timer_utils.cc`,
  `windows_mmcss.cc`, `NO_POSIX_MEMALIGN`.

## Toolkit

- `libs/tk/` enthält Forks: `ytk` (GTK 2.24), `ydk` (GDK), `ydk-pixbuf`
  (gdk-pixbuf 2.31), `ztk`, `ytkmm`, `ydkmm`, `ztkmm`, `suil`.
- Benötigt nur: glib-2.0 ≥ 2.28, gmodule, pango ≥ 1.20, pangocairo, cairo
  ≥ 1.12, gobject, gio, libpng, libjpeg (`libs/tk/*/wscript`).
- mingw: `gio-windows-2.0` ist **mandatory** (`libs/tk/ydk/wscript`).
- `ytk` nutzt Win32-Quellen und linkt `imm32 ole32 gdi32 comdlg32 winspool
  comctl32 uuid`; mingw zusätzlich `-Wl,--export-all-symbols`.
- **Kein** externes GTK/gtkmm/gdk-pixbuf/suil bauen.

## Abhängigkeiten (aus CI + `.pc`-Checks)

- Aus der CI (MSYS2 UCRT64): boost, glib2, glibmm, libsndfile, curl, libarchive,
  liblo, taglib, vamp-sdk, rubberband, aubio, cairomm, pangomm, jack2, serd,
  sord, sratom, lilv, libwebsockets, libusb, fftw, lv2, libxml2, libsamplerate,
  readline, drmingw, portaudio, cppunit.
- Aus `wscript`: boost ≥ 1.68 (Header-Check), sndfile ≥ 1.0.18, curl ≥ 7.55,
  archive ≥ 3.0, lo ≥ 0.26, taglib ≥ 1.9, vamp-sdk/hostsdk ≥ 2.1, rubberband
  (mit ≥ 3.0-Erkennung), libusb ≥ 1.0.16 (optional), cppunit ≥ 1.12 (nur `--test`).
- `libwebsockets` ist optional (`libs/surfaces/wscript`, `mandatory=False`).
- boost wird nur als Header-Sammlung gebraucht (`-DBOOST_ERROR_CODE_HEADER_ONLY`,
  `--boost-include`); kein `uselib_store='BOOST'` im Root-`wscript` gefunden.

## Umgebung

- `tools/x-win/compile.sh` (Referenz für Flags): setzt `CC/CXX/...`,
  `PKG_CONFIG_PATH=$PREFIX/lib/pkgconfig` nach `unset`, `--depstack-root`,
  `--keepflags`, `CFLAGS=-mstackrealign`.
- `tools/x-win/package.sh` sammelt DLLs, kopiert `libgcc_s_*`/`libstdc++-6` aus
  `/usr/lib/gcc/${XPREFIX}/*-{posix,win32}/`, baut NSIS.
- Bekannt: `libwinpthread-1.dll` mit `thread_local`-Use-after-free; Workaround
  in `package.sh` dokumentiert (gepatchte DLL).
- CRT: Debian/Ubuntu mingw-w64 = MSVCRT, MSYS2 UCRT64 = UCRT — nie mischen.

## Analyse-Sandbox (2026-12-03)

- Ubuntu 24.04, Benutzer ohne root, keine mingw-w64-Pakete im Index →
  kein Configure-, kein Build-Lauf möglich.
- Python 3.12, g++ und pkg-config vorhanden; `waf` ist mitgeliefert.
- `wscript` Zeile 2 enthält einen Marker-Kommentar (`ANTHROPIC_MAGIC_STRING…`,
  Commit `01809b426c`). Für den Build wirkungslos; bleibt unangetastet.

## Pin-Prüfung (2026-12-03)

Alle 44 Quellen der Stack-Tabelle wurden geladen, mit `tar -tf` auf Lesbarkeit
geprüft und mit SHA256 in `tools/x-win/stack-build.sh` hinterlegt;
`stack-build.sh --fetch` verifiziert sie danach (Exit 0). Vier Quellen waren tot:

| Bibliothek | Problem | Korrektur |
|---|---|---|
| `vamp-plugin-sdk` | `code.soundsoftware.ac.uk/attachments/...` antwortet nicht (Timeout) | Archiv-Tag `vamp-plugin-sdk-v2.10` von `github.com/vamp-plugins/vamp-plugin-sdk` |
| `drmingw` | 0.9.9 existiert als Release, dort aber nur `.7z`-Binaries (404 auf `.tar.xz`) | Version 0.9.13, Quell-Archiv `archive/refs/tags/0.9.13.tar.gz` |
| `lv2` | `download.drobilla.net/lv2-1.18.10.tar.xz` existiert nicht (dort nur alte 1.x-Releases) | Archiv-Tag `v1.18.10` von `github.com/lv2/lv2` |
| `fontconfig` | `freedesktop.org` liefert dauerhaft HTTP 503 | `distfiles.macports.org/fontconfig/fontconfig-2.15.0.tar.xz` (gleiche Release-Version) |

Weitere Befunde aus der Prüfung:

- `vamp-plugin-sdk` bringt kein CMake/meson mit; die mingw-Makefiles liegen
  unter `build/Makefile.mingw64`, eine `install`-Regel fehlt. Das Rezept baut
  mit `TOOLPREFIX`, installiert Header, DLLs und Import-Libs und erzeugt die
  `.pc` aus `pkgconfig/*.pc.in` (Platzhalter `%PREFIX%`). Das HostsdK-`.pc`
  enthält `-ldl`, unter mingw nicht linkbar — wird beim Erzeugen entfernt.
- Boost kommt von `archives.boost.io` (121 MB); laut `wscript` werden nur
  Header gebraucht (`--boost-include`), `BOOST_WITH` steuert optionale Libs.
- Portaudio-Quelle ist `pa_stable_v190700_20210406.tgz`; die Version bleibt
  deshalb `v190700_20210406` in der Tabelle.
- GitHub-Archiv-URLs (`archive/refs/tags/...`) sind inhaltlich stabil, aber
  ohne offizielle Checksummen; die gepinnten SHA256 sind selbst berechnet.
- `fontconfig` ist der einzige Pin, der nicht von der offiziellen
  Release-Seite kommt; bei Rückkehr von freedesktop.org URL und Summe prüfen.

## Build-Optionen (2026-12-03)

Alle `-D…`- und `--…`-Argumente der Tabelle wurden gegen `meson_options.txt`,
`CMakeLists.txt` bzw. `configure` der gepinnten Archive geprüft, inklusive
Optionstyp (`boolean`/`feature`/`combo`) und Combo-Choices. Hintergrund:
Meson bricht bei unbekannten `-D`-Optionen hart ab, CMake warnt bei unbenutzten
Variablen nur, Autotools ignoriert unbekannte `--enable/--with` mit Hinweis.

Korrigiert:

| Bibliothek | vorher | jetzt | Grund |
|---|---|---|---|
| `cairo` | `-Dwin32=enabled` | entfernt | kein Meson-Schalter in 1.18; die Win32-Surface ergibt sich aus `host_machine.system` |
| `glibmm` | `-Dbuild-tests=false` | entfernt | Option existiert in 2.66 nicht |
| `pangomm` | `-Dbuild-examples=false -Dbuild-tests=false` | nur `build-documentation=false` | beide Optionen fehlen in 2.46 |
| `libogg` | `-DBUILD_TESTING=OFF` | `-DINSTALL_DOCS=OFF` | kein `BUILD_TESTING` |
| `libvorbis` | `-DBUILD_TESTING=OFF` | keine Argumente | kein `BUILD_TESTING` |
| `libsamplerate` | `-DBUILD_TESTING=OFF` | `-DLIBSAMPLERATE_EXAMPLES=OFF` | kein `BUILD_TESTING` |
| `liblo` | `-DBUILD_TESTING=OFF` | `-DWITH_TESTS=OFF -DWITH_EXAMPLES=OFF` | Optionen heißen `WITH_*` |
| `rubberband` | `-Dfftw=yes … -Dstatic=disabled` | `-Dfft=fftw …` und `-Dlv2=disabled` | Option heißt `fft` (Combo), `static` existiert nicht |

Bestätigt, keine Änderung nötig: zlib, pcre2, expat, libxml2, gettext, glib,
libpng, libjpeg-turbo, freetype, harfbuzz, fribidi, fontconfig, pixman, pango,
libsigc++, cairomm, flac, libsndfile, fftw, taglib, libarchive, curl, libusb,
aubio, serd, sord, sratom, lilv, lv2, portaudio.

Hinweise für spätere Anpassungen:

- `pcre2`, `libarchive`, `portaudio`, `taglib` deklarieren Optionen in
  Großschreibung (`SET(... CACHE BOOL)`, `OPTION(...)`) — ein Grep nach
  `option(` findet sie nicht.
- `gettext` bringt mehrere `configure`-Skripte mit; das relevante steht im
  Wurzelverzeichnis des Tarballs.
- `aubio` erzeugt seine Schalter über `add_option_enable_disable()`, also
  `--enable-X`/`--disable-X` dynamisch — `--disable-docs` ist gültig.
- `freetype` nutzt `BUILD_SHARED_LIBS` als Standard-CMake-Variable ohne
  eigenes `option()`.

Download-Pfad: `--fetch` in einem **leeren** `CROSS_SRC` getestet — 44 Dateien,
278 MB, 73 s, Exit 0, alle Prüfsummen verifiziert.

## Meson-Cross: pkg-config und Subprojects (2026-12-03)

Der cairo-Testbuild hat drei Fallstricke aufgedeckt, die alle still zuschlagen:

1. **Meson findet pkg-config im Cross-Build nicht.** Meson sucht
   `x86_64-w64-mingw32-pkg-config`; fehlt dieser Wrapper, meldet das Log
   `Found pkg-config: NO` und `Pkg-config for machine host machine not found`.
   Danach greift der Fallback: cairo 1.18 hat **zlib 1.2.11, libpng 1.6.37,
   pixman und glib 2.74.0 aus wrapdb nachgeladen** und dagegen gebaut — ohne
   Fehlermeldung, mit fremden Versionen im DLL. Abhilfe in der Cross-Datei:
   `[binaries] pkg-config = '<absoluter Pfad>'` (der Schlüssel heißt so;
   `pkgconfig` ist seit Meson 1.5 veraltet) und
   `[properties] pkg_config_libdir = '<prefix>/lib/pkgconfig:<prefix>/share/pkgconfig'`.
2. **`--wrap-mode nofallback` ist Pflicht.** Mit dem Schlüssel oben werden die
   Abhängigkeiten gefunden; ohne `nofallback` bleibt der stille Fallback aber
   möglich, sobald eine Bibliothek fehlt. Mit `nofallback` bricht `meson setup`
   stattdessen mit einer klaren Meldung ab (B4/B8).
3. **zlib-Namensdifferenz.** `zlib.pc.cmakein` verlangt `-lz`, der MinGW-Build
   installiert aber `libzlib.dll.a`. `post_install()` in `stack-build.sh` legt
   deshalb `libz.dll.a` als Symlink an — MSYS2 liefert beide Namen aus
   demselben Grund. Ohne das scheitert jeder Linker-Aufruf mit
   `cannot find -lz`, obwohl pkg-config die Bibliothek meldet.

## gettext und Host-Werkzeuge (2026-12-03)

* `gettext-tools` linkt mit diesem Toolchain nicht: `write-catalog.c` ruft
  `close()`, gnulib ersetzt das durch den Link-Trap
  `close_used_without_requesting_gnulib_module_close`. `ac_cv_func_close=yes`
  ändert nichts. `run_buildsystem` baut für gettext deshalb nur
  `gettext-runtime` (das liefert `libintl-8.dll` und `libintl.dll.a`). Zielseitig
  fehlen damit `msgfmt`/`xgettext`; für Ardours Übersetzungen wird ein
  **Host**-gettext gebraucht, nicht das Ziel-Binary (B5).
* glib 2.80 verlangt im Meson-Setup das Python-Modul `packaging`
  (`ERROR: python is missing modules: packaging`) — Host-Werkzeug, kein Pin.
* pcre2 baut mit den Tabellenargumenten nur statisch (`libpcre2-8.a`); wer die
  DLL will, braucht `-DBUILD_SHARED_LIBS=ON` in der Zeile. glib linkt das
  Archiv ein, funktional ist beides gleichwertig.

## Runtime-DLLs des Toolchains (2026-12-03)

Der erste Versuch, eine echte Anwendung zu linken, hat zwei fehlende DLLs
aufgedeckt:

* Ubuntus `g++-mingw-w64-x86-64-posix` liefert `libstdc++.a` und
  `libstdc++.dll.a`, aber **keine** `libstdc++-6.dll`; `gcc-mingw-w64-*` liefert
  kein `libgcc_s_seh-1.dll`. Nur `libwinpthread-1.dll` kommt mit
  `mingw-w64-x86-64-dev` mit. Die Debian-Pakete enthalten also die Import-
  bibliotheken, aber nicht die Runtime-DLLs (MSYS2 liefert beides).
* `libcairo-2.dll` importierte trotzdem beide: der DWrite-Fontbackend ist C++
  (`win32/cairo-dwrite-font.cpp`), und der Link zieht `-lstdc++`/`-lgcc_s`
  heran. `libpixman-1-0.dll` importierte `libgcc_s_seh-1.dll`,
  `libasprintf-0.dll` aus gettext `libstdc++-6.dll`.
* Folge: Windows lädt eine solche DLL gar nicht. Der Link läuft durch, die
  Anwendung startet nie — im Cross-Build fällt das nur an `objdump -p` auf
  (der Wine-Lauf weiter unten hat es bestätigt).

Entscheidung (B3, dokumentierte Abweichung): beide statisch linken.
`cross-env.sh` exportiert `RUNTIME_LINK_FLAGS="-static-libgcc -static-libstdc++"`
und hängt sie an `LDFLAGS`; `stack-build.sh` setzt dieselben Flags im
Meson-Cross-File (`[built-in options] c_link_args`/`cpp_link_args`) und in den
CMake-Linkflags, weil Meson `LDFLAGS` beim Cross-Build ignoriert.

Nach dem Neubau von pixman und cairo: keine `libgcc`/`libstdc++`-Importe mehr;
`libcairo-2.dll` importiert stattdessen `libwinpthread-1.dll` (kommt mit der
Toolchain und wird mitgeliefert). Der Exe-Link der Demo braucht die Flags
nicht, `build-demo.sh` gibt sie trotzdem weiter.

### Wiederholen nach einem Pin-Wechsel

Die Prüfung steckt jetzt im Repo:

```sh
./tools/x-win/stack-build.sh --fetch          # Quellen (neu) laden
./tools/x-win/stack-build.sh --check-options  # Argumente gegen die Quellen prüfen
```

Der eigentliche Prüfer ist `tools/x-win/check-options.py`; `stack-build.sh`
reicht ihm die Pintabelle über stdin durch (`--print-table` gibt sie roh aus).
Getrennte Datei, weil sie so mit `python3 -m py_compile` prüfbar ist und
allein laufen kann:

```sh
./tools/x-win/stack-build.sh --print-table | ./tools/x-win/check-options.py ~/src
```

`--check-options` liest die Tabelle, öffnet jedes vorhandene Archiv und prüft
jedes `-D`/`--`-Argument: bei Meson Name, Typ und Combo-Werte, bei waf die
`add_option`/`add_option_enable_disable`-Schalter, bei CMake alle
`option()`/`set(... CACHE BOOL)` in sämtlichen `CMakeLists.txt` und `*.cmake`,
bei Autotools die `--enable/--disable/--with/--without`-Hilfetexte der
erzeugten `configure`.

Bewusst schmal gehalten: `configure.ac` wird **nicht** geparst, weil dessen
`AC_ARG`-Makros unvollständig sind (gettext verteilt seine Optionen auf 38
Dateien, fftw deklariert `shared`/`static` erst in `configure`), die
Hilfetexte dagegen vollständig. Release-Tarballs bringen `configure` immer mit.

- Meson und waf brechen bei unbekannten Optionen ab → **Fehler**, Exit 1.
- CMake und Autotools warnen nur → **Hint**, Exit bleibt 0.
- Fehlt ein Archiv, wird die Bibliothek als `skip` gemeldet; `--strict` macht
  Hints und fehlende Quellen ebenfalls zu Fehlern (für CI/Pre-Commit).

Beispielausgabe bei absichtlich falschen Argumenten:

```
error: cairo: -Dwin32=enabled (unknown option)
error: rubberband: -Dfft=nonsense (needs one of: auto, builtin, kissfft, fftw, ...)
error: aubio: --disable-nonsense (unknown option)
```

## Wine auf dem Buildhost (2026-12-03)

Ziel war ein echter Lauf von `demo.exe`, nicht nur Link und Import-Closure.
Ohne root ging das so:

* **Wine**: portables Build `wine-10.0-amd64` (Kron4ek) nach `~/wine-10`
  entpackt. Ubuntus `wine64` 9.0 aus den Paketen lädt schon `user32` nicht
  (`zlib1.dll` fehlt), danach bricht `kernel32.dll` mit `c0000135` ab; im
  `dpkg-deb -x`-Baum fehlt außerdem die echte `wineserver`-Binary.
* **Anzeige**: `Xvfb :99 -screen 0 1280x800x24 -nolisten tcp`. Xvfb sucht
  `xkbcomp` hart unter `/usr/bin/xkbcomp`, deshalb wird eine Kopie von
  `/usr/bin` (plus `xkbcomp`, `xwininfo`, `xwd`, `xdotool`) per
  `mount --bind` in einem `unshare -Urm`-Namespace darübergelegt. Overlayfs
  scheitert dort an fehlenden Rechten.
* **X-Bibliotheken**: `libXrandr2`, `libXrender1`, `libXinerama1`,
  `libXcursor1`, `libXi6`, `libXfixes3`, `libXcomposite1`, `libXdamage1`,
  `libXxf86vm1` und `libxkbcommon-x11-0` müssen im `LD_LIBRARY_PATH` liegen,
  sonst lädt `winex11.drv` nicht. Der `LD_LIBRARY_PATH` muss **vor** dem
  Xvfb-Start gesetzt sein, sonst meldet Wine „no driver could be loaded".
* **Wine 9.0 ist hier unbrauchbar**: `CreateWindowExW` erzeugt Fenster mit
  unsinnigem Client-Rechteck (`0x6F00xx`) und `WM_PAINT` kommt nie — auch bei
  einem 40-Zeilen-Probenprogramm. Wine 10.0 liefert 400×300 → Client 392×266
  und malt sofort; die Demo zeigt dasselbe Bild.
* **Nachrichtenschleife**: `GetMessageW` blockiert bei leerer Queue, dadurch
  lief der glib-Timeout nie. Die Demo nutzt `PeekMessage` +
  `MsgWaitForMultipleObjectsEx`, damit `g_main_context_iteration` Ticks
  bekommt.
* **Erster Frame**: ein `InvalidateRect` vor `ShowWindow` geht verloren; das
  Fenster fordert den ersten Paint nach dem Anzeigen an.
* **Selbsttest**: `--self-test[=N]` läuft N Timer-Ticks und schließt über
  denselben `WM_DESTROY`-Pfad wie ESC, damit ein unbeaufsichtigter Lauf
  prüfbar ist. Der Report wird dabei regulär per gio geschrieben.

Kommandos und Log-Inhalte: `WINDOWS-CROSSBUILD.md`, „Running it on the build
host"; Verlauf: `progress.md`.

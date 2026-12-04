# Fortschritt — Windows-Cross-Build (Linux → Windows x86_64)

Datiertes, append-only Protokoll. Neue Einträge oben unter „Verlauf“ einfügen,
die Status-Tabelle jeweils aktualisieren. Details und Begründungen stehen in
`PLAN.md`, offene Punkte in `TODO.md`, technische Befunde in `NOTES.md`.

## Status nach Meilensteinen

| Stufe | Inhalt | Status |
|---|---|---|
| — | Analyse (Build-System, Abhängigkeiten, Windows-Codepfade) | **fertig** |
| — | Regelwerk für Agenten (`AGENTS.md`) | **fertig** |
| — | Host-Umgebung (`tools/x-win/cross-env.sh`) | **fertig**, Syntax geprüft, Laufzeit ungetestet |
| — | Stack-Builder (`tools/x-win/stack-build.sh`) | **fertig** (Tabelle + Modi geprüft, kein Vollbau) |
| — | Lauffähige Anwendung gegen den Stack (`demo.exe`) | **fertig** — läuft unter Wine 10, Selbsttest und interaktiv |
| — | CI auf GitHub Actions | **fertig** — grüner Lauf 47219279502 (`script checks` + `cross build and Wine run`, per `workflow_dispatch`) |
| M0 | Toolchain-Nachweis (posix, TLS, PE32+ Hello-World) | **fertig** (ohne root, per `apt-get download`) |
| M1 | `./waf configure --dist-target=mingw` bis zur ersten Dep-Lücke | **nicht begonnen** |
| M2 | Basis-Stack inkl. glib/gio | **fertig** |
| M3 | Grafik-Stack + Toolkit-Forks | **teilweise** (pixman, cairo, libpng fertig) |
| M4 | Audio-/Plugin-Stack, Configure vollständig grün | **nicht begonnen** |
| M5 | Vollbau, Bundle, Nachweise | **nicht begonnen** |

## Verlauf

### 2026-12-04 — Artefakt ohne zweite Exe, Download im Release, master zurückgesetzt

**Erledigt** — Der Artefaktpfad enthielt zusätzlich zu `win-run/ardour/**`
noch `build/gtk2_ardour/ardour*.exe`; damit lag dieselbe Exe zweimal im
Download, einmal ohne DLLs und Daten daneben. Der Pfad ist entfernt, der Job
lädt nur noch den Baum hoch, den das Gate gestartet hat. Neu ist ein Schritt
„publish the runnable tree as a release“: er packt diesen Baum als
`ardour-cross-windows-x86_64.tar.xz` und hängt ihn an die Prerelease
`windows-cross-latest` (`gh release upload --clobber`, Notizen mit Commit und
Run-Link). Der Job hat dafür `contents: write`, auf `pull_request` läuft der
Schritt nicht. Die `README` nennt jetzt Download, Entpacken und Start.

**master** — Der Ref stand auf `8412939aa1` (drei Commits über `8084ea51ae`:
`0337707037`, `f1bd72aba4`, `8412939aa1`; Inhalt identisch mit `8084ea51ae`,
Tree `3b37e12a18`). `8084ea51ae` ist Vorfahre des Tips, ein Vorwärts-Update
also unmöglich; der Ref wurde erzwungen auf
`8084ea51ae1580dc73f2e16fddc0afdf20061838` gesetzt. Die drei Commits bleiben
über den Arbeitsbranch erreichbar, es ging kein Objekt verloren.

**Grüner Lauf** —
[47411281735](https://github.com/kai1973i/ardour/actions/runs/47411281735),
Commit `0423b35346`: 19:43:36 → 20:18:23 UTC, Job 34:44 min (Stack-Cache 7 s,
configure 3 s, Build 29:44 min/1784 s, install 6 s, Bundle 8 s, Strip 1 s:
1,6 G → 156 M, Wine-Setup 10 s, Gate 133 s PASS, Release 34 s, Upload 12 s).
Gate: `ardour-9.10.181.exe`, Banner `Ardour9.10.181 (built using
9.10-181-g0423b35346 and GCC version 13-posix)`, `--version` Exit 0,
Device-Erkennung, keine Ladefehler. Artefakt `ardour-cross-build`: 53.847.794
Bytes (51,3 MiB), **1347 Dateien** statt 1348 — genau die entfernte Exe; die
Protokollzeile des Schritts listet nur `config.log`, `imports.txt`,
`win-run/ardour/**`, die drei Logs und `win-log`. Release-Asset:
`ardour-cross-windows-x86_64.tar.xz`, 30.153.016 Bytes (29 MiB), Inhalt 1617
Einträge: `ardour/bin` (75, darunter **eine** `ardour-9.10.181.exe`),
`ardour/lib` (64, inkl. `gtk-2.0/engines/libclearlooks.dll`), `ardour/share`
(1477). Kein `build/`-Pfad im Archiv.

**Offen** — Start auf echtem Windows weiterhin ungeprüft; die Release-Notizen
und das Asset werden von jedem grünen Push-Lauf ersetzt, ein Lauf auf
`pull_request` schreibt nichts.

### 2026-12-04 — Artefakt ist der lauffähige Baum, fehlende Theme-Engine behoben

**Erledigt** — `tools/x-win/bundle-ardour-for-wine.sh` legt jetzt
`lib/gtk-2.0/engines/libclearlooks.dll` ab; das ist der Pfad, den die mitgebaute
GTK aus `<root>/lib/gtk-2.0/engines` ableitet (`_gtk_get_libdir ()` in
`libs/tk/ytk/gtkmain.c` nimmt das Verzeichnis der ytk-DLL, hier `bin/`, und hängt
`lib` an), und Ardours rc-Dateien verlangen `clearlooks`. Der Job strippt den
Baum danach (`--strip-all`, nur Sections/Symboltabelle) und lädt `win-run/ardour/**`
mit hoch, also `bin/`, `lib/ardour9/`, `lib/gtk-2.0/` und `share/ardour9/`. Das
Gate wertet `Unable to locate theme engine` jetzt als Ladefehler.

**Befunde** — Bis `0337707037` enthielt das Artefakt nur
`build/gtk2_ardour/ardour-*.exe` und Logs. Wer diese Datei startet, bekommt
fehlende Bibliotheken: die eigenen DLLs, die Stack-DLLs, `lib/ardour9` und
`share/ardour9` waren nie im Download. Der Theme-Engine-Hinweis aus Lauf
`47378507524` war dieselbe Fehlerklasse (Modul nicht gefunden), nur ohne
Startabbruch. Debug-Builds sind 1,6 G groß, davon ist die Exe der größte Teil;
deshalb wird vor dem Gate gestrippt, damit das Artefakt derselbe Baum ist, den
das Gate gestartet hat.

**Grüner Lauf** —
[47399682646](https://github.com/kai1973i/ardour/actions/runs/47399682646), Commit
`48c1828607`: Job 34:20 min (Stack-Cache-Hit 6 s, configure 2 s, Build 29:36
min/1776 s, install 6 s, Bundle 9 s, Strip 2 s: 1,6 G → 156 M, Wine-Setup 7 s,
Gate 133 s, Upload 17 s). Layout: 74 Dateien in `bin/`, 47 in `lib/ardour9/`,
1 Theme-Engine, 1226 in `share/ardour9/`. Banner
`Ardour9.10.179 (built using 9.10-179-g48c1828607 and GCC version 13-posix)`,
`--version` Exit 0, `system_config` aus dem Bundle geladen, Device-Erkennung nach
55 ms, keine `[ERROR]`-Zeilen, kein Theme-Engine-Hinweis mehr. Artefakt
`ardour-cross-build`: 212.914.187 Bytes (203 MiB), 1348 Dateien, darunter der
komplette Baum.

**Offen** — Session-Erzeugung, Audiofluss und UI-Bedienung bleiben ungeprüft,
der Prozess wird nach den Markern beendet. Ein Start auf echtem Windows ist
nicht Teil der CI; das Gate läuft unter Wine.

**Nachweise** — Job-Log des Laufs 47399682646 (Schritte „bundle Ardour for the
Wine run", „strip the bundle to its runtime files", „run the built Ardour under
Wine (gate)"), Artefakt-ID 15878613247; `WINDOWS-CROSSBUILD.md`, Abschnitt
„B5: the built program runs".

### 2026-12-03 — CI läuft grün auf GitHub (Lauf 47219279502, workflow_dispatch)

**Belegt:** [Lauf 47219279502](https://github.com/kai1973i/ardour/actions/runs/47219279502)
auf `kai1973i/ardour`, Branch `freebuff/d9551aecddfb703f9be0886a`, Commit
`1a11e54318`, Event `workflow_dispatch` — der Lauf gehört zum Branch-Kopf, und
zwar über den manuellen Trigger, nicht über den Push-Filter. Beide Jobs grün:
`script checks` 22:37:25–22:37:58 UTC (33 s), `cross build and Wine run`
22:37:25–22:44:04 UTC (6:39 min); darin Stack-Bau 22:38:23–22:42:11 (3:48 min),
Gate 22:42:17–22:43:58 (1:41 min), Screenshot 0 s, Upload 3 s.

**Artefakt `windows-cross-demo`** (5.842.230 Bytes, 25 Dateien) heruntergeladen
und geprüft: `win-build/demo/demo-stack.log` mit `mode: self-test`, glib 2.80.4,
cairo 1.18.0, 12 DLLs neben der Exe, `timer ticks: 150`, `paints: 150 (cairo
errors: 0)`, `frames drawn: 150`; `wine-demo.png` (1280×800, 47.831 Bytes,
PNG-Signatur geprüft) zeigt das Fenster mit der Sinuskurve; dazu `wine-demo.xwd`,
`demo.exe` + 11 DLLs und neun Bauprotokolle unter `win-log/`.

Der Doku-Commit, der diesen Absatz trägt, ändert nur `progress.md` und
`WINDOWS-CROSSBUILD.md`; `git diff 1a11e54318 HEAD -- .github tools` ist leer,
der Branch-Kopf läuft also genau den Code, den der Lauf geprüft hat.

**Drei Fehler bis dahin, jeder am Log belegt:**

1. `workflow_dispatch` meldete „Workflow 'windows-cross-demo.yml' not found“,
   solange der Workflow nur als Datei auf dem Branch lag; GitHub registriert
   Workflows vom Default-Branch (`master`). Auslöser ist deshalb `push` auf alle
   Branches, der Pfadfilter bleibt. **Nachtrag:** nach den Push-Läufen nimmt
   GitHub den Workflow auch am Feature-Branch an — der Dispatch gegen
   `ref=freebuff/d9551aecddfb703f9be0886a` startet Läufe wie 47219279502. Der
   Trigger bleibt deklariert und ist spätestens mit dem Merge garantiert
   verfügbar.
2. glib brach mit `Dependency 'intl' is required but not found` ab — Meson
   ignoriert `CPPFLAGS`/`LDFLAGS` im Cross-Build; `stack-build.sh` schreibt
   jetzt `c_args`/`cpp_args` und `c_link_args`/`cpp_link_args` ins Cross-File.
3. Das Gate brach nach exakt 300 s ab: im leeren Prefix hängt Wine 10 in
   `rundll32 setupapi,InstallHinfSection ... wine.inf` und startet die Anwendung
   nie. `verify-demo-run.sh` macht jetzt einen begrenzten Warm-up
   (`timeout 90 wine64 wineboot -u`, danach `wineserver -k`); anschließend läuft
   der Selbsttest in rund 3 s. Lokal gegen ein leeres Prefix reproduziert und
   mit demselben Skript behoben.

### 2026-12-03 — CI für den Windows-Cross-Build (GitHub Actions)

**Neu:** `.github/workflows/windows-cross-demo.yml` und
`tools/x-win/verify-demo-run.sh`. Der Workflow baut auf `ubuntu-24.04` den
Stack-Teil, den die Demo braucht (zlib, libffi, pcre2, libiconv, gettext,
glib, libpng, pixman, cairo), linkt `demo.exe` samt DLLs und startet ihn unter
portablem Wine 10 mit `xvfb-run`.

**Gate:** `verify-demo-run.sh <dir> <ticks>` verlangt Exit 0, die per gio
geschriebene `demo-stack.log` und darin exakt `mode: self-test`,
`timer ticks: N`, `paints: N (cairo errors: 0)`, `last cairo status: no error
has occurred`, `frames drawn: N` sowie glib- und cairo-Version. Mit
`DEMO_SCREENSHOT=<datei.xwd>` greift es während des Laufs den X-Root ab; der
Workflow wandelt das in ein PNG und lädt Log, Exe, DLLs und Screenshot als
Artefakt `windows-cross-demo` hoch.

**Lokal geprüft:** der Gate gegen den frischen Build aus `/tmp/demo-run`:

```
$ verify-demo-run.sh /tmp/demo-run 60
verify-demo-run: demo.exe exit status 0
... timer ticks: 60 / paints: 60 (cairo errors: 0) / frames drawn: 60
verify-demo-run: ok - 60 timer ticks, 60 paints, glib und cairo erfasst
Exit 0, xwd 4,1 MB geschrieben
```

Gegenprobe mit einer Exe ohne Report (`/tmp/negt/demo.exe`):

```
verify-demo-run: the report /tmp/negt/demo-stack.log was not written
Exit 1
```

Das Workflow-YAML ist mit PyYAML geparst (zwei Jobs, zehn Schritte im
`demo`-Job); der echte Runner-Lauf steht im Eintrag darüber.

### 2026-12-03 — `demo.exe` läuft wirklich (Wine 10, Xvfb)

**Laufumgebung ohne root:** portables Wine 10 (Kron4ek `wine-10.0-amd64`),
dazu `Xvfb` und die X11-Bibliotheken aus den Ubuntu-Paketen per
`apt-get download` + `dpkg-deb -x` in ein privates Verzeichnis. `xkbcomp` muss
unter `/usr/bin/xkbcomp` liegen; das erledigt ein `mount --bind` in einem
User-/Mount-Namespace (`unshare -Urm`), weil auf dem Host kein root möglich ist.

**Belege (frischer Build in leerem Zielverzeichnis):**

```
$ wine64 /tmp/demo-run/demo.exe --self-test=150 ; echo $?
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

Interaktiv (Start ohne Argument, Linksklick-Ziehen, danach ESC per `xdotool`):

```
mode: interactive
timer ticks: 89
paints: 91 (cairo errors: 0)
frames drawn: 89          (Fußzeile: amplitude 0.36 nach dem Ziehen)
Exit 0
```

Screenshots: `artifacts/wine-demo-selftest.png`, `artifacts/wine-demo-interactive.png`
(nicht eingecheckt).

**Was dabei gebrochen ist (alles behoben):**

1. Ubuntu-Wine 9.0 lädt `user32` nicht, weil `zlib1.dll` fehlt; danach bricht
   `kernel32.dll` mit `c0000135` ab. Portables Wine 10 umgeht das.
2. Wine 9.0 erzeugt Fenster mit unsinniger Client-Größe (0x6F00xx) und malt
   nie — auch ein nacktes Win32-Probenprogramm. Mit Wine 10 stimmen
   Geometrie und WM_PAINT.
3. `GetMessageW` blockiert bei leerem Fenster, dadurch lief der glib-Timeout
   nie. Die Schleife nutzt jetzt `PeekMessage` + `MsgWaitForMultipleObjectsEx`.
4. `InvalidateRect` vor `ShowWindow` wird verschluckt; der erste Frame wird
   jetzt nach dem Anzeigen angefordert.
5. Ohne `LD_LIBRARY_PATH` auf `winex11.so`/`ntdll.so` lädt der X-Treiber nicht.

### 2026-12-03 — Lauffähige Anwendung gegen den Stack

**Neu:** `tools/x-win/demo/demo.c` und `tools/x-win/build-demo.sh`. Die
Anwendung ist ein echtes Win32-Fenster, das über cairos Win32-Surface malt,
von einem glib-Timeout im Win32-Message-Pump animiert wird und beim Schließen
per gio eine `demo-stack.log` neben die Exe schreibt. Linksklick-Ziehen ändert
die Amplitude, ESC beendet.

**Belege:**

```
demo.exe: PE32+ executable (GUI) x86-64, for MS Windows, 19 sections
Importe:  GDI32 KERNEL32 msvcrt USER32 libcairo-2 libgio-2.0-0
          libglib-2.0-0 libgobject-2.0-0
Beilage:  libcairo-2 libffi-8 libgio-2.0-0 libglib-2.0-0 libgmodule-2.0-0
          libgobject-2.0-0 libiconv-2 libintl-8 libpixman-1-0 libpng16
          libwinpthread-1 libzlib
```

Jeder Nicht-System-Import löst sich im Zielverzeichnis auf; `build-demo.sh`
endet mit Fehler, wenn ein Import offen bleibt. **Nicht gestartet**: der
Buildhost hat weder Windows noch Wine.

**Was gebrochen ist:** der erste Link erzeugte eine Exe, die auf Windows nicht
lädt — `libcairo-2.dll` importierte `libstdc++-6.dll` und
`libgcc_s_seh-1.dll`, und Ubuntus mingw-w64-Pakete enthalten diese Runtime-DLLs
nicht. Behoben durch statisches `libgcc`/`libstdc++` (`RUNTIME_LINK_FLAGS` in
`cross-env.sh`, Meson-Cross-File und CMake-Flags in `stack-build.sh`), danach
pixman und cairo neu gebaut. Details in `NOTES.md`.

**Offen:** pango/freetype/fontconfig/harfbuzz/fribidi, gdk-pixbuf, die
C++-Bindings und die Toolkit-Forks; `./waf configure` weiterhin nicht gelaufen.

### 2026-12-03 — Testbuild Stufe 3: Vorstufen und glib

**Gebaut:** pcre2 10.44 (cmake), libiconv 1.17 (autotools), gettext 0.22.5
(autotools, nur `gettext-runtime`), glib 2.80.4 (meson).

**Belege:** `libglib-2.0-0.dll`, `libgobject-2.0-0.dll`, `libgio-2.0-0.dll`,
`libgmodule-2.0-0.dll` sind `PE32+ … x86-64`. `libgio` importiert nur
System-DLLs (ADVAPI32, DNSAPI, IPHLPAPI, KERNEL32, msvcrt, ole32, SHELL32,
SHLWAPI, USER32, WS2_32) plus `libintl-8.dll`, `libzlib.dll`,
`libglib-2.0-0.dll`, `libgmodule-2.0-0.dll`, `libgobject-2.0-0.dll`.
Damit ist die M2-Bedingung erfüllt:

```
glib-2.0 2.80.4  gobject-2.0 2.80.4  gio-2.0 2.80.4
gio-windows-2.0 2.80.4  gmodule-2.0 2.80.4
```

Prefix jetzt: 18 DLLs, 36 MB.

**Was gebrochen ist:**

1. **gettext-Werkzeuge linken nicht.** `gettext-tools/src/write-catalog.c` ruft
   `close()`; gnulib macht daraus einen Link-Trap
   (`close_used_without_requesting_gnulib_module_close`). `ac_cv_func_close=yes`
   hilft nicht. Da die Zielseite nur `libintl` braucht und Ziel-`.exe`-Werkzeuge
   unter Linux ohnehin nicht laufen (B5), baut `run_buildsystem` für gettext
   nur `gettext-runtime`.
2. **glib braucht das Python-Modul `packaging`** (Host-Werkzeug, kein Pin):
   `meson.build:2422: ERROR: python is missing modules: packaging`. Als
   `python3-packaging` 24.0 per `apt-get download` + `dpkg -x` nachgezogen und
   über `PYTHONPATH` bereitgestellt.
3. **pcre2 baut nur statisch** (`libpcre2-8.a`), weil die Zeile kein
   `-DBUILD_SHARED_LIBS=ON` setzt. Für glib reicht das (das Archiv landet im
   DLL), aber es ist eine bewusste Abweichung vom DLL-Stack und im Abschnitt
   "Bekannte Stolpersteine" festgehalten.

**Offen:** pango/cairo-Toolkit-Kette bis ytk, gdk-pixbuf und die C++-Bindings;
`boost` und `vamp-plugin-sdk` weiterhin ungetestet; Ardour selbst nicht
konfiguriert.

### 2026-12-03 — Testbuild Stufe 2: cairo mit echten pkg-config-Abhängigkeiten

**Drei Blocker, alle drei im Gerüst behoben:**

1. Meson fand kein pkg-config (`Found pkg-config: NO`, es sucht
   `x86_64-w64-mingw32-pkg-config`) und baute stillschweigend **zlib 1.2.11,
   libpng 1.6.37, pixman und glib 2.74.0 aus wrapdb** statt unserer Pins.
   → `pkg-config` und `pkg_config_libdir` in die Meson-Cross-Datei.
2. Auch danach blieb der stille Fallback möglich → `--wrap-mode nofallback`
   in `build_meson`, damit eine fehlende Abhängigkeit laut scheitert.
3. `ld: cannot find -lz`: `zlib.pc.cmakein` verlangt `-lz`, installiert wird
   `libzlib.dll.a` → `post_install()` legt `libz.dll.a` als Symlink an.

**Ergebnis:** `libcairo-2.dll` (1,6 MB, PE32+ x86-64) mit Importen nur auf
System-DLLs (GDI32, KERNEL32, MSIMG32, ole32, USER32, msvcrt) und auf unsere
eigenen Bibliotheken (`libpixman-1-0.dll`, `libpng16.dll`, `libzlib.dll`,
`libstdc++-6.dll`, `libgcc_s_seh-1.dll`) — keine Fremdversionen mehr.
`pkg-config --modversion cairo` = 1.18.0; 15 `.pc`-Dateien im Prefix.
Der komplette `--build cairo` über das Skript läuft durch (rund 7 min bei
2 Kernen), der `post_install`-Hook wurde einzeln nachgewiesen (Alias löschen,
zlib neu bauen, Alias wieder da).

**Offen:** glib fehlt noch (braucht pcre2, libiconv, gettext, libffi sowie
native Generator-Werkzeuge) — der nächste sinnvolle Schritt.

### 2026-12-03 — Erster echter Testbuild: zlib, libffi, pixman, libpng

**Toolchain ohne root beschaffbar.** Die frühere Annahme „kein mingw-w64 im
Image, kein root" war ungenau: das Image hat schlicht **keine apt-Quellen**
(`/etc/apt/sources.list.d` leer), daher war der Index leer. Mit eigenem
Listenverzeichnis geht es ohne root:

```sh
apt-get -o Dir::State::lists=/tmp/apt/lists \
        -o Dir::Etc::sourcelist=/tmp/apt/etc/sources.list update
apt-get -o … download gcc-mingw-w64-x86-64-posix g++-mingw-w64-x86-64-posix \
        gcc-mingw-w64-base binutils-mingw-w64-x86-64 \
        mingw-w64-x86-64-dev mingw-w64-common
dpkg -x <paket>.deb /tmp/mingw
```

- Die unsuffigierten Treibernamen (`x86_64-w64-mingw32-gcc` usw.) legt sonst
  `update-alternatives` an; ohne root durch Symlinks auf `*-posix` ersetzt.
- GCC ist relokierbar (alle Suchpfade relativ zum Binary), deshalb genügt das
  entpackte `/tmp/mingw/usr` als PATH-Eintrag — kein Chroot, kein Fakeroot.
- Host-Werkzeuge fehlten ebenfalls: cmake 3.30.5 (offizielles Tarball),
  ninja 1.12.1 (GitHub-Release), meson 1.5.1 (sdist, Wrapper auf `meson.py`).

**Gebaute Bibliotheken** (`--build`, Quellen aus dem Pin-Cache):

| Bibliothek | System | Ergebnis |
|---|---|---|
| zlib 1.3.1 | cmake | `libzlib.dll`, `libzlib.dll.a`, `libzlibstatic.a`, `zlib.pc` |
| libffi 3.4.6 | autotools | `libffi-8.dll`, `libffi.dll.a`, `libffi.pc` |
| pixman 0.43.4 | meson | `libpixman-1-0.dll`, `libpixman-1.dll.a`, `pixman-1.pc` |
| libpng 1.6.43 | cmake | `libpng16.dll`, importiert `libzlib.dll` |

Alle vier: `file` meldet `PE32+ executable (DLL) … x86-64`; die Importe sind
nur `KERNEL32.dll` und `msvcrt.dll` (libpng zusätzlich `libzlib.dll`), also
MSVCRT wie in B3 gefordert und keine Unix-DLLs. libpng fand zlib über
`CMAKE_FIND_ROOT_PATH` (`-- Found ZLIB: /tmp/stack/lib/libzlib.dll.a`), die
Abhängigkeitskette im Prefix funktioniert.

**Dabei gefundener Fehler (behoben):** `lookup()` machte `return 0` innerhalb
von `rows | while …`. Die Subshell schloss damit die Pipe, `rows` bekam
SIGPIPE und `set -euo pipefail` beendete den Lauf mit Status 141 — ohne eine
Zeile Ausgabe und ohne Log. Jetzt liest `lookup()` alle Zeilen.

**Grenzen:** kein glib/pango/cairo, kein `./waf configure`, keine
Wine-Ausführung. Die Sonderrezepte `boost` (custom) und `vamp-plugin-sdk`
(`Makefile.mingw64`) sind weiterhin ungetestet.

### 2026-12-03 — Build-Optionen gegen die gepinnten Releases geprüft

**Erledigt**

- Alle `-D…`/`--…`-Argumente gegen `meson_options.txt`, `CMakeLists.txt` und
  `configure` der gepinnten Archive geprüft, inklusive Optionstyp und
  Combo-Choices (Meson bricht bei unbekannten Optionen hart ab).
- Acht Zeilen korrigiert: `cairo` (`win32` gibt es nicht), `glibmm`
  (`build-tests`), `pangomm` (`build-examples`/`build-tests`), `libogg`,
  `libvorbis`, `libsamplerate`, `liblo` (kein `BUILD_TESTING`), `rubberband`
  (`fft` statt `fftw`, kein `static`).
- Übrige 30 Zeilen bestätigt; zahlreiche Scanner-Fehlalarme einzeln im
  Quellbaum widerlegt (Großschreibung, dynamische waf-Helfer).

**Nachweise**

- Meson-Prüfung nach der Korrektur: 0 Abweichungen (vorher 6 Unbekannte).
- `--fetch` in einem leeren `CROSS_SRC`: Exit 0, 44 Dateien, 278 MB, 73 s,
  alle Prüfsummen verifiziert — der Download-Pfad läuft durch.

**Offen** — echte Builds der Sonderfälle (`glib` mit Host-Werkzeugen, `boost`,
`vamp-plugin-sdk`) stehen weiterhin aus, siehe `TODO.md`.

### 2026-12-03 — Pins geprüft, SHA256 ergänzt, README umbenannt

**Erledigt**

- Alle 44 Quellen der Stack-Tabelle geladen (außerhalb des Repos, `/tmp`),
  Archivintegrität mit `tar -tf` geprüft, SHA256 in
  `tools/x-win/stack-build.sh` eingetragen.
- Vier tote bzw. falsche Quellen korrigiert: `vamp-plugin-sdk`
  (soundsoftware.ac.uk antwortet nicht → GitHub-Archiv-Tag), `drmingw`
  0.9.9 → 0.9.13 (Release liefert nur `.7z`-Binaries), `lv2` 1.18.10
  (drobilla-Pfad existiert nicht → GitHub-Tag), `fontconfig`
  (freedesktop.org dauerhaft 503 → MacPorts-Distfile derselben Version).
- `build_vamp_sdk` korrigiert: `build/Makefile.mingw64` mit `TOOLPREFIX`,
  manuelle Installation von Headern/DLLs/Import-Libs, `.pc` aus den
  `%PREFIX%`-Templates, `-ldl` entfernt.
- `README.md` → `WINDOWS-CROSSBUILD.md` umbenannt, damit der Upstream-`README`
  die Startseite bleibt; Verweise in den Dokumenten angepasst.

**Nachweise**

- `stack-build.sh --fetch` gegen den bereits geladenen Quell-Cache: Exit 0,
  alle 44 Prüfsummen stimmen (bei Abweichung bricht das Skript ab).
- `shellcheck -x` 0.10.0 über beide Skripte: keine Befunde.
- `--plan` nach dem Tabellen-Umbau: 44 Zeilen, Fußzeile korrekt.

**Offen** — siehe `TODO.md`: Rezepte sind noch nicht real gebaut, besonders
`vamp-plugin-sdk`, `boost` und `glib` (Host-Werkzeuge).

### 2026-12-03 — Analyse, Regelwerk, Dokumentation

**Erledigt**

- Repository gelesen: `wscript` (1724 Zeilen), `libs/*/wscript`,
  `libs/tk/*/wscript`, `.github/workflows/windows-build.yml`,
  `tools/x-win/{compile,package}.sh`, `README-GITHUB.txt`,
  `.github/copilot-instructions.md`.
- Analyse und Bedingungen als Dokument festgehalten (7 Abschnitte, B1–B13,
  Meilensteine M0–M5).
- `AGENTS.md` angelegt: B1–B13, Verbote, Nachweispflicht, Meilenstein-Gates,
  Befehle, bekannte Fallstricke.
- `tools/x-win/cross-env.sh` angelegt: Target/Präfixe, Toolchain-Export,
  pkg-config-Isolation, `ARDOUR_CONFIGURE_FLAGS`, Selbsttest.
- `tools/x-win/stack-build.sh` angelegt: 44 Bibliotheken in
  Abhängigkeitsreihenfolge mit Pins (Version, Build-System, Stufe,
  Pflicht/optional, URL, SHA256-Feld, Argumente), Modi `--plan`, `--list`,
  `--fetch`, `--build`, `--all` (nur mit `--confirm-all`), Meson-Cross-File,
  Log pro Bibliothek.
- Dokumentationsgerüst angelegt: `WINDOWS-CROSSBUILD.md`, `ARCHITECTURE.md`,
  `CONTRIBUTING.md`, `PLAN.md`, `TODO.md`, `NOTES.md`, `progress.md`.

**Befunde**

- Windows ist im `wscript` ein vollständiges Ziel (`--dist-target=mingw`), die
  CI validiert es aber **nativ unter MSYS2 UCRT64**, nicht cross.
- Toolkit (GTK2, GDK, gdk-pixbuf, C++-Wrapper, suil) liegt als Fork in
  `libs/tk/` → im Cross-Stack sind kein GTK, kein gtkmm, keine gdk-pixbuf nötig.
- `drmingw` ist im Configure **mandatory** (`--no-dr-mingw` als Ausnahme);
  `portaudio` wird automatisch als Backend ergänzt.
- Der Klon enthält **keine Git-Tags** → `git describe HEAD` schlägt fehl →
  `./waf configure` bricht in `set_version()` ab. CI holt Tags vom Upstream.
- In der Analyse-Sandbox (Ubuntu 24.04) gibt es **kein root und kein
  mingw-w64** → kein Configure-Lauf, kein Build möglich. Alle Aussagen stammen
  aus dem Quellcode, nicht aus einem Lauf.

**Entscheidungen**

- Weg A: nativer Linux-Cross (Debian/Ubuntu `mingw-w64`, posix, MSVCRT) mit
  selbst gebautem Stack. Variante B (MSYS2-Pakete ohne MSYS2-Shell) verworfen,
  weil UCRT-Pakete mit libstdc++ gebaut sind und es dafür keine passende
  Linux-Cross-Toolchain gibt; MSVC und „Toolchain unter Wine“ verworfen.
- Dokumente: projektseitig Englisch (`WINDOWS-CROSSBUILD`, `CONTRIBUTING`, `ARCHITECTURE`,
  `AGENTS`), Arbeitsnotizen Deutsch.

**Nachweise**

- `shellcheck -x` 0.10.0 über `cross-env.sh` und `stack-build.sh`: keine
  Befunde (Gegenprobe mit fehlerhaftem Skript schlägt an → Prüfung greift).
- `stack-build.sh --plan` und `--list`: Exit 0 (44 Einträge); `--all` ohne
  `--confirm-all`: Exit 1 mit Hinweis; `--build <unbekannt>`: Exit 1.
- `cross-env.sh` im Selbsttest: meldet fehlende mingw-Werkzeuge, Exit 1 —
  erwartetes Verhalten auf diesem Host.

**Offen / nächster Schritt**

- Pins gegen die Upstream-Releases verifizieren und SHA256 ergänzen; ohne
  Prüfsumme bricht `--fetch` ab (Ausnahme `--allow-unpinned`).
- Toolchain auf einem Host mit root installieren, M0-Nachweis führen.
- Erster echter Stack-Lauf; glib mit seinen Host-Werkzeugen ist der kritische
  Schritt.

### 2026-12-04 — CI baut Ardour selbst durch (M5)

**Erledigt** — `.github/workflows/windows-cross-ardour.yml` baut Ardour auf
`ubuntu-24.04`: Stack aus `tools/x-win/stack-build.sh` (gecacht),
`./waf configure --dist-target=mingw`, `./waf -j`, `file`/`objdump`-Nachweis,
`./waf install --destdir`, Artefakt `ardour-cross-build`. Dafür kamen in den
Stack: `fftw` mit `--enable-float` (zweiter Pin `fftwf`, beide statisch und mit
Threads), `aubio` als Pflichtbibliothek, pango mit `-Dfontconfig=enabled`
(pangoft2), `ARDOUR_EXTRA_LIBS="-lfftw3f_threads"` für die Ardour-Schritte.
`stack-build.sh` kann jetzt `NAME=value`-Zeilen an die Umgebung des Rezepts
geben (`CFLAGS`, `CROSS_MAKE_LDFLAGS`), nutzt bei alten waf-Bäumen den waf des
Repos und legt `python`/`nm`-Shims an; `check-options.py` kennt `--opt=value`,
die Optionen von `gnu_dirs`/`waf_unit_test` und überspringt `NAME=value`.

**Befunde** — Erster grüner Lauf
[47326634087](https://github.com/kai1973i/ardour/actions/runs/47326634087),
Commit `d4d0d063c2`, 45:30 min (Stack 13:41, configure 2 s, Build 29:54,
install 6 s). `ardour-9.10.168.exe` ist `PE32+ executable (GUI) x86-64`, 40
Imports, alle Windows-DLLs. Scheiterpunkte davor, jeder aus einem echten Lauf:
fehlendes `fftw3f`; `fftwf_make_planner_thread_safe` (wscript linkt
`fftw3f_threads` nur für Nicht-mingw); libtool verweigert die Threads-DLL, und
mit `-no-undefined` fehlen die internen `fftw_*`-Symbole (deshalb statisch);
fehlendes `aubio`; aubios waf 2.0.14 läuft nicht auf Python 3.12 (`imp`, `'rU'`);
`strerror_r` fehlt unter mingw; `waf_unit_test` führt PE-Testbinaries aus
(`Exec format error`); `_Unwind_Resume` doppelt (glibmm/sigc++); `regex.h` in
`generic_midi`; `pangoft2.h` fehlt; `git describe` ohne Historie.

**Entscheidungen** — fftw statisch statt DLL; `--notests` an jedes waf-Kommando;
einzige Änderung an Ardour-Quellen: `regex.h`-Include in
`generic_midi_control_protocol.cc` für Windows ausgeblendet (die Datei nutzt nur
`std::regex`). Vollständige Abweichungsliste in `WINDOWS-CROSSBUILD.md`.

**Offen** — Das Programm wurde nie gestartet (kein Wine-Gate im Job). Der
Stack-Cache wird bei jeder Änderung an `stack-build.sh`/`cross-env.sh` neu
gebaut (14 min); ein Release-Build braucht `--optimize`. Push-Trigger deckt
`libs/**`/`gtk2_ardour/**` nicht ab — solche Läufe per `workflow_dispatch`.

**Nachweise** — Job-Log des Laufs, Artefakt `ardour-cross-build` (152 MB:
`config.log`, `imports.txt`, `ardour-9.10.168.exe`, `win-log/*`); Auszüge in
`WINDOWS-CROSSBUILD.md` („CI: the Ardour build itself").

### 2026-12-04 — Wine-Gate: das gebaute Ardour startet (B5)

**Erledigt** — Der Ardour-Job endet jetzt mit einem blockierenden Schritt, der
die frische `ardour-9.10.176.exe` ausführt: `tools/x-win/bundle-ardour-for-wine.sh`
baut den Baum, den Ardours Windows-Pfadcode erwartet (`bin/`, `lib/ardour9/`,
`share/ardour9/`) und löst jeden Nicht-System-Import aller PE-Dateien in `bin/`
und `lib/` auf; `tools/x-win/verify-ardour-run.sh` startet unter Xvfb
(1280x1024x24) mit portablem Wine 10.0 (`$HOME/.wine-ardour`,
`WINEDEBUG=err+module`) `--version` (muss mit Exit 0 enden) und `--no-splash`
(PASS nur, solange der Prozess lebt und `Loading system configuration file`
sowie `Detecting Audio/MIDI Devices` selbst meldet), danach Abbruch, Fensterliste
und `%APPDATA%`-Dateien als Beleg. Der Log liegt im Artefakt
(`win-run/wine-ardour.log`).

**Befunde** — Grüner Lauf
[47378507524](https://github.com/kai1973i/ardour/actions/runs/47378507524),
Commit `db36ed0d33`: Job 51:18 min (Stack-Cache-Hit 5 s, configure 3 s, Build
47:15 min, install 8 s, Bundle 7 s, Wine-Setup 9 s, Gate 133 s). Banner
`Ardour9.10.176 (built using 9.10-176-gdb36ed0d33 and GCC version 13-posix)`,
`--version` Exit 0, system_config aus dem Bundle geladen, Device-Erkennung nach
83 ms, keine Fehlerzeilen. Zwei Fehler zeigte erst der Lauf, beide beim Linken
unsichtbar: (1) `ogg.dll` fehlte, weil libogg als `libogg.dll` installiert wird,
die Importbibliotheken aber `ogg.dll` verlangen (Fix in `post_install`);
(2) `libportaudio.dll` fehlte, weil die Import-Closure nur `bin/` lief und die
Abhängigkeit des PortAudio-Backends in `lib/ardour9/backends` nie ins Bundle kam
(Closure deckt jetzt auch `lib/` ab, Ziel bleibt `bin/`).

**Entscheidungen** — Fatale Marker sind nur Ladefehler (`import_dll`,
`Unhandled exception`, `cannot load module`); ein fehlendes Audiogerät ist
keiner, Ardour meldet es und zeigt seinen Dialog — das Gate hängt nicht daran.
Ein Fenster-Titel wird nicht verlangt (die Liste war 8 s nach den Markern leer);
Beleg sind die beiden Startmarker des Programms. Kosmetisch offen: GTK findet den
`clearlooks`-Theme-Engine nicht (Bundle ohne `lib/gtk-2.0/engines`), Start läuft
trotzdem.

**Offen** — Session-Erzeugung, Audiofluss und UI-Bedienung sind nicht geprüft;
der Prozess wird nach dem Beleg abgebrochen. `win-run/bundle-layout.txt` und der
Wine-Log sind im Artefakt, die `*.exe` daneben (628 MB unkomprimiert).

**Nachweise** — Job-Log Schritt „run the built Ardour under Wine (gate)" des
Laufs 47378507524; Artefakt `ardour-cross-build` (152 MB) enthält
`win-run/wine-ardour.log` mit dem PASS-Block; Abschnitt „B5: the built program
runs" in `WINDOWS-CROSSBUILD.md`.

## Vorlagen für neue Einträge

```markdown
### JJJJ-MM-TT — Kurztitel

**Erledigt** — was tatsächlich getan wurde, mit Dateibezug.
**Befunde** — was dabei gelernt wurde (Zahlen, Fehlermeldungen, Ursachen).
**Entscheidungen** — was festgelegt wurde und warum.
**Offen** — was daraus folgt (Detail in TODO.md).
**Nachweise** — Befehle und deren Ergebnis (Logpfad, `file`/`objdump`-Ausgabe).
```

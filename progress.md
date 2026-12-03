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
| M0 | Toolchain-Nachweis (posix, TLS, PE32+ Hello-World) | **nicht begonnen** |
| M1 | `./waf configure --dist-target=mingw` bis zur ersten Dep-Lücke | **nicht begonnen** |
| M2 | Basis-Stack inkl. glib/gio | **nicht begonnen** |
| M3 | Grafik-Stack + Toolkit-Forks | **nicht begonnen** |
| M4 | Audio-/Plugin-Stack, Configure vollständig grün | **nicht begonnen** |
| M5 | Vollbau, Bundle, Nachweise | **nicht begonnen** |

## Verlauf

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

## Vorlagen für neue Einträge

```markdown
### JJJJ-MM-TT — Kurztitel

**Erledigt** — was tatsächlich getan wurde, mit Dateibezug.
**Befunde** — was dabei gelernt wurde (Zahlen, Fehlermeldungen, Ursachen).
**Entscheidungen** — was festgelegt wurde und warum.
**Offen** — was daraus folgt (Detail in TODO.md).
**Nachweise** — Befehle und deren Ergebnis (Logpfad, `file`/`objdump`-Ausgabe).
```

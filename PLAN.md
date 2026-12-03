# Plan — Ardour für Windows unter Linux bauen (ohne MSYS2)

## Ziel

Ein auf Linux gebautes, lauffähiges Windows-x86_64-Ardour (PE32+ GUI) samt
mitgelieferten DLLs — ohne MSYS2 im Buildpfad. Erfolg ist definiert in
`AGENTS.md` B11 (Buildlog, `file`, `objdump -p`, `waf install`, Abweichungen).

## Nicht-Ziele

- Kein MSVC-Ziel, kein 32-bit-Build, keine WSL/Wine-Toolchain.
- Keine Änderung der MSYS2-CI (`.github/workflows/windows-build.yml`).
- Keine Feature-Reduktion als Ersatz für fehlende Bibliotheken.
- Keine Änderung von Branding, Telemetrie-Defaults oder Artefaktnamen.

## Strategie

**Weg A (gewählt):** native mingw-w64-Cross-Toolchain (Debian/Ubuntu, posix
Threads, MSVCRT) plus selbst gebauter Dependency-Stack in einem eigenen Prefix.

Verworfen:

| Alternative | Grund |
|---|---|
| MSYS2-Pakete ohne MSYS2-Shell | UCRT-Pakete sind mit libstdc++ gebaut; eine passende UCRT-Cross-Toolchain gibt es unter Debian/Ubuntu nicht, `llvm-mingw` nutzt libc++ → C++-ABI bricht (glibmm, cairomm, pangomm). |
| Toolchain unter Wine | de facto MSYS2, widerspricht dem Auftrag. |
| MSVC-Target | nicht CI-validiert, braucht Windows-Host und SDK. |

## Phasen

### P0 — Gerüst (erledigt)

`AGENTS.md`, `tools/x-win/cross-env.sh`, Dokumentationsgerüst.

**Exit:** Regeln formuliert, Umgebung definiert, kein Build gestartet.

### P1 — Stack-Builder

Aufgaben: Bibliothekstabelle mit Pins (Name, Version, Build-System, Stufe,
Pflicht/optional, URL, SHA256, Argumente); Modi `--plan`, `--list`, `--fetch`,
`--build`, `--all`; Meson-Cross-File; Log pro Bibliothek; Abbruch bei fehlender
Prüfsumme ohne `--allow-unpinned`.

**Exit:** `--plan` listet die Reihenfolge, `--fetch` lädt und prüft Quellen,
kein Vollbau nötig.

### P2 — M0 Umgebung

Aufgaben: Pakete installieren, `-posix`-Alternativen setzen, Tag holen,
`cross-env.sh`-Selbsttest, Hello-World-Link.

**Exit:** `$CC -v` zeigt Target `x86_64-w64-mingw32`, `--enable-threads=posix`,
`--enable-tls`; ein Win32-Programm entsteht als PE32+.

### P3 — M1/M2 Basis-Stack

Reihenfolge: zlib → libffi → pcre2 → libiconv → gettext → expat → libxml2 →
glib/gio. glib braucht native Generator-Tools (Host-Prefix) — der kritischste
Schritt des ganzen Vorhabens.

**Exit:** `pkg-config --exists glib-2.0 gio-windows-2.0`; `./waf configure`
läuft bis zur ersten verbleibenden Dep-Lücke.

### P4 — M3 Grafik und Bindings

libpng, libjpeg-turbo, freetype, harfbuzz, fribidi, fontconfig, pixman, cairo
(win32), pango; danach libsigc++ 2, glibmm 2.4, cairomm 1.0, pangomm 1.4.

**Exit:** `libs/tk/ydk-pixbuf`, `ztk`, `ydk`, `ytk`, `ytkmm` bauen einzeln.

### P5 — M4 Audio und Plugins

ogg/vorbis/flac, libsndfile, libsamplerate, fftw, taglib, libarchive, libcurl,
liblo, vamp-sdk/hostsdk, rubberband, aubio, serd/sord/sratom, lilv, lv2, libusb,
optional libwebsockets, portaudio, boost (Header).

**Exit:** `./waf configure --dist-target=mingw` vollständig grün, mit
`HAVE_DRMINGW` oder dokumentiertem `--no-dr-mingw`.

### P6 — M5 Bau, Bundle, Nachweis

`./waf -j`, `./waf install DESTDIR=…`, DLL-Prüfung, Bundle-Struktur,
optionaler Wine-Smoke-Test.

**Exit:** Nachweise nach `AGENTS.md` B11 vollständig.

## Entscheidungspunkte

| Punkt | Optionen | Kriterium |
|---|---|---|
| Dr. Mingw | selbst bauen / MSYS2-Paket / `--no-dr-mingw` | Buildzeit vs. Crash-Reporting; Ausnahme muss dokumentiert und freigegeben sein |
| glib-Generatoren | natives GLib im Host-Prefix / Wine als `exe_wrapper` | Reproduzierbarkeit; Wine nur als Werkzeug, nicht als Buildpfad |
| CRT | MSVCRT (Toolchain vorhanden) | Wechsel auf UCRT nur mit eigener Toolchain, sonst Bruch mit dem Stack |
| Optionale Features | libwebsockets, libusb, aubio, JACK | Nur aufnehmen, wenn ohne Zusatzaufwand baubar; sonst Feature-Matrix |

## Risiken

1. glib/gio-Cross mit Host-Werkzeugen (höchstes Risiko, blockiert M2).
2. fontconfig/freetype-Konfiguration auf Windows.
3. C++-ABI zwischen Stack und Ardour (gleiche Toolchain, gleiche Flags).
4. Dr. Mingw außerhalb MSYS2 beschaffbar?
5. `libwinpthread`-`thread_local`-Bug (Laufzeit, nicht Build).
6. Aufwand: M2–M4 sind der Kern — Tage bis Wochen, kein Nachmittag.

## Zeitschätzung (grob)

| Phase | Aufwand |
|---|---|
| P1 Stack-Builder | 2–4 h |
| P2 M0 | 1–2 h |
| P3 M1/M2 | 1–2 Tage |
| P4 M3 | 0,5–1 Tag |
| P5 M4 | 1 Tag |
| P6 M5 | 0,5 Tag + Debugzeit |

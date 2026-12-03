# TODO

Reihenfolge = Arbeitsreihenfolge. Erledigtes bleibt mit `[x]` stehen und
wandert nach `progress.md`. Details zu jedem Punkt in `PLAN.md`/`NOTES.md`.

## Sofort (Gerüst fertigstellen)

- [x] `tools/x-win/stack-build.sh` schreiben: Bibliothekstabelle mit Pins
      (Name, Version, Build-System, Stufe, Pflicht/optional, URL, SHA256,
      Argumente), Modi `--plan`, `--list`, `--fetch`, `--build`, `--all`,
      Meson-Cross-File, Log pro Bibliothek, Abbruch bei fehlender Prüfsumme.
- [x] `tools/x-win/cross-env.sh` ausführbar machen (`chmod +x`).
- [x] Pins gegen die Upstream-Releases verifizieren (Download-URLs, Versionen)
      und SHA256 eintragen (2026-12-03, siehe `NOTES.md`).
- [x] Änderungen committen (`AGENTS.md`, `cross-env.sh`, `stack-build.sh`,
      Dokumente).

## Umgebung (M0)

- [ ] Host mit root für `apt` vorbereiten (in der Analyse-Sandbox nicht möglich).
- [ ] Pakete installieren: mingw-w64 (`-posix`), pkg-config, meson, ninja,
      cmake, autotools, gettext, bison, flex, nasm/yasm.
- [ ] `update-alternatives` auf die `-posix`-Varianten setzen.
- [ ] Tags holen: `git fetch --tags https://github.com/Ardour/ardour.git`;
      `git describe HEAD` muss funktionieren.
- [ ] `tools/x-win/cross-env.sh` ohne Warnungen laufen lassen.
- [ ] Hello-World als PE32+ linken (`file`, `objdump -p` als Nachweis).

## Stack (M2–M4)

- [ ] Basis: zlib, libffi, pcre2, libiconv, gettext, expat, libxml2.
- [ ] Natives GLib (Host-Prefix) für `glib-compile-resources` etc. bauen.
- [ ] glib/gio cross bauen; `gio-windows-2.0.pc` muss entstehen.
- [ ] Grafik: libpng, libjpeg-turbo, freetype, harfbuzz, fribidi, fontconfig,
      pixman, cairo (win32), pango.
- [ ] Bindings: libsigc++ 2, glibmm 2.4, cairomm 1.0, pangomm 1.4.
- [ ] Audio/Plugins: ogg/vorbis/flac, libsndfile, libsamplerate, fftw, taglib,
      libarchive, libcurl, liblo, vamp-sdk/hostsdk, rubberband, aubio,
      serd/sord/sratom, lilv, lv2, boost (Header).
- [ ] Optional entscheiden: libusb, libwebsockets, JACK, aubio.
- [ ] Dr. Mingw klären (selbst bauen / MSYS2-Paket / `--no-dr-mingw`).
- [ ] Sonderrezepte beim ersten Lauf validieren: `vamp-plugin-sdk`
      (`build/Makefile.mingw64`, `.pc`-Erzeugung), `boost` (`b2`-Aufruf),
      `glib` (native Werkzeuge im Host-Prefix).

## Ardour

- [ ] `./waf configure --dist-target=mingw` bis zur ersten echten Dep-Lücke
      führen (M1), danach vollständig grün (M4).
- [ ] Feature-Matrix anlegen, falls Optionen gestrichen werden müssen.
- [ ] `./waf -j` vollständig bauen.
- [ ] `./waf install DESTDIR=…` prüfen (Struktur `bin/ lib/ share/`).
- [ ] DLL-Bündelung prüfen (`libstdc++-6`, `libgcc_s_seh-1`, `libwinpthread-1`).
- [ ] `tools/x-win/package.sh` gegen den neuen Stack prüfen (NSIS-Installer).

## Verifikation

- [ ] `file` → `PE32+ executable (GUI) x86-64` für alle EXEs.
- [ ] `objdump -p` → keine Unix-DLLs in der Importliste.
- [ ] Optional: Start unter Wine (Smoke-Test, kein Gate).
- [ ] Bekannte Laufzeitrisiken dokumentieren (libwinpthread-Bug).

## Dokumentation

- [x] `AGENTS.md`, `WINDOWS-CROSSBUILD.md`, `ARCHITECTURE.md`, `CONTRIBUTING.md`,
      `PLAN.md`, `TODO.md`, `NOTES.md`, `progress.md`.
- [ ] Nach jedem Meilenstein `progress.md` fortschreiben.
- [ ] Abweichungen und Fremdpaches in `NOTES.md` festhalten.

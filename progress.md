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

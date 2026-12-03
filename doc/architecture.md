# Ardour Architecture

Ardour separates its user interface from the audio/session engine. The main
application is one client of the engine; headless and command-line programs
reuse the same library. The source-tree tour in [mainpage.md](mainpage.md)
provides additional component-level detail.

## Application and engine

- `gtk2_ardour/` contains the main GTK2 application and most of its UI
  complexity. It presents and edits session state but is separate from the
  processing engine.
- `libs/ardour/` builds `libardour`, which runs sessions, manages plugins, and
  performs real-time processing. Useful conceptual starting points are
  `ARDOUR::Session`, `ARDOUR::Route`, and `ARDOUR::Processor`.
- `headless/`, `session_utils/`, and `luasession/` are alternative front ends
  and command-line clients of libardour. Engine behavior should generally live
  in the library rather than in one particular front end.

## Processing and shared services

- `libs/backends/` connects the engine to platform audio and MIDI systems.
  Backend implementations share the `ARDOUR::AudioBackend` abstraction.
- `libs/temporal/` owns fundamental time types and `TempoMap`, including
  musical-time and timecode conversions. Use these shared types when moving
  between samples, beats, and other time domains.
- `libs/evoral/` provides event, control-list, automation, and MIDI-event
  abstractions; `libs/midi++2/` handles MIDI parsing, MIDNAM, and MIDI I/O.
- `libs/pbd/` supplies common utilities and operating-system abstractions used
  throughout Ardour's libraries.
- `libs/surfaces/` contains dynamically loaded control-surface protocols.
  `libs/panners/` contains runtime-loaded panner implementations.

## UI and media support

The UI-related libraries are shared by the main editor and other graphical
interfaces:

- `libs/canvas/`, `libs/widgets/`, and `libs/waveview/` provide drawing,
  controls, and threaded waveform rendering.
- `libs/gtkmm2ext/` provides GTK/GDK and event-loop helpers.
- `libs/tk/` is Ardour's localized GTK2-derived toolkit, YTK, including its
  plugin UI wrappers. UI changes should use this in-tree toolkit.

`libs/audiographer/` provides the source/sink graph used for session audio
export. Plugin scanning runs in dedicated external processes so a scanner
crash does not take down the main application; scanner tools include
`libs/auscan/` and `libs/fst/`.

## Build structure

The root `wscript` configures the build and delegates to component `wscript`
files. Each component's script registers its own sources, dependencies, and
targets. When changing a component, inspect and update its local build script
alongside the implementation; generated build output belongs under `build/`.

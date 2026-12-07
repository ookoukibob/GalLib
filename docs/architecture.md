# Architecture

## Product boundary

GalLib is a native macOS client. It is not a KiriKiri reimplementation and does not own a fork of the engine.

Responsibilities owned by GalLib:

- Library discovery and game metadata
- Per-game launch configuration
- Runtime installation, selection and lifecycle
- Save discovery and backup
- Logs, diagnostics and compatibility records

Responsibilities owned by the upstream runtime:

- XP3 archive handling
- TJS / KAG execution
- Rendering, audio, input and engine-specific behavior

## Runtime integration decision

The preferred engine source is the upstream KiriKiri project (krkrz). Before implementation, verify:

1. The exact upstream repository and supported revision
2. macOS build status on Apple Silicon
3. Whether the upstream LIB target is maintained and usable
4. License obligations for bundling and redistribution
5. Compatibility against legally obtained, unmodified test games

Do not assume that an XP3 archive being recognized means the game is runnable.

The integration mode (embedded library versus separate runtime process) remains an explicit engineering decision. Prefer the least invasive upstream-supported interface. Do not patch upstream internals merely to simplify the client.

## Planned modules

- Library: game records, folder scanning and metadata
- Runtime: runtime discovery, installation and version selection
- Launcher: per-game launch options and lifecycle
- Saves: save location discovery and backup
- Diagnostics: logs and compatibility reports

## Compatibility records

Each tested game should record its engine identification, game version, runtime revision, macOS version, hardware architecture, launch result and known issues. Compatibility claims must be based on actual tests.

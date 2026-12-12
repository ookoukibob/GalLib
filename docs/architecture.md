# Architecture

## Product boundary

GalLib is a native macOS client. It does not implement TJS2, KAG, XP3 parsing, rendering, audio, or game input.

GalLib owns:

- Local game library and launch metadata
- Runtime selection and process lifecycle
- Save discovery / backup (planned)
- Logs and compatibility records

The selected KiriKiri runtime owns game execution and its own SDL window, event loop, graphics, audio, and input.

## Runtime integration decision

**Selected integration: separate process, using the SDL3 desktop runtime.**

The current primary candidate is the Wamsoft-maintained cross-platform KiriKiri Z distribution:

- Umbrella repository: https://github.com/wamsoft/krkrz_dev
- Engine submodule: https://github.com/wamsoft/krkrz
- Pinned umbrella commit: `00f31de4043b2e6a9ae91c38d5d5a3bf172c1362`
- Pinned engine commit: `2f2420c28791c911e53034728ccca462c8e12735`
- Pinned SDL3 commit: `e133ee280ee60b413ee4dd14c18a2e50f9fdd289`
- Pinned vcpkg baseline: `ceaa2404d370c7a40fcfb11d747a71c9fd1df044`

This is a maintained cross-platform derivative of KiriKiri Z, not the untouched canonical upstream tree. Its documentation lists changes and removals; GalLib must record the exact runtime revision and avoid claiming blanket compatibility.

### Why not embed LIB now

The engine's `KRKRZ_VARIANT=LIB` is a real static-library target, but it is not a ready-made Swift embedding API:

- It builds the GENERIC engine sources and omits the SDL3 application / window implementation.
- The public `tTVPApplication` is an abstract platform boundary with required path, window, draw-device, event, and lifecycle implementations.
- The LIB target does not provide the SDL3 event loop, `SDL3Application`, or `SDL3WindowForm`.
- The inspected target exports C++ headers; no stable C ABI or complete host lifecycle contract was found.

Embedding would therefore require GalLib to implement a substantial native host adapter (including window, rendering context, event pumping, input, audio, and lifecycle). That would couple the client to engine internals and defeat the goal of keeping the engine unmodified.

### Why SDL3 as a separate process

The SDL3 macOS build already supplies the desktop application layer, SDL event loop, window implementation, rendering, audio, and input. CMake builds it as a macOS app bundle. GalLib launches the bundle's executable with the selected game's project path as its first non-option argument, sets the runtime bundle's executable directory as the working directory, and records stdout/stderr to a per-game log.

This preserves the intended boundary: GalLib manages games and runtime processes; KiriKiri remains the engine.

## Runtime source pinning

Use the public `master` release snapshot of `krkrz_dev` for reproducible builds. At the time of the source audit:

- `krkrz_dev/master` was at `00f31de4043b2e6a9ae91c38d5d5a3bf172c1362`.
- Its `src/core` gitlink was `2f2420c28791c911e53034728ccca462c8e12735`.
- `krkrz_dev/develop` had a newer umbrella commit but pointed `src/core` at `c747f0908152afc2a4a1851f813a9da930904ba2`, which was not retrievable from the public `wamsoft/krkrz` repository during the audit. Do not pin that unresolved development snapshot for builds.

The runtime build probe is in `.github/workflows/runtime-probe.yml`. It checks out the pinned umbrella and submodules, pins SDL3 and the vcpkg baseline, builds the ARM64 SDL3 bundle on a native Apple Silicon runner, normalizes absolute build-machine RPATHs to `@executable_path` inside the bundle, runs the upstream gallery's `-demotest` smoke test from `src/core/data/gallery`, verifies the executable architecture and that the tested app is the actual `Release` bundle, writes a build manifest into the bundle, and uploads it as a short-lived CI artifact. Missing gallery files or a missing Release executable fail the job with an explicit error. A workflow definition is not itself proof of a successful build; inspect its run before treating the artifact as available.

## Game import and launch

The current importer recognizes these layouts:

- `data.xp3` at the selected game root
- `data/startup.tjs`
- `startup.tjs` at the selected game root

For a `data.xp3` game it uses KiriKiri's archive-root notation (`data.xp3>`). For script-folder layouts it passes the relevant project directory.

This is only entry-point discovery. It does not establish that the game is compatible. Titles may depend on Windows-only plugins, custom XP3 encryption / filters, proprietary codecs, or engine behaviors removed by the cross-platform fork.

## Compatibility records

Each tested game should record:

- Game title and version
- Detected project layout
- Runtime distribution and exact engine revision
- macOS version and CPU architecture
- Whether the process started, reached the title screen, and completed a basic interaction test
- Missing plugins, archive filters, codecs, rendering issues, and save-path issues

Never label a game compatible based only on finding an XP3 file or successfully spawning the runtime process.

## Licensing

The engine repository has a modified BSD-style Kirikiri Z license and separately tracked third-party notices. The umbrella repository combines independently licensed plugins and scripts. Before distributing a bundled runtime, collect the license inventory for the exact pinned revision and enabled components. GalLib does not bundle game data or bypass DRM.


## Windows-only game dependencies on macOS

The bundled Wamsoft SDL3 runtime is a native macOS KiriKiri Z build. It cannot load PE-format Windows DLL plugins or provide arbitrary Win32 APIs merely because a game directory contains those files. GalLib therefore keeps two execution paths separate:

- **Native path:** launch the macOS KiriKiri Z runtime for games supported by that runtime and its available plugins.
- **Windows path:** when a game depends on Windows-only plugins or APIs, select that game's original Windows `.exe` and launch it through a user-installed Wine-compatible runtime (for example, Wine or CrossOver). GalLib passes the executable as a process argument, uses the game directory as the working directory, and optionally sets `WINEPREFIX` to the selected prefix / bottle.

This is a fallback, not a compatibility guarantee. Success still depends on the Wine implementation, the bottle's architecture and installed dependencies, graphics/audio/video paths, game-specific DLLs, and any DRM or platform restrictions. GalLib does not bundle Wine, install Windows dependencies, patch game binaries, or bypass DRM. See [Windows runtime guide](windows-runtime.md).

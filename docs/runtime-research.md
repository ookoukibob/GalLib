# Runtime Feasibility Research

> Status: source audit plus a local arm64 build and upstream Gallery Demo `-demotest` run. No commercial game has been launched or tested.
> Target host: macOS on Apple Silicon (arm64), initially MacBook Air M4.
> Decision scope: select an upstream-compatible Kirikiri runtime for GalLib without committing to an integration mode prematurely.

## Executive finding

The strongest candidate found so far is **Wamsoft's maintained Kirikiri Z derivative** (wamsoft/krkrz_dev + its wamsoft/krkrz engine submodule), not the older canonical krkrz/krkrz repository and not the separate krkrsdl2 port.

Why:

- The Wamsoft engine explicitly documents three variants: SDL3 desktop runtime, Windows-native WINVER, and **LIB**, a static-library form of the GENERIC runtime intended for embedding.
- Its CMake presets explicitly include arm64-osx and x64-osx.
- The umbrella repository documents macOS desktop builds and integrates the engine, plugins, scripts, and standard tools through submodules.
- This is materially closer to the requested "client + upstream kernel" architecture than writing a new interpreter or relying on Wine.

This is a **candidate selection for a technical spike**, not yet a final compatibility decision. The existence of a macOS preset and LIB variant does not prove that the library exposes a stable host API suitable for SwiftUI embedding, nor that arbitrary commercial XP3 games work.

## Candidate comparison

| Candidate | macOS / Apple Silicon evidence | Embedding evidence | Compatibility caveat | Current assessment |
|---|---|---|---|---|
| krkrz/krkrz (canonical project repository) | Its README does not document a macOS build target. | No confirmed LIB target from the inspected README. | This repository is the older core project and is not the best evidenced desktop integration path. | Do not start here. |
| wamsoft/krkrz_dev + wamsoft/krkrz | Umbrella README documents arm64-osx; engine presets include arm64-osx. | Engine README documents KRKRZ_VARIANT=LIB, a static library named libkrkrz, intended for embedding. | It is a Wamsoft-maintained derivative with feature changes from other Kirikiri Z builds. Real-game compatibility remains unverified. | **Primary candidate. Build and API spike next.** |
| krkrsdl2/krkrsdl2 | Official project page documents macOS and macOS app bundle builds. | No embedded-library interface confirmed in the inspected docs. | Project explicitly says running unmodified commercial games is unsupported. | Useful comparison/reference, not primary runtime. |

## Verified source facts

### Wamsoft derivative

- Umbrella repository: https://github.com/wamsoft/krkrz_dev
- Engine source submodule: https://github.com/wamsoft/krkrz
- Documentation: https://wamsoft.github.io/krkrz_dev/
- The umbrella README says develop is the development branch and master is the release branch; the engine submodule reference differs by branch.
- The engine README documents:
  - SDL: SDL3-based GENERIC runtime, targeting Windows / Linux / macOS / Android / WebAssembly.
  - WIN: Windows-native Win32 / D3D11 implementation.
  - LIB: static-library form of the GENERIC runtime (libkrkrz), intended to be embedded into other applications. The inspected CMakeLists creates it as a STATIC target with PUBLIC headers and include directories, and links core dependencies; it is marked EXCLUDE_FROM_ALL. The target definition alone does not prove an easy Swift/Objective-C host API.
  - CMake presets x64-osx and arm64-osx.
- The umbrella README says macOS builds use x64-osx / arm64-osx, while noting that macOS build instructions are still being organized.
- The system architecture docs describe LIB as sharing the GENERIC runtime components with SDL, while platform/window/drawing/input/movie/audio bindings differ by build line.
- The project has compatibility-related components such as Krkr2Compat and KAG3 scripts, but their presence does not prove compatibility with any particular game.

### Separate Kirikiri SDL2 port

- Repository: https://github.com/krkrsdl2/krkrsdl2
- Project page: https://krkrsdl2.github.io/krkrsdl2/en/
- It is a Kirikiri Z port using SDL2 and documents macOS builds.
- Its own documentation explicitly says unmodified commercial games are not supported. Do not infer general XP3 commercial-game compatibility from the fact that it can open XP3 assets.

### Licensing

- The Wamsoft engine repository carries a modified BSD-style Kirikiri Z license plus third-party notices.
- The umbrella repository states that plugins and script libraries are separately licensed submodules.
- The runtime's bundled third-party license inventory is documented at https://wamsoft.github.io/krkrz_dev/en/guide/BundledLicenses/
- Before shipping any GalLib bundle, generate an inventory for the exact selected engine revision and enabled plugins; do not assume the engine's top-level license covers every submodule or bundled asset.

## What is not verified yet

1. Whether the current Wamsoft LIB variant builds successfully on the target macOS / Xcode / Apple Clang / vcpkg toolchain. (The SDL3 desktop variant has been built locally; the LIB variant has not been built because the selected integration is a separate process.)
2. The actual public host-facing API and lifecycle contract for libkrkrz:
   - initialization / shutdown;
   - event-loop pumping and thread ownership;
   - window and graphics-context ownership;
   - input forwarding;
   - storage / game-root configuration;
   - error and log callbacks;
   - whether the host can supply its own NSWindow / Metal / OpenGL context or whether the engine owns its window.
3. Whether a SwiftUI host can integrate the LIB build cleanly through a small Objective-C++ / C ABI bridge. The inspected CMake target is a static library assembled from the core, OpenGL, GENERIC, platform, and additional source sets; its public include directories and headers are exported, but the inspected target definition does not itself establish a documented, stable C ABI or host lifecycle contract.
4. Whether the SDL3 executable build can be launched as an external process with robust lifecycle control on macOS. (The pinned SDL3 runtime was built and its gallery `-demotest` passed locally; client-side process lifecycle testing with a game is still limited by GUI verification.)
5. Real-world compatibility across XP3 games, especially:
   - KiriKiri2 vs KiriKiri Z version assumptions;
   - TJS2 / KAG script behavior;
   - plugin ABI and Windows-only plugins;
   - XP3 encryption / custom archive filters;
   - fonts, codecs, movies, save paths, and input behavior.
6. Whether a given game's own license / DRM / platform restrictions permit running it in a third-party runtime. GalLib will not bundle game data or bypass DRM.

## Integration decision: keep both paths open

Do not select LIB solely because it exists. The next spike should compare two concrete builds from the same pinned engine revision:

### A. LIB / embedded

- Build KRKRZ_VARIANT=LIB for arm64-osx.
- Inspect exported symbols and headers to identify the supported host API.
- Write a tiny native macOS host (Objective-C++ first, SwiftUI wrapper later).
- Confirm who owns the window, graphics context, event loop, and main thread.
- Only then design the GalLib Runtime Adapter around that API.

### B. SDL3 / external process

- Build the ordinary SDL3 arm64-osx runtime.
- Launch it with a known test project and verify command-line arguments, working directory, environment, process termination, and logs.
- Test whether the runtime can be configured to open a game directory / XP3 project without patching the engine.
- This is the fallback if LIB's host API is too invasive or unstable.

One important CMake detail: LIB is built from the engine's core / OpenGL / GENERIC / platform source sets, not the SDL executable target. It is not merely the SDL executable repackaged as a library. Its actual host contract therefore needs source-level inspection and a native host proof-of-concept before GalLib chooses it. Prefer LIB if it provides a supported and maintainable host boundary. Prefer the separate process if LIB requires invasive engine changes or if the engine must own the SDL window/event loop. Avoid a private long-lived engine fork; any unavoidable platform patch must be isolated, documented, and kept upstreamable.

## Next spike acceptance criteria

- [x] Pin exact umbrella and engine commits; record branch and submodule SHAs.
- [x] Initialize all submodules recursively.
- [x] Configure and build arm64-osx SDL3 variant on Apple Silicon.
- [ ] Configure and build arm64-osx LIB variant. (Not required by the selected integration.)
- [x] Record compiler, CMake, Ninja, vcpkg, SDL3, and dependency versions.
- [x] Identify the LIB host API from headers / exported symbols and document lifecycle + threading.
- [x] Launch the engine's own demo under macOS (upstream gallery `-demotest`, exit code 0).
- [ ] Launch at least one legally obtained, unmodified XP3 game; record exact game/version and observed behavior.
- [ ] Separate failures caused by runtime support, missing plugins, encryption, codecs, or game-specific assumptions.
- [x] Decide the integration mode: SDL3 desktop runtime as a separate process.

## References

- Canonical Kirikiri Z repository: https://github.com/krkrz/krkrz
- Wamsoft integrated development repository: https://github.com/wamsoft/krkrz_dev
- Wamsoft engine repository: https://github.com/wamsoft/krkrz
- Wamsoft system architecture: https://wamsoft.github.io/krkrz_dev/en/specification/system/
- Wamsoft engine build README: https://github.com/wamsoft/krkrz/blob/master/README.md
- Kirikiri SDL2 repository: https://github.com/krkrsdl2/krkrsdl2
- Kirikiri SDL2 project documentation: https://krkrsdl2.github.io/krkrsdl2/en/


## Source-level integration decision (2026-12-07)

### Reproducible source pin

The public release snapshot selected for the first build probe is:

- Umbrella `wamsoft/krkrz_dev` master: `00f31de4043b2e6a9ae91c38d5d5a3bf172c1362` (2026-11-20).
- Its `src/core` gitlink: `2f2420c28791c911e53034728ccca462c8e12735` (2026-11-20).
- SDL3 dependency pinned by the GalLib build probe: `e133ee280ee60b413ee4dd14c18a2e50f9fdd289` (2026-12-07).
- vcpkg builtin baseline pinned by the GalLib build probe: `ceaa2404d370c7a40fcfb11d747a71c9fd1df044`.
- The umbrella master tree records the core gitlink above and its submodule URLs. This is the exact public snapshot the CI probe pins.

The newer public `develop` umbrella head was `8aa01327c2186a71ef69e0d5cd22775e39af8dd1` (2026-12-05), but its `src/core` gitlink was `c747f0908152afc2a4a1851f813a9da930904ba2`. A lookup of that commit in the public `wamsoft/krkrz` repository returned 404 during this audit. It may be an unpublished or otherwise inaccessible submodule commit; do not use that develop snapshot for reproducible public builds until the gitlink resolves.

### LIB target: what it actually provides

The inspected core CMakeLists creates `libkrkrz` as a STATIC target from:

- `KRKRZ_SRC`
- `KRKRZ_SRC_OPENGL`
- `KRKRZ_SRC_GENERIC`
- `KRKRZ_SRC_PLATFORM`
- `KRKRZ_SRC_ADD`

It exports a set of public C++ headers and include directories. However, the target is not a complete desktop host:

- The LIB variant excludes the SDL3 executable branch.
- The source set does not include `sdl3/environ/main.cpp`, `SDL3Application`, or `SDL3WindowForm`.
- The generic `tTVPApplication` is abstract. It requires host implementations for paths, window creation, draw-device selection, dialogs, event transport, process termination, dynamic library loading, and other platform services.
- The generic `TTVPWindowForm` is also an abstract host window interface.
- `OGLApplication` only supplies an OGL draw device; it does not provide a complete macOS window / event-loop host.
- No stable C ABI or documented end-to-end host lifecycle was found in the inspected public headers.

Therefore, "static library exists" does **not** mean GalLib can simply link it and display the game in an NSView. A native embedding host would be a substantial port and would likely need to track internal C++ interfaces.

### SDL3 desktop runtime: existing host layer

The SDL3 source set includes:

- `sdl3/environ/main.cpp`: SDL callback entry point and runtime initialization.
- `sdl3/environ/stdapp.cpp`: desktop `SDL3Application` implementation and path resolution.
- `sdl3/environ/app.h` / `form.cpp`: SDL application and native window implementation.
- `sdl3/environ/macwindow.mm`: macOS window support.
- CMake builds the Apple target as a `MACOSX_BUNDLE`.

This is the already-implemented native macOS host layer. The CMake build also copies the selected dynamic plugin targets into the macOS bundle's `Contents/MacOS` directory and stages ANGLE / SDL runtime libraries in the bundle. GalLib should not recreate this layer. The client should launch the runtime as a separate process and let SDL own its game window, input, audio, and event loop.

### Project-path handling

The inspected desktop `InitPath()` implementation accepts a project path as the first non-option argument when filename-argument mode is not enabled. Its automatic discovery checks `data.xp3`, an XP3 embedded in the executable, and `data/startup.tjs`. GalLib's current importer uses the corresponding common layouts and passes a project path to the runtime. The exact `data.xp3>` argument handling still needs an end-to-end launch test on macOS.

### Known compatibility deltas in the Wamsoft fork

The umbrella repository's own [Wamsoft fork change list](https://github.com/wamsoft/krkrz_dev/blob/master/doc/topics/tjs2/wamsoft_changes.en.md) documents removals and replacements relative to upstream Kirikiri Z / Kirikiri 2:

- DirectSound output is replaced by miniaudio.
- DirectShow / EVR movie playback is removed; the Windows path is unified around CPU decoding and Direct3D 11 compositing. This Windows-specific description must not be mistaken for proof of macOS movie-codec coverage.
- The old `krmovie` plugin boundary is removed; its implementation is built directly into the executable. Games expecting the old external plugin boundary may need compatibility work.
- Flash / SWF support is removed.
- The JPEG XR (`.jxr`) loader is removed without replacement.
- Direct3D 9 / DirectDraw rendering paths are removed in favor of Direct3D 11 / DXGI on Windows.
- DirectInput is replaced by XInput for gamepads on Windows.
- Several TJS APIs are removed from the core and supplied through compatibility scripts or plugins: for example, `KAGParser` and `Menu` become plugins, while `Console` and some dialog/input APIs are supplied by Krkr2Compat.

These are concrete reasons not to claim broad compatibility with arbitrary Windows commercial titles. Compatibility needs per-game evidence, especially for games that depend on Windows-only plugins, movie stacks, or legacy TJS APIs.

### Decision

**Use the SDL3 macOS app bundle as an external runtime process.** Do not embed the LIB target in the first product iteration. Reconsider embedding only if the engine maintainers expose a documented host API or GalLib is prepared to own a substantial platform adapter.

The client implementation now provides:

- persistent game-library records;
- import for `data.xp3`, `data/startup.tjs`, and root `startup.tjs`;
- runtime app-bundle / executable selection;
- process launch and graceful terminate;
- stdout/stderr log capture per game.

The pinned macOS ARM64 runtime is now bundled into the locally assembled `dist/GalLib.app` (as verified locally); the GitHub Actions workflow builds the same pinned bundle and uploads it as an artifact for release packaging. A real commercial game test and a successful CI run are still required before making compatibility claims.

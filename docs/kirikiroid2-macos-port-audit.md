# Kirikiroid2 → macOS Port: Phase 1 Source & Dependency Audit

**Status:** Phase 1 audit complete; implementation not started  
**Target:** Replace GalLib's current Wamsoft KiriKiri Z runtime with a native macOS port of Kirikiroid2  
**Initial architecture target:** Apple Silicon (arm64), macOS app bundle, integrated into GalLib as its sole primary runtime  
**Upstream audited:** `zeas2/Kirikiroid2` `master` at `d1c2b1259423542c893e0b65eaeb46c848848f2b` (tree SHA; repository default branch)  
**Audit date:** 2027-01-01

## 1. Executive decision

Kirikiroid2 is a plausible compatibility-oriented engine base, but the current upstream repository is **not a macOS-ready source tree**. It is Android-centric and does not expose a maintained macOS target, CMake project, Xcode project, or macOS platform backend in the audited tree.

The port is therefore a genuine platform port, not a build-configuration change. The first implementation milestone must be a dependency-complete, native macOS proof of concept before replacing GalLib's current runtime bundle or changing the app's launch contract.

The user's selected product direction is **replacement**, not a dual-runtime product:
- Kirikiroid2 becomes GalLib's sole primary game runtime after acceptance.
- The Wamsoft SDL3 runtime is retained only as historical/reference material during migration; it is not a permanent user-selectable fallback.
- GalLib remains the native SwiftUI library, launcher, process/log manager, and compatibility-reporting shell.
- Do not delete the existing runtime integration or its pins until the Kirikiroid2 replacement passes the defined acceptance gates.

This staged retention is a migration safety measure, not a change to the selected end state.

## 2. Upstream repository facts

Repository: https://github.com/zeas2/Kirikiroid2

Audited source facts:
- Default branch: `master`.
- Latest repository push observed during this audit: 2024-06-05; the source tree was audited on 2027-01-01. This is a relatively old upstream snapshot and should be treated as a maintenance risk, not as proof that the code is abandoned.
- The source tree contains 728 entries and has no `.gitmodules` file.
- No `CMakeLists.txt`, Xcode project/workspace, macOS target, or macOS-specific platform directory was found in the audited tree.
- Build recipes found are Android NDK makefiles: `project/android/jni/Android.mk`, `project/android/jni/Application.mk`, `src/core/Android.mk`, and `src/plugins/Android.mk`.
- The application target is `kirikiri2`, outputs `libgame`, and links Android-specific libraries and the Cocos2d-x static target.
- `Application.mk` specifies the legacy `gnustl_static`, C++11, Android API 10, and armeabi-v7a / arm64-v8a. This is not a viable macOS toolchain configuration and will need replacement.
- Core source selection includes generic code plus Android, Linux, Win32 and Cocos2d-x source directories. The inspected source list does not include a macOS platform implementation.
- `src/core/Android.mk` references a large external dependency tree under `vendor/` and `libs/android/`; those paths are not present in the audited Git tree. A reproducible macOS build cannot be claimed until the exact dependency sources/versions and acquisition process are identified.
- The upstream README describes the project as a cross-platform Kirikiri2/KirikiriZ port, based mostly on upstream Kirikiri2/KirikiriZ code, with video code modified from Kodi and other third-party components.

Relevant source entry points and platform seams:
- `src/core/environ/Application.cpp`
- `src/core/environ/Platform.h`
- `src/core/environ/cocos2d/AppDelegate.cpp`
- `src/core/environ/cocos2d/MainScene.cpp`
- `src/core/environ/linux/Platform.cpp`
- `src/core/Android.mk`
- `src/plugins/Android.mk`
- `project/android/jni/Android.mk`

The presence of `environ/linux/Platform.cpp` does not establish macOS compatibility. macOS may reuse portions of a POSIX backend, but Cocoa/AppKit windowing, lifecycle, file access, input, audio/video and graphics integration still require explicit implementation and testing.

## 3. Dependency inventory and build blockers

The Android makefiles reveal the following dependency families. This is a discovery inventory, **not yet a verified complete or version-pinned bill of materials**.

| Dependency / subsystem | Evidence in upstream tree | macOS port work |
|---|---|---|
| Cocos2d-x | `vendor/cocos2d-x/current`, `cocos2dx_static` references | Identify exact version/fork and build target; verify desktop macOS renderer and input path |
| FreeType | `vendor/freetype/current` | Pin and build arm64; validate font rasterization |
| libjpeg-turbo / libpng / WebP | Cocos external include references; license notices | Resolve exact versions and transitive dependencies |
| FFmpeg | `libs/android/ffmpeg` | Replace Android prebuilts with pinned macOS arm64 build; inspect codec configuration and licensing |
| libarchive / 7-Zip | Android makefile source and static-link references | Build native libraries; preserve XP3/archive behavior |
| OpenAL | `vendor/openal/current`, `openal_static` | Determine whether to use OpenAL Soft or native CoreAudio backend; test latency/device changes |
| Vorbis / Ogg / Opus / Opusfile | Android makefile references | Pin/build and test audio formats |
| Oniguruma | `vendor/onig/current` | Pin/build; test TJS regex compatibility |
| libiconv | include reference | Prefer a controlled system/library strategy; test legacy encodings |
| libgdiplus / Cairo / Pixman / Expat | static library references | Port GDI+-like drawing dependencies and validate text/graphics parity |
| OpenCV | static library references | Determine actual runtime feature usage; avoid carrying unused heavy components |
| JXR / BPG / LZ4 | include and static-link references | Confirm formats used by engine/plugins; build or feature-gate |
| Google Breakpad | Android static library reference | Replace with macOS crash reporting strategy or disable with explicit rationale |
| FMOD | include path in Android.mk | Determine whether source/binary is required, licensing and macOS availability; do not assume redistributability |
| Android NDK cpufeatures / JNI / GLES | Android makefiles | Replace with Apple Silicon feature detection, native entry point and macOS graphics backend |

### Dependency recovery requirements

Before writing the macOS build:
1. Recover the exact upstream dependency manifest or historical vendor acquisition scripts, if any.
2. Identify every missing `vendor/` and `libs/android/` item referenced by the makefiles.
3. Distinguish source dependencies from Android-only prebuilt binaries.
4. Record repository URL, immutable commit/tag, license, build options, and whether the component is actually linked/used.
5. Replace Android-only prebuilts with source-built macOS arm64 libraries or supported system frameworks.
6. Produce an SBOM / third-party notice inventory for the exact shipped target.
7. Do not download arbitrary current dependency versions and silently treat them as upstream-equivalent.

The dependency issue is currently the largest build reproducibility blocker.

## 4. Platform port scope

A macOS build needs a real platform layer and application target. Minimum work areas:

### 4.1 Application lifecycle and filesystem
- Native macOS app entry point and bundle structure.
- Application startup/shutdown and clean engine teardown.
- Game-root selection, current working directory and resource lookup.
- macOS sandbox/document access policy, security-scoped bookmarks if sandboxed.
- Save/config/cache locations under Application Support / user-selected game locations.
- Unicode paths, case sensitivity assumptions, symlinks and permission errors.

### 4.2 Window, rendering and input
- Cocos2d-x desktop macOS target or an explicitly maintained native host.
- Window creation, resize, Retina/backing scale and fullscreen/windowed modes.
- Keyboard, mouse, trackpad and gamepad event translation.
- Clipboard, cursor visibility/shape and text input/IME behavior.
- Rendering backend compatibility (OpenGL/Metal path must be proven on target macOS; do not assume the iOS renderer is interchangeable with macOS).

### 4.3 Audio and video
- Audio device lifecycle, output selection, pause/resume and sample-rate changes.
- Video decoder and renderer integration, seeking, subtitles and audio/video synchronization.
- Validate codec availability and redistribution rights for every enabled FFmpeg codec.
- Confirm whether the Kodi-derived video module carries additional source/license obligations.

### 4.4 Plugins and Windows DLL compatibility
- Kirikiroid2's built-in plugin implementations must be enumerated from the actual source and classified by registration path, platform conditionals and feature coverage.
- Windows PE DLLs must not be assumed loadable on macOS. The port should reproduce supported plugin behavior through native implementations or compatible engine modules, not attempt to load Windows binaries.
- Missing plugin behavior must be explicit: supported, unsupported with safe fallback, or hard failure. Never silently stub a plugin when game scripts depend on its methods.
- XP3 custom filters/decryption need independent tests and must not be conflated with ordinary archive parsing.

## 5. Licensing and redistribution audit

GitHub reports the repository license as `NOASSERTION`; the root `LICENSE` file contains a custom Japanese BSD-style grant for Kirikiroid2/Kirikiri contributors followed by numerous third-party notices/licenses.

The Kirikiroid2 portion includes conditions requiring:
- Retention of copyright, conditions and disclaimer in source redistributions.
- Reproduction of notices/conditions/disclaimer in binary distributions' accompanying documentation/materials.
- No use of organization or contributor names to endorse/promote derivative products without written permission.

The root file also includes notices for multiple third-party components. The upstream README separately identifies code derived from Kodi, glibc/Apple libc, texture codecs and other projects. The current audit does **not** establish that every dependency's source and binary redistribution conditions have been satisfied for a new macOS bundle.

Before release:
- Parse the entire root LICENSE into a component-to-license matrix.
- Inspect license files embedded in every recovered dependency.
- Identify optional/commercial or separately licensed components (FMOD is an explicit investigation item).
- Include all required notices in GalLib's app bundle and distribution archive.
- Keep attribution accurate and do not imply endorsement by Kirikiroid2 contributors.
- Obtain legal review if the project plans paid distribution or redistribution of any component with unclear terms.

No new project-wide license should be selected for GalLib in this phase. The upstream license does not automatically license GalLib's own Swift code or all third-party dependencies under one uniform license.

## 6. GalLib integration findings

GalLib currently has:
- A SwiftPM executable package targeting macOS 14+.
- SwiftUI library and game-entry management.
- A process-based `RuntimeController` that launches a runtime executable or app bundle with the game's launch argument.
- Per-game stdout/stderr logging.
- Existing Wamsoft KiriKiri Z runtime pins, build probe, packaging workflow and two runtime patches.

The current client/runtime boundary is useful and should be retained. The Kirikiroid2 macOS port should initially be a separate executable/app bundle launched by GalLib, rather than embedding the C++ engine into SwiftUI. This avoids mixing SwiftUI's main actor with the engine's event/render loop and limits Objective-C++/C++ ABI exposure.

However, the current launch contract must be verified against Kirikiroid2:
- Does the engine accept the game root/XP3 path as a command-line argument?
- Does it require a first-run file selector or Android-style storage setup?
- How are game path, save path and configuration path passed?
- Does it assume a single global working directory?
- Can it run headless/demo smoke tests in CI?
- How does the app report a clean exit and fatal engine/plugin errors?

Do not modify GalLib's runtime controller until a minimal macOS Kirikiroid2 executable has a proven command-line contract.

## 7. Recommended implementation architecture

**One engine in the final product:** Kirikiroid2-Mac.

Recommended migration sequence:
1. Create a dedicated `vendor/Kirikiroid2` source pin (submodule or immutable source archive) and a separate `vendor/Kirikiroid2-deps` lock/manifest. Prefer a git submodule only if the upstream repository and all dependency sources are accessible and stable.
2. Add a macOS CMake/Xcode build layer without rewriting the interpreter or game engine.
3. Implement the minimum macOS platform backend, reusing upstream generic/Linux code only where its semantics are valid.
4. Build a standalone arm64 `Kirikiroid2.app` and prove one known upstream test/demo path.
5. Verify TJS/KAG, XP3, audio, video, input, save path and plugin behavior.
6. Replace GalLib's bundled Wamsoft runtime artifact and launch contract only after the new runtime meets acceptance criteria.
7. Remove the Wamsoft runtime CI/pins/patches only in the cleanup phase after replacement has been accepted.

Avoid making the first commit a giant all-at-once port. Keep platform patches small, separately reviewable and documented.

## 8. Phase plan and gates

### Phase 1 — Source, dependency and license audit
- [x] Pin and inspect Kirikiroid2 upstream snapshot.
- [x] Confirm current repository is Android-centric and lacks a macOS build target.
- [x] Inventory dependency families referenced by Android makefiles.
- [x] Identify license metadata gap and third-party notice obligations.
- [x] Record GalLib integration boundary and replacement direction.
- [ ] Recover exact dependency versions and complete component/license matrix. (Open item; source tree alone does not resolve this.)

### Phase 2 — Reproducible macOS build scaffold
- [ ] Add pinned upstream source acquisition.
- [ ] Add dependency manifest with immutable revisions and license metadata.
- [ ] Create arm64 macOS CMake/Xcode configuration.
- [ ] Build Cocos2d-x desktop smoke target independently.
- [ ] Build a minimal Kirikiroid2 executable with placeholder/diagnostic platform backend.
- **Gate:** clean Apple Silicon runner can build from a fresh checkout with no undeclared local files or Android prebuilts.

### Phase 3 — Native macOS platform backend
- [ ] App lifecycle and filesystem.
- [ ] Window/rendering/input.
- [ ] Audio.
- [ ] Video.
- [ ] Crash/logging.
- **Gate:** engine demo runs interactively on macOS and exits cleanly.

### Phase 4 — Game compatibility
- [ ] TJS2/KAG smoke tests.
- [ ] XP3 plain archive tests.
- [ ] XP3 custom filter/decryption tests using legally supplied fixtures.
- [ ] Built-in plugin registration and plugin behavior tests.
- [ ] Audio/video/font/render/input/save regression suite.
- **Gate:** documented game compatibility matrix; no claims based only on successful process launch.

### Phase 5 — GalLib replacement
- [ ] Bundle Kirikiroid2-Mac as the only primary runtime.
- [ ] Adapt game argument, working directory and save-path contract.
- [ ] Integrate logs, termination and error reporting.
- [ ] Update runtime probe and packaging workflows.
- [ ] Remove old Wamsoft runtime only after all replacement gates pass.
- **Gate:** GalLib can import, launch, monitor and stop a tested game through Kirikiroid2-Mac.

## 9. Immediate Phase 2 questions to resolve in source

1. What exact Cocos2d-x revision is expected by the source? The current tree references `vendor/cocos2d-x/current`, but does not include that directory or a visible immutable pin.
2. Where are the vendor acquisition scripts / manifests for FreeType, FFmpeg, OpenAL, OpenCV, libarchive, JXR, BPG, FMOD and other dependencies?
3. Which code paths are actually required for a desktop build, and which Android-only modules can be excluded?
4. Does the current Cocos2d-x fork contain a desktop macOS backend, or must the project use a clean upstream Cocos2d-x desktop build plus compatibility patches?
5. Which Android-specific storage/UI assumptions in `Application.cpp` and `MainScene.cpp` must be replaced with macOS file panels and app lifecycle?
6. Can the Linux platform backend be adapted, or are there Android-specific assumptions in generic code that require a new platform abstraction?

## 10. Source references

- Kirikiroid2 repository: https://github.com/zeas2/Kirikiroid2
- Upstream README: https://github.com/zeas2/Kirikiroid2/blob/master/readme.md
- Upstream license: https://github.com/zeas2/Kirikiroid2/blob/master/LICENSE
- Core Android build: https://github.com/zeas2/Kirikiroid2/blob/master/src/core/Android.mk
- Plugin Android build: https://github.com/zeas2/Kirikiroid2/blob/master/src/plugins/Android.mk
- Android application build: https://github.com/zeas2/Kirikiroid2/blob/master/project/android/jni/Android.mk
- GalLib architecture: ../docs/architecture.md
- GalLib runtime research: ../docs/runtime-research.md
- Cocos2d-x v4 platform overview (reference only; not proof that Kirikiroid2's expected version is compatible): https://github.com/cocos2d/cocos2d-x/tree/v4

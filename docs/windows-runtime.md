# Windows games on macOS

GalLib supports two distinct ways to run a KiriKiri game. They are alternatives, not a universal translation layer.

## 1. Native macOS KiriKiri runtime

Use the bundled or configured Wamsoft KiriKiri Z SDL3 runtime when the game works with the macOS build and its available plugins. This path does not load Windows PE DLLs.

## 2. Original Windows build through Wine

For a game that requires Windows-only DLL plugins or Win32 APIs, use a Wine-compatible runtime installed separately by the user.

1. Install and configure Wine or CrossOver yourself.
2. In GalLib → Runtime, choose the runtime's `wine` executable.
3. Optionally choose an existing, initialized Wine Prefix or CrossOver Bottle. GalLib passes this directory through `WINEPREFIX`; before launch it checks for the standard prefix structure (`drive_c`, `system.reg`, and `user.reg`). It does not create, initialize, or modify the prefix.
4. In the game's detail view, choose the original Windows `.exe` belonging to that game.
5. Select **通过 Wine 启动**. GalLib launches the executable directly (without a shell), sets the game's directory as the working directory, and records stdout/stderr in the normal GalLib log directory.

For CrossOver, the `wine` command is commonly located inside the CrossOver application bundle. CodeWeavers documents the `WINEPREFIX` environment variable and bottle model; consult its [Mac User Guide](https://support.codeweavers.com/en_US/user-guides/crossover-mac-user-guide) and [advanced configuration guide](https://support.codeweavers.com/advanced-crossover-mac-configuration) for the installed version's exact layout.

## Important limitations

- A successful process launch does not prove the game is playable.
- Wine does not guarantee that every Windows plugin, custom archive filter, codec, video path, input API, or DRM system will work.
- The selected prefix must already exist, be initialized, and contain any dependencies the game needs.
- The selected executable must be the game's own Windows build, not an installer, updater, or unrelated helper.
- The native KiriKiri runtime and Wine runtime have separate compatibility characteristics; GalLib does not silently switch between them.
- GalLib does not bundle Wine/CrossOver, game files, proprietary DLLs, or dependency installers.

Record compatibility only after testing the title screen, interaction, saves, audio/video, and the full game flow on the target Mac.

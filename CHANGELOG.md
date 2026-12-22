# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [2.2.0] - 2026-12-22

### Added
- Application logo (`resources/glassy.png`, `glassy.ico`, `glassy.icns`): a blue glass lens with a white rim and magnifier handle on a rounded gradient tile. It is used as the Windows exe, tray and window icon, the macOS app icon, and the Linux launcher icon. Regenerate it with `python tools/make_icon.py` (needs Pillow).
- Windows setup program: `Glassy-vX.Y.Z-win-x64-setup.exe` (NSIS, `installer/glassy.nsi`). Installs per user in `%LOCALAPPDATA%\Programs\Glassy` (no admin rights), adds Start Menu and Desktop shortcuts, registers an uninstaller in Apps & Features, and stops a running Glassy before updating. Single portable `Glassy.exe` is still available in the zip.
- macOS disk image: `Glassy-vX.Y.Z-macos-universal.dmg` with an Applications shortcut. The app bundle now contains `Glassy.icns` and is built as a universal binary (Intel x86_64 and Apple Silicon arm64).
- Linux `.deb` package (`Glassy-vX.Y.Z-linux-x64.deb`, built by `tools/make-deb.sh`): installs `/usr/bin/glassy`, a desktop entry and the 256 px icon, so Glassy appears in the application menu.

## [2.1.0] - 2026-12-21

### Added
- "Show the lens in screenshots and streams" option (off by default): Windows checkbox in the settings window (`HideCapture` registry value), macOS menu bar item (`show_in_capture`), Linux `exclude_capture=0`. While the option is on, Glassy hides the lens only for the moment of its own screen capture, so the lens is visible in screenshots, recordings and streams without capturing itself.
- macOS (Cocoa / CoreGraphics) backend: `src/glassy_macos.m`, built as `Glassy.app` with `./build-macos.sh`. Menu bar icon with lens size, zoom, wheel-only-with-Ctrl and launch-at-login options; `Ctrl+Alt+Z` hotkey; menu bar icon marks ON/OFF; the lens is excluded from screen capture (`NSWindowSharingNone`).
- Linux (X11) backend: `src/glassy_linux.c`, built with `./build-linux.sh` (needs `libX11`, `libXext`, `libXi`). Same lens, `Ctrl+Alt+Z` hotkey, wheel zoom and Shift+wheel resize (XInput2). Settings in `~/.config/glassy/settings.conf`. Click-through round overlay via XShape; the lens hides itself for each capture so it never shows itself.
- `src/glass.h`: the liquid-glass rendering core (tables, refraction, chromatic aberration, rim, glint, inner shadow) is now shared by all three backends instead of living inside the Windows file.
- `build-macos.sh` and `build-linux.sh` build scripts.

### Fixed (Windows)
- The tray icon was made from an all-black 1-bit mask, so it appeared as a solid blue square. It is now a 32 bpp icon with an alpha channel (round glass disc with a white rim and a magnifier handle).
- Exiting from the tray while the lens was on showed a "Glassy OFF" toast during shutdown. No toast is shown while the app is exiting.
- The "Run at Windows startup" checkbox in the settings window stayed stale after toggling the same option from the tray menu. It is now synced.
- Version numbers now match across the code, `resources/glassy.rc` and `resources/glassy.manifest` (all 2.0.0; the resources still said 1.5.0).
- `build.sh` failed on MSYS2 and Windows MinGW shells because it only looked for the `x86_64-w64-mingw32-*` tool names. It now falls back to plain `gcc` and `windres`.
- `glass_build` now checks the result of every allocation and reports failure instead of crashing on out-of-memory.

## [2.0.0] - 2026-10-21

### Fixed
- Windows 10: the lens captured itself and showed lenses nested inside lenses. The lens is now always excluded from screen capture (`WDA_EXCLUDEFROMCAPTURE`), on every start and every time it is shown.

### Removed
- The "Show the lens in screenshots and streams" option and its `HideCapture` registry value. The lens is no longer visible in screenshots or recordings.

### Changed
- Windows 10 version 2004 (build 19041) or later is required. On older builds Glassy shows a warning because the lens cannot be hidden from capture there.

## [1.5.0] - 2026-10-21

First public release.

### Added
- Round lens that follows the cursor and is click-through.
- Liquid glass edge: refraction, chromatic aberration, specular rim, glint and inner shadow.
- Mouse wheel zoom (1.25x to 20x) and Shift + wheel lens resizing (150 to 900 px).
- Global hotkey `Ctrl+Alt+Z` and an on-screen ON/OFF notification.
- Tray icon with menu, quick lens size presets and a settings window.
- Optional start with Windows (enabled on first run).
- Option to zoom only while Ctrl is held, so normal scrolling keeps working.
- Persistent settings stored in `HKEY_CURRENT_USER\Software\Glassy`.
- Build scripts for MinGW-w64 and GitHub Actions workflows for CI and releases.

[2.0.0]: https://github.com/ridvanaslan0/Glassy/releases/tag/v2.0.1
[1.5.0]: https://github.com/ridvanaslan0/Glassy/releases/tag/v2.0.0

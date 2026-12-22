# Glassy

A tiny, fast, round screen magnifier with a **liquid glass** edge — for Windows, macOS and Linux.
Press a hotkey, a glass lens follows your cursor, scroll the mouse wheel to zoom.


[![Build](https://github.com/ridvanaslan0/glassy/actions/workflows/build.yml/badge.svg)](https://github.com/ridvanaslan0/glassy/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![Glassy lens preview](docs/preview.png)

*The lens edge, rendered by Glassy's own code from a synthetic test pattern.*

## Features

- **Round lens that follows the cursor** and never blocks clicks (click-through).
- **Liquid glass edge**: light refraction, chromatic aberration, a bright specular rim, a soft glint and an inner shadow. The same code (`src/glass.h`) renders the lens on every platform.
- **Mouse wheel zoom** (1.25x to 20x) and **Shift + wheel** to resize the lens (150 to 900 px).
- **Global hotkey** `Ctrl+Alt+Z` to turn the lens on and off.
- **On-screen notification**: a small toast with a green or red dot says whether Glassy is ON or OFF (Windows).
- **Starts with Windows / macOS login** (optional, enabled on first run on Windows, easy to turn off).
- **Never captures itself**: the lens is hidden from screen capture by default, so there is no lens-inside-lens effect. Turn on **Show the lens in screenshots and streams** to make the lens visible in captures; it still does not capture itself.
- **Settings** for lens size, zoom level and options. Settings are saved automatically.
- **Tiny and dependency-free**: one C file per platform (plus the shared `glass.h`), about 40 KB, no runtime or installer needed.
- **Idle-friendly**: no CPU use while the lens is off, and almost none while nothing on screen changes.

## Platform support

| | Windows 10 (2004+) / 11 | macOS 10.15+ | Linux (X11) |
| --- | --- | --- | --- |
| Lens, glass edge, zoom, Shift+wheel resize | yes | yes | yes |
| Global hotkey `Ctrl+Alt+Z` | yes | yes (Control+Option+Z) | yes |
| Wheel is swallowed while zooming | yes | yes | no — the wheel also scrolls the app under the cursor (use `ctrl_only=1` to zoom only with Ctrl) |
| Tray / menu bar icon, settings window, toast | tray icon, menu, settings window, toast | menu bar icon, menu | none — settings live in `~/.config/glassy/settings.conf` |
| Hidden from screen capture | yes (WDA_EXCLUDEFROMCAPTURE) | yes (`NSWindowSharingNone`) | yes, by hiding the lens during each capture (set `exclude_capture=0` to turn that off) |
| Start at login | yes (registry) | yes (LaunchAgent) | no — add `glassy` to your desktop's autostart yourself |

## Install

### Windows

1. Download `Glassy-vX.Y.Z-win-x64-setup.exe` from the [Releases](https://github.com/ridvanaslan0/glassy/releases) page and run it. The setup installs Glassy for your user only (no admin rights needed) in `%LOCALAPPDATA%\Programs\Glassy`, adds Start Menu and Desktop shortcuts, and registers an uninstaller in Apps & Features.
2. Prefer a portable copy? Download `Glassy-vX.Y.Z-win-x64.zip` instead, extract it and run `Glassy.exe`.
3. Look for the Glassy icon in the system tray (it may be inside the `^` overflow menu).

Windows SmartScreen may warn about an unknown publisher because the executable is not code-signed. Choose **More info**, then **Run anyway**. You can also build it yourself, see below.

**Requirements:** Windows 10 version 2004 (build 19041) or later, or Windows 11, 64-bit. Older Windows 10 builds cannot hide the lens from screen capture, so Glassy shows a warning and the lens may appear inside itself there.

### macOS

1. Build the app bundle (see below) and run `open build/Glassy.app`, or copy `Glassy.app` to `/Applications` and run `./build/Glassy.app/Contents/MacOS/Glassy` directly.
2. Grant **Screen Recording** (to capture the screen) and **Accessibility** (to read the mouse wheel) when macOS asks. Both live in System Settings > Privacy & Security.
3. Look for the magnifier icon in the menu bar.

You can also download `Glassy-vX.Y.Z-macos-universal.dmg` from the [Releases](https://github.com/ridvanaslan0/glassy/releases) page: open the disk image and drag `Glassy.app` into `Applications`. The app is a universal binary (Intel x86_64 and Apple Silicon arm64). `Glassy-vX.Y.Z-macos-universal.zip` has the same app bundle.

**Requirements:** macOS 10.15 (Catalina) or later.

### Linux

1. Download `Glassy-vX.Y.Z-linux-x64.deb` from the [Releases](https://github.com/ridvanaslan0/glassy/releases) page and install it with `sudo apt install ./Glassy-vX.Y.Z-linux-x64.deb`. It installs `/usr/bin/glassy`, a desktop entry and the app icon, so Glassy shows up in your application menu (under Utilities / Accessibility). Remove it with `sudo apt remove glassy`.
2. Without a package manager: download `Glassy-vX.Y.Z-linux-x64.tar.gz`, extract it and run `./glassy` (or `./glassy &`), or build `build/glassy` (see below) and add it to your desktop's autostart.
3. Press `Ctrl+Alt+Z` to toggle the lens. Quit with `Ctrl+C` in the terminal or `pkill glassy`.

**Requirements:** X11 with the XShape and XInput2 extensions and the `libX11`, `libXext`, `libXi` libraries. A compositing manager (mutter, kwin, picom, ...) is recommended for the soft glass edge; without one the lens has a hard circular edge. Under Wayland, the lens runs through XWayland, but the wheel and the hotkey only work while an X11 window has focus — a native Wayland backend is not included. There is no tray icon on Linux; use the settings file for size, zoom and options.

## Usage

| Action | How |
| --- | --- |
| Turn the lens on or off | `Ctrl+Alt+Z` (macOS: Control+Option+Z), or the tray / menu bar icon (left click on Windows) |
| Zoom in / out | Mouse wheel while the lens is on |
| Change lens size | `Shift` + mouse wheel while the lens is on |
| Open settings | Windows: right click the tray icon, then **Settings...** — macOS: menu bar icon — Linux: edit `~/.config/glassy/settings.conf` |
| Quick lens size presets | Tray menu on Windows, menu bar icon on macOS, or edit `size=` in the settings file on Linux |
| Quit | Tray menu **Exit** (Windows), **Quit Glassy** (macOS), `Ctrl+C` or `pkill glassy` (Linux) |

On Windows and macOS, while the lens is on, the mouse wheel is captured for zooming everywhere. If you would rather keep normal scrolling, enable **Zoom with the wheel only while Ctrl is held** in the settings (macOS: menu bar menu, Linux: `ctrl_only=1`).

### Settings

| Option | Default | Description |
| --- | --- | --- |
| Lens size | 400 px | Diameter of the lens |
| Zoom level | 2.5x | Magnification used when the lens opens |
| Run at Windows / macOS login | On (Windows), Off (macOS) | Adds or removes a per-user startup entry (no admin rights needed) |
| Zoom with the wheel only while Ctrl is held | Off | Lets the wheel scroll normally unless Ctrl is pressed |
| Show the lens in screenshots and streams | Off | Makes the lens visible in screenshots, recordings and streams. Linux: `exclude_capture=0` |

Settings storage:

- **Windows**: registry under `HKEY_CURRENT_USER\Software\Glassy`. To remove everything, turn off startup in the settings, exit Glassy, delete `Glassy.exe` and delete that registry key (and the `Glassy` value under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`).
- **macOS and Linux**: `~/.config/glassy/settings.conf` (Linux also uses `$XDG_CONFIG_HOME/glassy/settings.conf`):

  ```ini
  size=400          # lens diameter in px (150 - 900)
  zoom=2500         # zoom level x1000 (2500 = 2.5x, 1250 - 20000)
  ctrl_only=0       # 1 = zoom with the wheel only while Ctrl is held
  show_in_capture=0 # macOS: 1 = show the lens in screenshots and streams
  exclude_capture=1 # Linux: 0 = show the lens in screenshots and streams
  ```

  The file is read at start and written when you change size or zoom (macOS writes it through the menu; Linux writes it when the lens turns off or the app quits).

## How it works

Glassy is written in plain C against each platform's native API (Win32, Xlib, Cocoa/CoreGraphics) and runs three threads on Windows so that nothing can make your mouse feel slow:

- **Hook thread**: a low-level mouse hook that only reads wheel events. It never draws.
- **Lens thread**: grabs the area around the cursor, applies the liquid glass transform and updates a layered window in a single `UpdateLayeredWindow` call, paced by `DwmFlush` to your display refresh rate. If nothing changed, it skips the frame.
- **Main thread**: tray icon, hotkey, notification toast and the settings window.

The macOS and Linux builds use a single event-driven loop with the same capture -> transform -> skip-if-unchanged -> draw pipeline.

The glass effect is built from lookup tables that are computed once per lens size in `src/glass.h`. Each frame only samples the captured pixels (bilinear) and blends the precomputed highlights, so it stays fast on the CPU.

## Build from source

No third-party dependencies. Each platform builds with its own script; the result goes to `build/`.

**Windows** (`build/Glassy.exe`):

```bash
./build.sh        # MinGW-w64 cross build from Linux/macOS, or from an MSYS2 shell
```

```bat
build.bat         :: Windows (MSYS2 MinGW shell with gcc and windres on PATH)
```

`build.sh` uses the `x86_64-w64-mingw32-*` cross tools if they exist, otherwise plain `gcc` and `windres` (MSYS2, or Homebrew's `mingw-w64` on macOS). On Debian/Ubuntu: `sudo apt install mingw-w64`.

**Linux** (`build/glassy`):

```bash
sudo apt install build-essential libx11-dev libxext-dev libxi-dev   # Debian/Ubuntu
./build-linux.sh
```

**macOS** (`build/Glassy.app`):

```bash
xcode-select --install   # Xcode command line tools
./build-macos.sh
```

Pushing a tag such as `v2.2.0` makes GitHub Actions build all three platforms and attach the installers to a GitHub Release automatically: Windows zip and setup exe, Linux tar.gz and .deb, macOS dmg and zip, each with a `.sha256` file. See [`.github/workflows/release.yml`](.github/workflows/release.yml). The build workflow compiles and packages all three platforms on every push to `main`.

**Logo / icon:** `resources/glassy.png`, `glassy.ico`, `glassy.icns` and `glassy-256.png` are generated by `tools/make_icon.py` (needs Pillow: `pip install pillow`). Run `python tools/make_icon.py` to regenerate them.

**Packages locally:**

```bash
./build.sh && makensis -DVERSION=2.2.0 installer/glassy.nsi          # Windows setup -> dist/Glassy-Setup-2.2.0.exe
./build-linux.sh && bash tools/make-deb.sh 2.2.0                      # Linux .deb  -> dist/Glassy-2.2.0-linux-x64.deb
./build-macos.sh                                                      # macOS app bundle with icon (dmg is made in CI)
```

## Project layout

```
src/glass.h             shared liquid-glass rendering core (portable C, used by every platform)
src/glassy.c            Windows (Win32) backend
src/glassy_macos.m      macOS (Cocoa / CoreGraphics) backend
src/glassy_linux.c      Linux (X11 / XShape / XInput2) backend
resources/glassy.rc     version info, icon and manifest resource (Windows)
resources/glassy.manifest   DPI awareness and visual styles (Windows)
resources/glassy.ico, glassy.icns, glassy.png   application logo (generated by tools/make_icon.py)
resources/glassy.desktop    Linux desktop entry
installer/glassy.nsi   Windows setup (NSIS)
tools/make_icon.py      regenerates the logo files (needs Pillow)
tools/make-deb.sh       builds the Linux .deb package
build.sh, build.bat     Windows build scripts
build-linux.sh          Linux build script
build-macos.sh          macOS build script
.github/workflows/      CI build and release automation
docs/                   images
release/                prebuilt Glassy.exe for convenience
```

## Known limitations

- The screen is captured with GDI on Windows, XGetImage on Linux and CGWindowListCreateImage on macOS, so some content (for example hardware-accelerated overlay video, DRM video, or protected windows) may appear black or stale inside the lens. On macOS, capturing other apps' windows needs the Screen Recording permission.
- Semi-transparent "layered" windows, such as some tooltips, do not appear inside the magnified view (Windows GDI capture).
- Only the screen under the cursor area is magnified; the lens is not clamped to stay inside the screen edge.
- At the largest lens size (900 px) the frame rate can drop below 60 fps on slower CPUs.
- Exclusive-fullscreen games may draw over the lens.
- Linux: the wheel is read but not swallowed, so the window under the cursor still scrolls while you zoom. Linux: hiding the lens during each capture can flicker with some compositors; set `exclude_capture=0` in the settings file to disable it (the lens will then show itself). Linux: on Wayland desktops the lens runs through XWayland and input only works while an X11 window has focus.
- macOS: the screen capture API used (`CGWindowListCreateImage`) is deprecated by Apple (still present and working on macOS 14/15) and needs Screen Recording permission; the wheel needs Accessibility permission.

## Troubleshooting

- **"The Ctrl+Alt+Z hotkey is already in use"**: another program owns that shortcut. Close it, or change `HOTKEY_MOD` and `HOTKEY_VK` at the top of `src/glassy.c` and rebuild. On Linux the same message appears on stderr; on macOS the hotkey simply does nothing if another app owns it.
- **The tray icon is missing**: check the `^` overflow area of the taskbar and drag the icon out to pin it.
- **The lens is visible in streams and screenshots with the option on**: that is expected. On Windows Glassy removes the lens from its own screen grab for a moment on each frame, so the lens may briefly flicker in a stream capture on some systems.
- **The lens looks like an endless tunnel (lens inside lens)**: this means the lens is capturing itself. Glassy hides the lens from capture to prevent this, which needs Windows 10 version 2004 (build 19041) or later. Update Windows, or open an issue if it still happens.
- **macOS: the lens stays empty or does not zoom with the wheel**: grant Screen Recording and Accessibility in System Settings > Privacy & Security, then restart Glassy.
- **Linux: the wheel does not zoom**: your X server needs the XInput2 extension (`libXi`); Glassy prints a warning on stderr when it is missing. On Wayland, focus an X11 window (or run an X11 session).

## Contributing

Bug reports and pull requests are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)

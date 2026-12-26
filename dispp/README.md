---
title: dispp
subtext: Lightweight native macOS menu-bar app for high-refresh Android tablet mirroring with screen-off control, audio forwarding, and per-app windows.
order: 2
portfolioMode: summary
date: Dec 2026
stack: [Swift, AppKit, scrcpy, adb, macOS]
extent: [Develop]
contribution: Solo Developer
category: Personal
---

# Dispp

## Portfolio

**Dispp** (`dispp`) is a lightweight native macOS menu-bar app (AppKit, ~293 KB binary, zero Electron) that turns a USB- or Wi-Fi-connected Android tablet into an iPhone-Mirroring-style experience powered by `scrcpy` and `adb`. Use your tablet from your Mac with its physical screen turned off, full keyboard and touch/mouse control, forwarded audio, per-app virtual-display windows, and refresh-rate locking up to 90/120 FPS.

### Features
- **Screen-Off Control**: Mirrors with `--turn-screen-off` enabled by default so the tablet panel stays dark while Android remains awake for keyboard and touch input (`Cmd+O` / `Opt+O` toggles panel off/on).
- **Keyboard, Touch & Mouse Modes**: Switch between `SDK` (instant typing + click/drag/scroll/pinch touch input) and `UHID` (physical HID keyboard and captured pointer).
- **90 / 120 FPS Presets & Auto Refresh-Rate Locking**: Includes `Performance (120 fps)`, `Smooth (90 fps)`, `Balanced (60 fps)`, `Battery Saver (30 fps)`, and `Wireless (60 fps)` presets with automatic `h265 → h264` fallback, live FPS readout, Mac ProMotion detection, and automatic `peak_refresh_rate` / `min_refresh_rate` locking (restored on exit).
- **Audio Forwarding**: Routes all tablet audio to the Mac (`--audio-source=output`) or duplicates to both devices (`--audio-source=playback --audio-dup`).
- **Virtual-Display App Windows**: Launch individual tablet apps in separate Mac windows via `scrcpy --list-apps` + `--new-display`.
- **Wireless, Tools & Notifications**: Wi-Fi pairing (`adb tcpip`), screenshot capture, MP4 recording, clipboard autosync, launch at login (`SMAppService`), optional Quick Mode (`execv`), and experimental notification polling.

<!-- portfolio-jp
**Dispp**（`dispp`）は、`scrcpy` と `adb` を活用し、USB または Wi-Fi 接続の Android タブレットを macOS の「iPhone ミラーリング」のように操作できる超軽量ネイティブメニューバーアプリ（Swift / AppKit、約293KB、Electron不使用）です。

タブレット本体の画面を消灯したまま Mac からキーボード・タッチ・マウス操作、音声転送（`--audio-source=output` / `--audio-dup`）、90/120 FPS プリセットと自動リフレッシュレート固定（終了時に復元）、個別アプリの仮想ディスプレイウィンドウ起動、ワイヤレス接続、スクリーンショット・録画などに対応しています。
-->

---

## Requirements

- macOS 13.0+
- Homebrew packages:
  ```bash
  brew install scrcpy android-platform-tools
  ```
- Android tablet with **USB Debugging** enabled

## Build & Install

```bash
chmod +x macos-app/build-app.sh mirror-tablet.sh
./macos-app/build-app.sh
cp -R Dispp.app /Applications/Dispp.app
open /Applications/Dispp.app
```

## Run Tests

```bash
swiftc -O -module-cache-path /tmp/swift-cache \
  macos-app/Sources/Presets.swift \
  macos-app/Sources/Settings.swift \
  macos-app/Sources/ScrcpyArgs.swift \
  macos-app/Sources/RefreshRate.swift \
  macos-app/Sources/BinaryLocator.swift \
  macos-app/Sources/DeviceManager.swift \
  macos-app/Sources/ScrcpySession.swift \
  macos-app/Sources/AppLauncher.swift \
  macos-app/Sources/NotificationBridge.swift \
  macos-app/Tests/RunTests.swift \
  -o /tmp/dispp-tests -framework Cocoa -framework UserNotifications
/tmp/dispp-tests
```

## Usage Notes

- **Screen off:** Do not press the tablet's physical power button (that puts Android into Doze/sleep and turns mirroring black). Leave the tablet awake and let Dispp turn off only the display panel (`--turn-screen-off`, or `Cmd+O` / `Opt+O` inside the window). Press `Cmd+Shift+O` / `Opt+Shift+O` or use **Wake Tablet Screen** to turn the panel back on.
- **Audio:** Enable **D → Audio & Window → Forward Audio**. Leave **Keep Audio on Tablet** off to route all sound to the Mac (`--audio-source=output`), or turn it on for dual playback (`--audio-source=playback --audio-dup`).
- **90 Hz vs 120 Hz:** Verified on a Samsung Galaxy Tab S9 FE (`SM-X510`, Android 16, max panel rate 90 Hz) with a 120 Hz MacBook Pro (Liquid Retina XDR). Dispp locks `peak_refresh_rate`/`min_refresh_rate` during `Smooth (90 fps)` / `Performance (120 fps)` sessions and restores the original values on exit.

## Structure

```text
dispp/
├── macos-app/
│   ├── Sources/          # Swift/AppKit menu-bar app modules (each ≤ 300 lines)
│   ├── Tests/            # Pure Swift unit test runner (63 assertions)
│   ├── build-app.sh      # Compiles Dispp.app, icon, and LSUIElement Info.plist
│   └── DisppLauncher.swift
├── docs/FEATURE-PLAN.md  # Design & verification plan
└── mirror-tablet.sh      # Minimal CLI fallback
```

# Dispp — Feature Plan (120 FPS + "iPhone Mirroring"-style Tablet Control)

> Handoff document for the implementing agent. Read fully before coding.
> Verified against the installed **scrcpy 5.2** (`scrcpy --help`) on 2026-12-26.
> Items marked **⚠️ Unverified** are device-dependent and must be tested on the real tablet before relying on them.

---

## 0. Current State (baseline)

| File | Role |
| :--- | :--- |
| `macos-app/DisppLauncher.swift` | Top-level Swift script: finds `adb`/`scrcpy`, waits for an authorized USB device (NSAlert retry loop), then `execv`s scrcpy with fixed flags (`--max-fps 60`, `--video-bit-rate 16M`, `--no-audio`, …). |
| `macos-app/build-app.sh` | `swiftc` → `Dispp.app/Contents/MacOS/Dispp`, generates "D" `AppIcon.icns` + `scrcpy.png`/`disconnected.png` (used via `SCRCPY_ICON_DIR`), writes `Info.plist`. |
| `mirror-tablet.sh` | Plain CLI equivalent of the launcher flags. |

**Key limitation:** because the launcher `execv`s into scrcpy, Dispp has no UI of its own after launch (no menu bar, no settings, no multi-window, no notifications). Most features below require changing this.

---

## 1. Architecture Change (do this first)

Replace "exec and disappear" with a **lightweight menu-bar agent** that spawns scrcpy as child processes.

```mermaid
flowchart LR
  MB["MenuBarController (NSStatusItem)"] --> DM["DeviceManager (adb)"]
  MB --> SS["ScrcpySession(s) (child Process)"]
  MB --> AL["AppLauncher (--list-apps)"]
  MB --> NB["NotificationBridge"]
  SS --> PR["Presets / Settings (UserDefaults)"]
  DM --> SS
```

- `Info.plist`: add `LSUIElement = true` (no Dock icon for the agent; scrcpy windows still get the "D" icon via `SCRCPY_ICON_DIR`).
- Keep a **"Quick Mode"** setting that preserves today's `execv` behaviour for users who want zero resident process.
- Sessions are `Process` instances; track them in a dictionary keyed by session id, observe `terminationHandler` to update UI.
- Always set `PATH` and `SCRCPY_ICON_DIR` in the child `environment` (same values as today).

### Proposed file layout (each file ≤ 300 lines — project rule)

```
macos-app/Sources/
  main.swift               // NSApplication bootstrap only (top-level code allowed ONLY here)
  AppDelegate.swift
  MenuBarController.swift  // NSStatusItem + NSMenu
  DeviceManager.swift      // adb devices / track-devices / wireless connect
  ScrcpySession.swift      // Process wrapper, start/stop, stdout/stderr capture
  ScrcpyArgs.swift         // builds [String] args from a Preset (pure, unit-testable)
  Presets.swift            // Preset model + defaults
  Settings.swift           // UserDefaults-backed settings
  AppLauncher.swift        // parses `scrcpy --list-apps`
  NotificationBridge.swift // Android notifications -> macOS (Phase 4)
  RefreshRate.swift        // 120 Hz helpers (Phase 2)
```

Update `build-app.sh` to compile `macos-app/Sources/*.swift` instead of the single file. Keep `DisppLauncher.swift` logic but move it into these modules.

---

## 2. 120 FPS Support

`--max-fps` is only a **cap**. Real 120 FPS needs every link in the chain to run at 120:

| Link | Requirement | How to check / set |
| :--- | :--- | :--- |
| Tablet panel | Display must actually be refreshing at 120 Hz. Android only produces new frames when content changes; "Adaptive" modes may drop to 60 Hz or lower on static content. | `adb shell dumpsys display \| grep -iE "refreshRate\|fps"` to list supported modes. User setting: Samsung *Settings → Display → Motion smoothness → Adaptive/High*. |
| Encoder | Hardware encoder must sustain 120 FPS at the chosen resolution. | `scrcpy --list-encoders`. Lower resolution with `--max-size` (e.g. `1920`) if FPS drops. |
| Transport | Enough bandwidth. | Use a USB 3 cable/port. Raise `--video-bit-rate` (e.g. `24M`–`32M`). |
| Codec | Better quality per bit. | `--video-codec=h265` (supported values: h264, h265, av1, vp8, vp9). Fall back to h264 if the device encoder fails. |
| Mac display | To *see* 120 FPS, the Mac screen must be 120 Hz (ProMotion / 120 Hz external). On a 60 Hz display the extra frames are dropped. | `NSScreen.maximumFramesPerSecond` (macOS 12+) on the screen the window is on. |

### Implementation

1. Add a **Preset** enum: `performance120`, `balanced60`, `batterySaver`, `wireless`.
   - `performance120`: `--max-fps=120 --video-codec=h265 --video-bit-rate=32M --max-size=1920 --video-buffer=0`
   - `balanced60`: current flags.
   - `batterySaver`: `--max-fps=30 --video-bit-rate=8M --max-size=1280 --turn-screen-off`
2. **Auto fallback:** if scrcpy exits early with an encoder error in stderr when using h265, retry once with `--video-codec=h264`. Capture stderr in `ScrcpySession` to detect this.
3. **Mac display check:** if `NSScreen.main?.maximumFramesPerSecond < 120`, show a non-blocking note in the menu ("Your display is 60 Hz — 120 FPS will not be visible").
4. **Measure:** add a "Show FPS" toggle that adds `--print-fps` and surfaces the parsed value from stdout in the menu (verify the exact stdout format before parsing — do not guess).
5. **⚠️ Unverified — forcing 120 Hz on the tablet:** some Android builds honour `adb shell settings put system peak_refresh_rate 120` / `min_refresh_rate 120`; Samsung uses its own key (inspect with `adb shell settings list secure \| grep -i refresh`). If used: read the original value first, set while mirroring, **restore on session exit**. Make this opt-in.
6. **⚠️ Unverified — encoder tuning:** `--video-codec-options` accepts Android `MediaFormat` keys (e.g. `priority:int=0` for realtime, `operating-rate:int=120`). Test per-device; keep off by default.

**Acceptance:** On a 120 Hz Samsung tablet + ProMotion Mac, `--print-fps` reports ≥ 100 FPS while scrolling a list.

---

## 3. "iPhone Mirroring"-style Features

macOS iPhone Mirroring = use the phone from the Mac while the phone stays locked/dark, launch apps, get notifications, drag files, keyboard input. Mapping to Android/scrcpy:

| iPhone Mirroring feature | Dispp approach | scrcpy flags / tools |
| :--- | :--- | :--- |
| Phone stays dark while used from Mac | Turn tablet screen off but keep mirroring | `-S` / `--turn-screen-off`; shortcut `MOD+o` / `MOD+Shift+o`; `--power-off-on-close` option |
| Open individual apps in their own window | **Virtual display per app** — app runs on a hidden display, the physical tablet screen is untouched | `--new-display=WxH[/dpi]` + `--start-app=<package>`; `--flex-display` (resize virtual display with window); `--no-vd-system-decorations`; `--vd-name`; `--vd-desktop-mode` (Android 17+ only) |
| App library / launcher | Menu-bar app list with search + favourites | `scrcpy --list-apps` (parse output; verify format on device first) |
| Notifications on Mac | Phase 4 (below) | adb `dumpsys` or companion app |
| Clipboard | Built in to scrcpy (auto sync both ways while a session runs) | Default; `--no-clipboard-autosync` to disable; `--legacy-paste` fallback |
| Drag & drop files | Built in: APK → install, other files → pushed to device | Default behaviour; target dir configurable via `--push-target` |
| Mac keyboard as real keyboard | Physical-HID keyboard emulation (correct shortcuts, IME behaviour) | `--keyboard=uhid` (default `sdk`); layout must be configured once on device |
| Mac trackpad/mouse | Keep touch-like input by default; offer real mouse pointer mode | `--mouse=sdk` (default) or `--mouse=uhid` (captures Mac cursor) |
| Audio from tablet on Mac | Remove `--no-audio` (Android 11+) | `--audio-source=output` or `playback` + `--audio-dup` (keep sound on tablet too) |
| Wireless use | Pair once over USB, then connect over Wi-Fi | `--tcpip[=ip[:port]]`, `-e/--select-tcpip`, `adb mdns services` |
| Gamepad | Pass Mac controllers through | `--gamepad=uhid` |
| Window behaviour | Always-on-top / borderless / remembered position | `--always-on-top`, `--window-borderless`, `--window-x/y/width/height` |

### 3.1 Virtual-display app windows (highest value)

- Menu → "Open App…" → picker from `AppLauncher` → spawn a **new** `ScrcpySession` with:
  `--new-display=<W>x<H>/<dpi> --start-app=<package> --no-audio --window-title=<App Name>`
  (default size e.g. `1280x800/240`; let user override per app).
- Multiple apps = multiple scrcpy processes. Each window is independent (like separate Mac windows).
- Use `--start-app=+<package>` to force-stop before launch when the app misbehaves on a new display (documented in `--help`).
- Use `--display-ime-policy=local` so the keyboard appears in the virtual-display window.
- Persist per-app favourites + last window size in `Settings`.

### 3.2 Auto-connect & device status

- Replace the NSAlert loop with `DeviceManager` running `adb track-devices` (long-lived Process, streams changes) — update menu icon state: disconnected / unauthorized / ready.
- Optional "Auto-start mirroring when tablet is plugged in".
- Optional "Launch at login" via `SMAppService.mainApp.register()` (macOS 13+, matches `LSMinimumSystemVersion 13.0`).

### 3.3 Wireless pairing flow

1. While on USB: `adb tcpip 5555`, read device IP (`adb shell ip route` / `ip addr show wlan0`), then `adb connect <ip>:5555`. Or simply use scrcpy's `--tcpip` which automates this.
2. Save the IP; menu "Connect Wirelessly" uses `--tcpip=<ip>`.
3. Wireless preset caps to `--max-fps=60 --video-bit-rate=8M` by default (Wi-Fi jitter); optional `--video-buffer=50`.

### 3.4 Extras (lower priority)

- **Screenshot:** `adb exec-out screencap -p > ~/Desktop/Dispp-<date>.png`.
- **Recording:** session option `--record=<file>.mp4` (`--record-format`).
- **Webcam:** `--video-source=camera` shows the tablet camera in a window. Exposing it as a *macOS camera device* needs a virtual camera (e.g. OBS) — out of scope.

---

## 4. Notifications Bridge (Phase 4)

Two options — implement A first, B only if A is insufficient.

**A. adb polling (no Android code)**
- Every N seconds run `adb shell dumpsys notification --noredact`, parse posted notifications (package, title, text). Format varies by Android version — write the parser against real captured output saved as test fixtures.
- Post with `UNUserNotificationCenter` (request authorization on first run). Dedupe by notification key.
- Clicking a Mac notification → open that app in a virtual-display window (§3.1).
- Cost: battery/CPU from polling; no real-time; no actions/replies.

**B. Companion Android app (real-time)**
- Small Kotlin app with a `NotificationListenerService` that streams JSON over a local socket.
- Mac side uses `adb reverse tcp:<port> tcp:<port>` (works over USB and adb-wifi) and a listener in `NotificationBridge`.
- Enables dismiss/reply actions. Requires user to grant notification access on the tablet. Separate repo/subfolder; must be reviewed before install (project security rule).

---

## 5. Phased Delivery

| Phase | Scope | Done when |
| :--- | :--- | :--- |
| 1 | Refactor into `Sources/` modules, menu-bar agent, presets, Quick Mode | App builds; menu shows device status; "Start Mirroring" works with today's flags; all files ≤ 300 lines |
| 2 | 120 FPS preset, h265→h264 fallback, display Hz check, FPS readout | Acceptance in §2 met on real hardware |
| 3 | Virtual-display app windows, app picker, screen-off mode, audio toggle, keyboard/mouse modes, wireless | Can open 2 apps in separate Mac windows while tablet screen is off |
| 4 | Notifications (option A) | Tablet notification appears on Mac within poll interval; click opens app |
| 5 | Launch at login, auto-start on plug-in, screenshot/record | Toggles persist across restarts |

---

## 6. Testing

- **Unit (pure Swift, no device):** `ScrcpyArgs` (preset → exact arg array), `AppLauncher` parser, `DeviceManager` parser for `adb devices` / `track-devices` output, notification parser — use captured real outputs as fixtures. Consider a SwiftPM test target or a small `swiftc` test runner script.
- **Manual (device):** checklist per phase — USB connect/disconnect, unauthorized state, 120 FPS measurement, two virtual-display windows, wireless reconnect, h265 fallback (force by choosing an unsupported encoder).
- Never claim a feature works without observing it on the actual tablet.

---

## 7. Constraints & Notes for the Implementer

- Do **not** invent scrcpy flags — check `scrcpy --help` (installed 5.2). Flags used above were verified present.
- Keep code files ≤ 300 lines; check `$FORMAT_CODE` for formatting style.
- No new heavy dependencies (no Electron, no SwiftUI-only requirement — AppKit is fine; SwiftUI for a settings window is acceptable).
- Restore any tablet setting you change (refresh rate, stay-awake) when the session ends.
- Log any newly installed tool (e.g. companion APK) in `~/Developer-Knowledge/Setup/INSTALLED-LOG.md`.
- After source changes, run `graphify update .`.

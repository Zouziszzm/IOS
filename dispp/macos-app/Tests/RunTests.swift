import Foundation

@main
struct RunTests {
    private static var passed = 0
    private static var failed = 0

    private static func expect(_ condition: Bool, _ message: String, line: Int = #line) {
        if condition {
            passed += 1
        } else {
            failed += 1
            print("FAIL [line \(line)]: \(message)")
        }
    }

    private static func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, line: Int = #line) {
        if actual == expected {
            passed += 1
        } else {
            failed += 1
            print("FAIL [line \(line)]: \(message) — expected \(expected), got \(actual)")
        }
    }

    private static func makeSettings(suite: String) -> DisppSettings {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return DisppSettings(defaults: defaults)
    }

    static func main() {
        // MARK: - ScrcpyArgs.build
        do {
            let s = makeSettings(suite: "com.dispp.tests.args.default")
            let args = ScrcpyArgs.build(options: ScrcpySessionOptions(preset: .balanced60, settings: s))
            expect(args.contains("--video-bit-rate") && args.contains("16M"), "balanced60 bitrate")
            expect(args.contains("--max-fps") && args.contains("60"), "balanced60 fps")
            expect(args.contains("--video-codec=h264"), "balanced60 codec")
            expect(args.contains("--no-window-aspect-ratio-lock"), "aspect ratio unlocked")
            expect(args.contains("--render-fit=letterbox"), "letterbox render fit")
            expect(args.contains("--shortcut-mod=lsuper,lalt"), "shortcut mod")
            expect(args.contains("--window-title") && args.contains("Dispp"), "default title")
            expect(args.contains("--turn-screen-off"), "default turn screen off")
            expect(args.contains("--stay-awake"), "default stay awake")
            expect(args.contains("--no-audio"), "audio disabled by default")
            expect(args.contains("--keyboard=sdk"), "default keyboard sdk")
            expect(args.contains("--mouse=sdk"), "default mouse sdk")
            expect(!args.contains("--no-clipboard-autosync"), "clipboard autosync on by default")
            expect(!args.contains("--power-off-on-close"), "power off on close off by default")
        }

        do {
            let s = makeSettings(suite: "com.dispp.tests.args.custom")
            s.audioEnabled = true
            s.audioDup = true
            s.clipboardAutosync = false
            s.alwaysOnTop = true
            s.borderless = true
            s.showFps = true
            s.powerOffOnClose = true
            s.keyboardMode = .uhid
            s.mouseMode = .disabled
            let args = ScrcpyArgs.build(options: ScrcpySessionOptions(
                preset: .performance120,
                settings: s,
                serial: "ABC123",
                useTcpip: "192.168.1.10:5555",
                codecOverride: "h264",
                virtualDisplaySize: "1280x800/240",
                startAppPackage: "com.example.notes",
                windowTitle: "Notes",
                recordPath: "/tmp/out.mp4"
            ))
            expect(args.contains("--video-codec=h264"), "codecOverride honored")
            expect(args.contains("--max-size=1920"), "performance120 max-size")
            expect(args.contains("--max-fps") && args.contains("120"), "performance120 fps")
            expect(args.contains("--audio-source=playback"), "audio playback")
            expect(args.contains("--audio-dup"), "audio dup")
            expect(!args.contains("--no-audio"), "no --no-audio when enabled")
            expect(args.contains("--no-clipboard-autosync"), "clipboard off flag")
            expect(args.contains("--always-on-top"), "always on top")
            expect(args.contains("--window-borderless"), "borderless")
            expect(args.contains("--print-fps"), "print fps")
            expect(args.contains("--power-off-on-close"), "power off on close")
            expect(args.contains("--keyboard=uhid"), "keyboard uhid")
            expect(args.contains("--mouse=disabled"), "mouse disabled")
            expect(args.contains("--new-display=1280x800/240"), "new display")
            expect(args.contains("--display-ime-policy=local"), "ime policy local")
            expect(args.contains("--flex-display"), "flex display")
            expect(args.contains("--start-app=com.example.notes"), "start app")
            expect(args.contains("--record=/tmp/out.mp4"), "record path")
            expect(args.contains("-s") && args.contains("ABC123"), "serial flag")
            expect(args.contains("--tcpip=192.168.1.10:5555"), "tcpip flag")
            expect(args.contains("Notes"), "custom window title")
        }

        do {
            let s = makeSettings(suite: "com.dispp.tests.args.audio_output")
            s.audioEnabled = true
            s.audioDup = false
            let args = ScrcpyArgs.build(options: ScrcpySessionOptions(preset: .balanced60, settings: s))
            expect(args.contains("--audio-source=output"), "audio output when dup is off")
            expect(!args.contains("--audio-dup"), "no audio-dup when dup is off")
            expect(!args.contains("--no-audio"), "no --no-audio when enabled")
        }

        do {
            let s = makeSettings(suite: "com.dispp.tests.args.smooth90")
            let args = ScrcpyArgs.build(options: ScrcpySessionOptions(preset: .smooth90, settings: s))
            expect(args.contains("--max-fps") && args.contains("90"), "smooth90 fps")
            expect(args.contains("--video-bit-rate") && args.contains("24M"), "smooth90 bitrate")
            expect(args.contains("--video-codec=h265"), "smooth90 h265")
            expect(args.contains("--max-size=1920"), "smooth90 max-size")
        }

        do {
            let s = makeSettings(suite: "com.dispp.tests.args.wireless")
            s.turnScreenOff = false
            let wArgs = ScrcpyArgs.build(options: ScrcpySessionOptions(preset: .wireless, settings: s))
            expect(wArgs.contains("--video-buffer=50"), "wireless video buffer")
            expect(!wArgs.contains("--turn-screen-off"), "wireless does not force screen off")
            let bArgs = ScrcpyArgs.build(options: ScrcpySessionOptions(preset: .batterySaver, settings: s))
            expect(bArgs.contains("--turn-screen-off"), "batterySaver forces screen off")
            expect(bArgs.contains("--max-size=1280"), "batterySaver max-size 1280")
        }

        // MARK: - DeviceManager.parseDevicesOutput
        expectEqual(DeviceManager.parseDevicesOutput(""), .disconnected, "empty output")
        expectEqual(DeviceManager.parseDevicesOutput("List of devices attached\n\n"), .disconnected, "header only")
        expectEqual(
            DeviceManager.parseDevicesOutput("* daemon not running; starting now at tcp:5037\n* daemon started successfully\nList of devices attached\nR52T123456\tdevice\n"),
            .ready(serial: "R52T123456"),
            "ready with daemon lines"
        )
        expectEqual(
            DeviceManager.parseDevicesOutput("List of devices attached\nSERIAL1\tunauthorized\n"),
            .unauthorized,
            "unauthorized device"
        )
        expectEqual(
            DeviceManager.parseDevicesOutput("List of devices attached\nSERIAL1\toffline\n"),
            .disconnected,
            "offline device"
        )
        expectEqual(
            DeviceManager.parseDevicesOutput("List of devices attached\nU1\tunauthorized\nR1\tdevice\n"),
            .ready(serial: "R1"),
            "ready takes precedence over unauthorized"
        )

        // MARK: - AppLauncher.parseListAppsOutput
        do {
            let sample = """
            INFO: scrcpy 3.0 <https://github.com/Genymobile/scrcpy>
            List of apps:
             * YouTube               com.google.android.youtube
             - Calculator            com.android.calculator2
             * Obsidian              md.obsidian
            """
            let apps = AppLauncher.parseListAppsOutput(sample)
            expectEqual(apps.count, 3, "parsed 3 apps")
            expectEqual(apps[0], TabletApp(name: "Calculator", package: "com.android.calculator2"), "sorted first")
            expectEqual(apps[1], TabletApp(name: "Obsidian", package: "md.obsidian"), "sorted second")
            expectEqual(apps[2], TabletApp(name: "YouTube", package: "com.google.android.youtube"), "sorted third")
            expectEqual(AppLauncher.parseListAppsOutput("").count, 0, "empty apps output")
        }

        // MARK: - NotificationBridge.parseNotifications
        do {
            let sample = """
              NotificationRecord(0x12345: pkg=com.Slack user=UserHandle{0} id=1 tag=null key=0|com.Slack|1|null|10001)
                  android.title=String (Alice)
                  android.text=String (Hey, ready for standup?)
              NotificationRecord(0x67890: pkg=com.google.android.gm user=UserHandle{0} id=2 tag=null key=0|com.google.android.gm|2|null|10002)
                  android.title=String (Invoice)
                  android.text=String (Your receipt is attached)
            """
            let notes = NotificationBridge.parseNotifications(sample)
            expectEqual(notes.count, 2, "parsed 2 notifications")
            expectEqual(notes[0].pkg, "com.Slack", "first notification pkg")
            expectEqual(notes[0].title, "Alice", "first notification title")
            expectEqual(notes[0].text, "Hey, ready for standup?", "first notification text")
            expectEqual(notes[1].pkg, "com.google.android.gm", "second notification pkg")
            expectEqual(NotificationBridge.parseNotifications("").count, 0, "empty notifications output")
        }

        print("Tests complete: \(passed) passed, \(failed) failed.")
        if failed > 0 {
            exit(1)
        }
    }
}

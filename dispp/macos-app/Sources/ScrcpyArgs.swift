import Foundation

struct ScrcpySessionOptions {
    var preset: MirrorPreset
    var settings: DisppSettings
    var serial: String? = nil
    var useTcpip: String? = nil
    var codecOverride: String? = nil
    var virtualDisplaySize: String? = nil
    var startAppPackage: String? = nil
    var windowTitle: String = "Dispp"
    var recordPath: String? = nil
}

enum ScrcpyArgs {
    static func build(options: ScrcpySessionOptions) -> [String] {
        let preset = options.preset
        let settings = options.settings
        let codec = options.codecOverride ?? preset.videoCodec

        var args: [String] = [
            "--video-bit-rate", preset.videoBitRate,
            "--max-fps", "\(preset.maxFps)",
            "--video-codec=\(codec)",
            "--no-window-aspect-ratio-lock",
            "--render-fit=letterbox",
            "--shortcut-mod=lsuper,lalt",
            "--window-title", options.windowTitle,
        ]

        if let maxSize = preset.maxSize {
            args.append("--max-size=\(maxSize)")
        }

        if preset.videoBufferMs > 0 {
            args.append("--video-buffer=\(preset.videoBufferMs)")
        }

        if settings.turnScreenOff || preset.turnScreenOff {
            args.append("--turn-screen-off")
        }

        if settings.stayAwake {
            args.append("--stay-awake")
        }

        if settings.powerOffOnClose {
            args.append("--power-off-on-close")
        }

        args.append("--keyboard=\(settings.keyboardMode.rawValue)")
        args.append("--mouse=\(settings.mouseMode.rawValue)")

        if settings.audioEnabled {
            if settings.audioDup {
                args.append("--audio-source=playback")
                args.append("--audio-dup")
            } else {
                args.append("--audio-source=output")
            }
        } else {
            args.append("--no-audio")
        }

        if !settings.clipboardAutosync {
            args.append("--no-clipboard-autosync")
        }

        if settings.alwaysOnTop {
            args.append("--always-on-top")
        }

        if settings.borderless {
            args.append("--window-borderless")
        }

        if settings.showFps {
            args.append("--print-fps")
        }

        if let vd = options.virtualDisplaySize, !vd.isEmpty {
            args.append("--new-display=\(vd)")
            args.append("--display-ime-policy=local")
            args.append("--flex-display")
        }

        if let pkg = options.startAppPackage, !pkg.isEmpty {
            args.append("--start-app=\(pkg)")
        }

        if let rec = options.recordPath, !rec.isEmpty {
            args.append("--record=\(rec)")
        }

        if let serial = options.serial, !serial.isEmpty {
            args.append(contentsOf: ["-s", serial])
        }

        if let ip = options.useTcpip, !ip.isEmpty {
            args.append("--tcpip=\(ip)")
        }

        return args
    }
}

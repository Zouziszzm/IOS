import Foundation

enum MirrorPreset: String, CaseIterable {
    case performance120
    case smooth90
    case balanced60
    case batterySaver
    case wireless

    var displayName: String {
        switch self {
        case .performance120:
            return "Performance (120 fps)"
        case .smooth90:
            return "Smooth (90 fps)"
        case .balanced60:
            return "Balanced (60 fps)"
        case .batterySaver:
            return "Battery Saver (30 fps)"
        case .wireless:
            return "Wireless (60 fps)"
        }
    }

    var maxFps: Int {
        switch self {
        case .performance120:
            return 120
        case .smooth90:
            return 90
        case .balanced60:
            return 60
        case .batterySaver:
            return 30
        case .wireless:
            return 60
        }
    }

    var videoBitRate: String {
        switch self {
        case .performance120:
            return "32M"
        case .smooth90:
            return "24M"
        case .balanced60:
            return "16M"
        case .batterySaver:
            return "8M"
        case .wireless:
            return "8M"
        }
    }

    var maxSize: Int? {
        switch self {
        case .performance120, .smooth90:
            return 1920
        case .balanced60:
            return nil
        case .batterySaver:
            return 1280
        case .wireless:
            return nil
        }
    }

    var videoCodec: String {
        switch self {
        case .performance120, .smooth90:
            return "h265"
        case .balanced60, .batterySaver, .wireless:
            return "h264"
        }
    }

    var videoBufferMs: Int {
        switch self {
        case .wireless:
            return 50
        case .performance120, .smooth90, .balanced60, .batterySaver:
            return 0
        }
    }

    var turnScreenOff: Bool {
        switch self {
        case .batterySaver:
            return true
        case .performance120, .smooth90, .balanced60, .wireless:
            return false
        }
    }
}

enum KeyboardMode: String, CaseIterable {
    case sdk
    case uhid
    case disabled

    var displayName: String {
        switch self {
        case .sdk:
            return "SDK"
        case .uhid:
            return "UHID"
        case .disabled:
            return "Disabled"
        }
    }
}

enum MouseMode: String, CaseIterable {
    case sdk
    case uhid
    case disabled

    var displayName: String {
        switch self {
        case .sdk:
            return "SDK"
        case .uhid:
            return "UHID"
        case .disabled:
            return "Disabled"
        }
    }
}

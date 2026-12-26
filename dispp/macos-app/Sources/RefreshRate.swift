import Cocoa

enum RefreshRate {
    static func maxScreenRefreshRate() -> Int {
        let maxAcrossScreens = NSScreen.screens.map(\.maximumFramesPerSecond).max()
        return maxAcrossScreens ?? NSScreen.main?.maximumFramesPerSecond ?? 60
    }

    static func isProMotionAvailable() -> Bool {
        maxScreenRefreshRate() >= 120
    }
}

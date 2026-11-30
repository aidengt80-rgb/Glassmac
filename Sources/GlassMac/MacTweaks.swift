import AppKit

/// Safe, fully reversible tweaks to macOS's own Dock and menu bar.
/// Nothing here needs SIP turned off or hacks system files.
enum MacTweaks {
    /// Hides Apple's Dock (it auto-hides with a very long delay) so GlassMac's dock takes its place.
    static func hideRealDock() {
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "true"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        run("/usr/bin/killall", ["Dock"])
    }

    /// Puts Apple's Dock back to normal.
    static func restoreRealDock() {
        run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-delay"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "false"])
        run("/usr/bin/killall", ["Dock"])
    }

    /// Turns macOS's "Automatically hide and show the menu bar" on or off.
    /// macOS asks once for permission. If that fails we open System Settings instead.
    static func setMenuBarAutoHide(_ on: Bool) {
        let script = "tell application \"System Events\" to tell dock preferences to set autohide menu bar to \(on ? "true" : "false")"
        let ok = run("/usr/bin/osascript", ["-e", script])
        if !ok { openMenuBarSettings() }
    }

    static func openMenuBarSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension", // macOS 13+
            "x-apple.systempreferences:com.apple.preference.dock"                    // macOS 11–12
        ]
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let link = major >= 13 ? candidates[0] : candidates[1]
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        } catch {
            return false
        }
    }
}

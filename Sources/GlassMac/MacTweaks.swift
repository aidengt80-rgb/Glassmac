import AppKit

/// Safe, fully reversible tweaks to macOS's own Dock and menu bar.
/// Nothing here needs SIP turned off or hacks system files.
enum MacTweaks {
    /// Hides Apple's Dock (it auto-hides with a very long delay) so GlassMac's dock takes its place.
    static func hideRealDock() {
        UserDefaults.standard.set(true, forKey: "appleDockHidden")
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "true"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        run("/usr/bin/killall", ["Dock"])
    }

    /// Puts Apple's Dock back to normal.
    static func restoreRealDock() {
        UserDefaults.standard.set(false, forKey: "appleDockHidden")
        run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-delay"])
        run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "false"])
        run("/usr/bin/killall", ["Dock"])
    }

    /// If you hid Apple's Dock but something (a macOS update, another app) undid it, hide it again.
    static func reapplyIfNeeded() {
        guard UserDefaults.standard.bool(forKey: "appleDockHidden") else { return }
        let delay = Double(output("/usr/bin/defaults", ["read", "com.apple.dock", "autohide-delay"]) ?? "") ?? 0
        let autohide = output("/usr/bin/defaults", ["read", "com.apple.dock", "autohide"]) ?? "0"
        if delay < 100 || autohide != "1" { hideRealDock() }
    }

    /// Runs a command and returns what it printed (trimmed), or nil if it failed.
    static func output(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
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

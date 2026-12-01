import AppKit
import SwiftUI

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
    /// Writes the same setting System Preferences uses and tells macOS to reload it straight away,
    /// so no permission prompt is needed. System Events is tried as a backup.
    static func setMenuBarAutoHide(_ on: Bool) {
        let value: CFBoolean = on ? kCFBooleanTrue : kCFBooleanFalse
        CFPreferencesSetValue("_HIHideMenuBar" as CFString, value, kCFPreferencesAnyApplication,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        _ = run("/usr/bin/defaults", ["write", "NSGlobalDomain", "_HIHideMenuBar", "-bool", on ? "true" : "false"])
        let name = Notification.Name("AppleInterfaceMenuBarHidingChangedNotification")
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)

        // Backup: the official way, in the background so the app never freezes waiting for it.
        let flag: String = on ? "true" : "false"
        let script = "tell application \"System Events\" to tell dock preferences to set autohide menu bar to " + flag
        DispatchQueue.global(qos: .userInitiated).async {
            _ = run("/usr/bin/osascript", ["-e", script])
        }

        let title: String = on ? "Apple's menu bar is hidden" : "Apple's menu bar is back"
        let subtitle: String = on ? "Push the mouse to the very top to see your app menus" : "It stays on screen again"
        IslandCenter.shared.show(IslandActivity(symbol: "menubar.rectangle", title: title, subtitle: subtitle,
                                                tint: Color(red: 0.35, green: 0.85, blue: 1.0)))
    }

    /// Hides (or brings back) the files and folders on the desktop, so the wallpaper stays clean.
    /// They're still in the Desktop folder in Finder; nothing is moved or deleted.
    static func setDesktopIconsHidden(_ hidden: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = run("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", hidden ? "false" : "true"])
            _ = run("/usr/bin/killall", ["Finder"])
        }
        UserDefaults.standard.set(hidden, forKey: "desktopIconsHidden")
        let title: String = hidden ? "Desktop tidied" : "Desktop icons are back"
        let subtitle: String = hidden ? "Your files are safe in Finder → Desktop" : "Files show on the desktop again"
        IslandCenter.shared.show(IslandActivity(symbol: "photo", title: title, subtitle: subtitle,
                                                tint: Color(red: 0.35, green: 0.85, blue: 1.0)))
    }

    static var desktopIconsHidden: Bool {
        let out: String = output("/usr/bin/defaults", ["read", "com.apple.finder", "CreateDesktop"]) ?? "1"
        return out == "0" || out.lowercased() == "false"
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

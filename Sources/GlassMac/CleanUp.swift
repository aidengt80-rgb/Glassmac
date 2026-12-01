import SwiftUI
import AppKit

/// One click to clear the desk: quits (or hides) every app except Claude and the apps you keep.
enum CleanUp {
    /// Claude's desktop app. Always kept, whatever else you pick.
    static let claudeID = "com.anthropic.claudefordesktop"

    static func isKept(_ app: NSRunningApplication) -> Bool {
        let id: String = app.bundleIdentifier ?? ""
        let name: String = app.localizedName ?? ""
        if id == claudeID || name == "Claude" { return true }
        if id == "com.apple.finder" { return true }   // Finder can't be quit; its windows are closed below
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return true }
        return Prefs.shared.cleanUpKeep.contains(id)
    }

    /// Apps that are open right now and could be kept (for the picker in Settings).
    static func runningApps() -> [NSRunningApplication] {
        var list: [NSRunningApplication] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { continue }
            if app.bundleIdentifier == nil { continue }
            list.append(app)
        }
        return list
    }

    static func run() {
        let prefs = Prefs.shared
        var count = 0
        for app in runningApps() where !isKept(app) {
            if prefs.cleanUpMode == "hide" {
                if app.hide() { count += 1 }
            } else {
                // A normal quit: apps still ask about unsaved work.
                if app.terminate() { count += 1 }
            }
        }
        if prefs.cleanUpFinder {
            DispatchQueue.global(qos: .userInitiated).async {
                MacTweaks.run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to close every window"])
            }
        }
        let verb: String = prefs.cleanUpMode == "hide" ? "Hid" : "Closed"
        let noun: String = count == 1 ? "app" : "apps"
        let subtitle: String = count == 0 ? "Nothing else was open" : "\(verb) \(count) \(noun)"
        IslandCenter.shared.show(IslandActivity(symbol: "wind", title: "All cleaned up", subtitle: subtitle,
                                                tint: Color(red: 0.45, green: 0.85, blue: 1.0), kind: "cleanUp"))
    }
}

/// The glass "Clean Up" button that sits on the desktop. Drag it anywhere.
struct CleanUpButtonView: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var hovering = false
    @State private var pressed = false
    @State private var spin = false

    static let windowSize = CGSize(width: 170, height: 84)

    var body: some View {
        let scale: CGFloat = pressed ? 0.9 : (hovering ? 1.05 : 1)
        let shadow: CGFloat = hovering ? 14 : 8
        return HStack(spacing: 6) {
            grip
            button
        }
        .padding(.leading, 8)
        .padding(.trailing, 18)
        .frame(height: 42)
        .foregroundColor(.primary)
        .liquidGlass(radius: 21, shadow: shadow)
        .scaleEffect(scale)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hovering)
        .animation(.spring(response: 0.2, dampingFraction: 0.5), value: pressed)
        .onHover { hovering = $0 }
        .frame(width: CleanUpButtonView.windowSize.width, height: CleanUpButtonView.windowSize.height)
    }

    /// Drag the dots to move the button.
    private var grip: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 10, weight: .bold))
            .rotationEffect(.degrees(90))
            .opacity(hovering ? 0.6 : 0.25)
            .frame(width: 12, height: 30)
            .overlay(WindowDragArea())
            .help("Drag to move")
    }

    private var button: some View {
        HStack(spacing: 8) {
            Image(systemName: "wind")
                .font(.system(size: 15, weight: .semibold))
                .rotationEffect(.degrees(spin ? 360 : 0))
            Text("Clean Up").font(.system(size: 14, weight: .semibold))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            pressed = true
            withAnimation(.easeInOut(duration: 0.6)) { spin.toggle() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { pressed = false }
            CleanUp.run()
        }
        .help("Close every app except Claude and the ones you keep (Settings → Island & Tools). Shortcut ⌃⌥K")
    }
}

/// Settings: pick which apps survive a clean up.
struct CleanUpSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var running: [NSRunningApplication] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Show the Clean Up button on the desktop", isOn: $prefs.showCleanUpButton)
            Picker("When I click it", selection: $prefs.cleanUpMode) {
                Text("Quit apps").tag("quit")
                Text("Just hide them").tag("hide")
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(width: 330)
            Toggle("Also close Finder windows", isOn: $prefs.cleanUpFinder)
            Text("Always kept").font(.system(size: 12, weight: .semibold))
            keptRow(name: "Claude", id: nil)
            ForEach(prefs.cleanUpKeep, id: \.self) { id in
                keptRow(name: CleanUpSettings.name(for: id), id: id)
            }
            MenuButton("Keep another app…") {
                ForEach(running, id: \.processIdentifier) { app in
                    Button(app.localizedName ?? (app.bundleIdentifier ?? "App")) {
                        if let id = app.bundleIdentifier, !prefs.cleanUpKeep.contains(id) { prefs.cleanUpKeep.append(id) }
                    }
                }
            }
            .menuButtonStyle(BorderlessButtonMenuButtonStyle())
            .frame(width: 180)
            .onAppear { running = CleanUp.runningApps() }
            Hint("Apps still ask before closing if you have unsaved work. Shortcut: ⌃⌥K.")
        }
    }

    private func keptRow(name: String, id: String?) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
            Text(name).font(.system(size: 12))
            Spacer()
            if let id = id {
                Button("Remove") { prefs.cleanUpKeep.removeAll { $0 == id } }
                    .buttonStyle(PlainButtonStyle())
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
    }

    static func name(for id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

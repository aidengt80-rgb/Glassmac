import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            LookTab().tabItem { Text("Look") }
            TopBarTab().tabItem { Text("Top Bar") }
            DockTab().tabItem { Text("Dock") }
            WidgetsTab().tabItem { Text("Widgets") }
            HelpTab().tabItem { Text("Help") }
        }
        .padding(16)
        .frame(width: 520, height: 540)
    }
}

/// Small section header used in every tab.
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13, weight: .bold)).padding(.top, 6)
    }
}

// MARK: - Look

struct LookTab: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Glass colour")
            HStack(spacing: 12) {
                ForEach(GlassTint.allCases) { tint in
                    VStack(spacing: 4) {
                        Circle()
                            .fill(LinearGradient(gradient: Gradient(colors: tint == .clear ? [Color.white, Color.gray.opacity(0.4)] : tint.colors),
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(Color.primary.opacity(prefs.tint == tint.rawValue ? 0.9 : 0.15),
                                                     lineWidth: prefs.tint == tint.rawValue ? 3 : 1))
                            .onTapGesture { prefs.tint = tint.rawValue }
                        Text(tint.name).font(.system(size: 10))
                    }
                }
            }

            SectionTitle(text: "Clarity (frosted ↔ crystal clear)")
            Slider(value: $prefs.glassClarity, in: 0...1)

            SectionTitle(text: "Colour strength")
            Slider(value: $prefs.glassStrength, in: 0...1)

            SectionTitle(text: "Corner roundness")
            Slider(value: $prefs.cornerRadius, in: 6...36)

            SectionTitle(text: "Light or dark glass")
            Picker("", selection: $prefs.appearanceMode) {
                Text("Match my Mac").tag("auto")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(SegmentedPickerStyle())
            .labelsHidden()

            Spacer()
        }
    }
}

// MARK: - Top bar

struct TopBarTab: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Show the glass top bar", isOn: $prefs.showTopBar)
            Toggle("Auto-hide: tuck it away until the mouse touches the top of the screen", isOn: $prefs.autoHideTopBar)

            SectionTitle(text: "Style")
            Picker("", selection: $prefs.topBarStyle) {
                Text("Floating island").tag("island")
                Text("Full width (replaces menu bar)").tag("full")
            }
            .pickerStyle(RadioGroupPickerStyle())
            .labelsHidden()

            if prefs.topBarStyle == "full" {
                Text("For the full-width bar to show, macOS needs to auto-hide its own menu bar. Your app menus (File, Edit…) still appear when you move the mouse to the very top of the screen.")
                    .font(.system(size: 11)).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Auto-hide Mac's menu bar") { MacTweaks.setMenuBarAutoHide(true) }
                    Button("Show it again") { MacTweaks.setMenuBarAutoHide(false) }
                }
            }

            SectionTitle(text: "What to show")
            Toggle("CPU usage", isOn: $prefs.showCPU)
            Toggle("Battery", isOn: $prefs.showBattery)
            Toggle("Date", isOn: $prefs.showDate)
            Toggle("24-hour clock", isOn: $prefs.use24Hour)
            Spacer()
        }
    }
}

// MARK: - Dock

struct DockTab: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Show the glass dock", isOn: $prefs.showDock)
            Toggle("Auto-hide: tuck it away until the mouse touches the bottom of the screen", isOn: $prefs.autoHideDock)
            HStack {
                Button("Hide Mac's own Dock") { MacTweaks.hideRealDock() }
                Button("Bring Mac's Dock back") { MacTweaks.restoreRealDock() }
            }
            Text("Tip: right-click any icon in the glass dock to keep it, remove it, or quit the app.")
                .font(.system(size: 11)).foregroundColor(.secondary)

            SectionTitle(text: "Icon size")
            Slider(value: $prefs.dockIconSize, in: 32...80)
            Toggle("Magnify icons when the mouse is over them", isOn: $prefs.dockMagnify)
            Toggle("Show apps that are open but not pinned", isOn: $prefs.showRunningApps)

            SectionTitle(text: "Pinned apps")
            List {
                ForEach(prefs.pinnedApps, id: \.self) { id in
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().frame(width: 20, height: 20)
                            Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
                        } else {
                            Text(id).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(action: { prefs.pinnedApps.removeAll { $0 == id } }) {
                            Image(systemName: "minus.circle.fill").foregroundColor(.red)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
            .frame(minHeight: 120)
            HStack {
                Button("Add App…") { addApps() }
                Button("Reset to default") { prefs.pinnedApps = Prefs.defaultPinned }
            }
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedFileTypes = ["app"]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Add to Dock"
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let id = Bundle(url: url)?.bundleIdentifier, !prefs.pinnedApps.contains(id) {
                    prefs.pinnedApps.append(id)
                }
            }
        }
    }
}

// MARK: - Widgets

struct WidgetsTab: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Widgets sit on your desktop, behind your windows. Drag them anywhere by their glass.")
                .font(.system(size: 11)).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(WidgetKind.allCases) { kind in
                Toggle(isOn: Binding(get: { prefs.isWidgetOn(kind) },
                                     set: { prefs.setWidget(kind, on: $0) })) {
                    HStack {
                        Image(systemName: kind.symbol).frame(width: 20)
                        Text(kind.title)
                    }
                }
            }
            Button("Put widgets back in their starting spots") {
                NotificationCenter.default.post(name: .glassMacResetWidgets, object: nil)
            }
            .padding(.top, 8)
            Spacer()
        }
    }
}

extension Notification.Name {
    static let glassMacResetWidgets = Notification.Name("GlassMacResetWidgets")
}

// MARK: - Help

struct HelpTab: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Welcome to GlassMac ✨")
            Text("GlassMac adds a glass top bar, a glass dock and desktop widgets on top of macOS. It never changes system files, so it is safe to use and easy to undo.")
                .fixedSize(horizontal: false, vertical: true)
            SectionTitle(text: "Getting the full look")
            Text("1. Dock tab → “Hide Mac's own Dock”.\n2. Top Bar tab → choose “Full width”, then “Auto-hide Mac's menu bar”.\n3. Look tab → pick a colour.")
                .fixedSize(horizontal: false, vertical: true)
            SectionTitle(text: "Find these settings again")
            Text("Click the ✨ sparkles icon in your menu bar, or the sparkles at the left of the glass top bar.")
                .fixedSize(horizontal: false, vertical: true)
            SectionTitle(text: "Bars in the way?")
            Text("The top bar and dock auto-hide: push the mouse to the top or bottom edge to bring them back. Turn this on or off, or hide a bar completely, from the ✨ menu.")
                .fixedSize(horizontal: false, vertical: true)
            SectionTitle(text: "Undo everything")
            Text("Menu bar ✨ → “Quit and restore Mac's Dock & menu bar”.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}

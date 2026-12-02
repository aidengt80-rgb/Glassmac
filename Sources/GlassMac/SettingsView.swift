import SwiftUI
import AppKit

// MARK: - Window layout: glass sidebar + page

enum SettingsPage: String, CaseIterable, Identifiable {
    case mood, themes, look, topBar, dock, widgets, windows, media, tools, extras, help, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .mood: return "Mood"
        case .themes: return "Themes"
        case .look: return "Glass"
        case .topBar: return "Top Bar"
        case .dock: return "Dock"
        case .widgets: return "Widgets"
        case .windows: return "Windows"
        case .media: return "Music & Siri"
        case .tools: return "Island & Tools"
        case .extras: return "Shortcuts & Startup"
        case .help: return "Help"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .mood: return "sparkles"
        case .themes: return "paintpalette"
        case .look: return "drop"
        case .topBar: return "menubar.rectangle"
        case .dock: return "dock.rectangle"
        case .widgets: return "square.grid.2x2"
        case .windows: return "macwindow.on.rectangle"
        case .media: return "music.note"
        case .tools: return "wand.and.stars"
        case .extras: return "keyboard"
        case .help: return "questionmark.circle"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var prefs = Prefs.shared
    var onShowWelcome: () -> Void = {}
    @State private var page: SettingsPage = .mood

    static let size = NSSize(width: 760, height: 560)

    var body: some View {
        ZStack {
            VisualEffect(material: .sidebar)
            LinearGradient(gradient: Gradient(colors: [prefs.tintColors[0].opacity(0.18), Color.clear, prefs.tintColors[1].opacity(0.12)]),
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            HStack(spacing: 0) {
                sidebar
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(page.title)
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .padding(.bottom, 2)
                        pageContent
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 34)
                    .padding(.bottom, 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: SettingsView.size.width, height: SettingsView.size.height)
        .onReceive(NotificationCenter.default.publisher(for: .glassMacOpenPage)) { note in
            if let raw = note.object as? String, let p = SettingsPage(rawValue: raw) { page = p }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 18, weight: .bold))
                    .foregroundColor(prefs.glassTint == .clear ? .accentColor : prefs.tintAccent)
                Text("GlassMac").font(.system(size: 17, weight: .bold, design: .rounded))
            }
            .padding(.leading, 10)
            .padding(.top, 38)
            .padding(.bottom, 14)

            ForEach(SettingsPage.allCases) { p in
                Button(action: { withAnimation(.easeInOut(duration: 0.15)) { page = p } }) {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol).frame(width: 20)
                        Text(p.title)
                        Spacer()
                    }
                    .font(.system(size: 13, weight: page == p ? .semibold : .regular))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        Group {
                            if page == p {
                                GlassBackground(radius: 10)
                            }
                        }
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
            Spacer()
            Button(action: { NSApp.keyWindow?.close() }) {
                HStack(spacing: 6) {
                    Image(systemName: "xmark.circle.fill")
                    Text("Close Settings")
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GlassBackground(radius: 10))
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.bottom, 6)
            Text("Version \(AppInfo.version)")
                .font(.system(size: 10)).opacity(0.5)
                .padding(.leading, 10)
        }
        .padding(12)
        .frame(width: 210)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.04))
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .mood: MoodPage()
        case .themes: ThemesPage()
        case .look: LookPage()
        case .topBar: TopBarPage()
        case .dock: DockPage()
        case .widgets: WidgetsPage()
        case .windows: WindowsPage()
        case .media: MediaPage()
        case .tools: ToolsPage()
        case .extras: ExtrasPage(onShowWelcome: onShowWelcome)
        case .help: HelpPage()
        case .about: AboutPage()
        }
    }
}

// MARK: - Building blocks

/// A rounded glass group that holds related settings.
struct SettingsCard<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = title {
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.55)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassBackground(radius: 16))
    }
}

struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct LabeledSlider: View {
    let label: String
    let left: String
    let right: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13, weight: .medium))
            HStack {
                Text(left).font(.system(size: 10)).opacity(0.6)
                Slider(value: $value, in: range)
                Text(right).font(.system(size: 10)).opacity(0.6)
            }
        }
    }
}

// MARK: - Themes

struct ThemesPage: View {
    @ObservedObject var prefs = Prefs.shared
    private let columns = Array(repeating: GridItem(.fixed(108), spacing: 12), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Hint("Pick a look. Each theme sets the colour, clarity, roundness and light or dark glass in one click. Fine-tune it under Glass.")
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                ForEach(ThemePreset.all) { preset in
                    ThemePreviewCard(preset: preset, selected: preset.isActive(prefs))
                        .onTapGesture {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { preset.apply(to: prefs) }
                        }
                }
            }
            SettingsCard("Match my wallpaper") {
                Hint("The Wallpaper theme tints the glass with colours from your desktop picture. Changed your wallpaper? Refresh it here.")
                Button("Refresh colours from wallpaper") {
                    WallpaperColors.refresh(prefs)
                    prefs.tint = GlassTint.wallpaper.rawValue
                }
            }
        }
    }
}

// MARK: - Glass

struct LookPage: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard("Colour") {
                MoodGlassNote()
                HStack(spacing: 10) {
                    ForEach(GlassTint.allCases) { tint in
                        VStack(spacing: 4) {
                            Circle()
                                .fill(LinearGradient(gradient: Gradient(colors: tint == .clear ? [Color.white, Color.gray.opacity(0.4)] : prefs.tintColorsFor(tint)),
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().strokeBorder(GlassBackground.rimGradient, lineWidth: 1))
                                .overlay(Circle().stroke(Color.primary.opacity(prefs.tint == tint.rawValue ? 0.9 : 0),
                                                         lineWidth: 2.5).padding(-4))
                                .modifier(GlassPress())
                                .onTapGesture {
                                    if tint == .wallpaper { WallpaperColors.refresh(prefs) }
                                    prefs.tint = tint.rawValue
                                }
                            Text(tint.name).font(.system(size: 9))
                        }
                    }
                }
            }
            SettingsCard("Glass") {
                LabeledSlider(label: "Clarity", left: "Frosted", right: "Crystal", value: $prefs.glassClarity, range: 0...1)
                LabeledSlider(label: "Colour strength", left: "None", right: "Bold", value: $prefs.glassStrength, range: 0...1)
                LabeledSlider(label: "Corner roundness", left: "Square", right: "Round", value: $prefs.cornerRadius, range: 6...36)
            }
            SettingsCard("Light or dark") {
                Picker("", selection: $prefs.appearanceMode) {
                    Text("Match my Mac").tag("auto")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(SegmentedPickerStyle())
                .labelsHidden()
            }
        }
    }
}

// MARK: - Top bar

struct TopBarPage: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                Toggle("Show the glass top bar", isOn: $prefs.showTopBar)
                Toggle("Auto-hide until the mouse touches the top edge", isOn: $prefs.autoHideTopBar)
            }
            SettingsCard("Style") {
                Picker("", selection: $prefs.topBarStyle) {
                    Text("Floating island (under the menu bar)").tag("island")
                    Text("Full width (takes the menu bar's place)").tag("full")
                }
                .pickerStyle(RadioGroupPickerStyle())
                .labelsHidden()
            }
            SettingsCard("Clean wallpaper") {
                DesktopIconsToggle()
            }
            SettingsCard("Apple's menu bar") {
                Hint("Hide Apple's grey menu bar so only the glass one shows. It stays gone, even when the mouse touches the top of the screen and after restarts, until you press Show it again. To reach an app's menus (File, Edit…) while it's hidden, press ⌃F2.")
                HStack {
                    Button("Hide Apple's menu bar") { MacTweaks.setMenuBarAutoHide(true) }
                    Button("Show it again") { MacTweaks.setMenuBarAutoHide(false) }
                }
            }
            SettingsCard("What to show") {
                Toggle("CPU usage", isOn: $prefs.showCPU)
                Toggle("Battery", isOn: $prefs.showBattery)
                Toggle("Date", isOn: $prefs.showDate)
                Toggle("24-hour clock", isOn: $prefs.use24Hour)
                Hint("Tip: click the time in the top bar to open a glass calendar.")
            }
        }
    }
}

// MARK: - Dock

struct DockPage: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                Toggle("Show the glass dock", isOn: $prefs.showDock)
                Toggle("Auto-hide until the mouse touches the bottom edge", isOn: $prefs.autoHideDock)
                Toggle("Show a little glass handle where the hidden dock is", isOn: $prefs.showDockHandle)
                    .disabled(!prefs.autoHideDock)
                Toggle("Show apps that are open but not pinned", isOn: $prefs.showRunningApps)
                Toggle("Show Downloads and Trash", isOn: $prefs.showDockFolders)
            }
            SettingsCard("Apple's Dock") {
                HStack {
                    Button("Hide Apple's Dock") { MacTweaks.hideRealDock() }
                    Button("Bring it back") { MacTweaks.restoreRealDock() }
                }
            }
            SettingsCard("Size") {
                LabeledSlider(label: "Icon size", left: "Small", right: "Large", value: $prefs.dockIconSize, range: 32...80)
                Toggle("Magnify icons under the mouse", isOn: $prefs.dockMagnify)
            }
            SettingsCard("Pinned apps") {
                Hint("Right-click any icon in the glass dock to keep it, remove it or quit it. Use the arrows to reorder.")
                VStack(spacing: 6) {
                    ForEach(prefs.pinnedApps, id: \.self) { id in
                        PinnedAppRow(id: id)
                    }
                }
                HStack {
                    Button("Add App…") { addApps() }
                    Button("Reset to default") { prefs.pinnedApps = Prefs.defaultPinned }
                }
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

struct PinnedAppRow: View {
    @ObservedObject var prefs = Prefs.shared
    let id: String

    var body: some View {
        HStack {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 22, height: 22)
                Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
            } else {
                Text(id).foregroundColor(.secondary)
            }
            Spacer()
            Button(action: { move(by: -1) }) { Image(systemName: "chevron.up") }
                .buttonStyle(PlainButtonStyle())
            Button(action: { move(by: 1) }) { Image(systemName: "chevron.down") }
                .buttonStyle(PlainButtonStyle())
            Button(action: { prefs.pinnedApps.removeAll { $0 == id } }) {
                Image(systemName: "minus.circle.fill").foregroundColor(.red)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private func move(by offset: Int) {
        guard let i = prefs.pinnedApps.firstIndex(of: id) else { return }
        let j = i + offset
        guard j >= 0, j < prefs.pinnedApps.count else { return }
        prefs.pinnedApps.swapAt(i, j)
    }
}

// MARK: - Widgets

struct WidgetsPage: View {
    @ObservedObject var prefs = Prefs.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Hint("Widgets sit on your desktop behind your windows. Drag them anywhere by their glass.")
            SettingsCard("Presets: one click, a whole new desk") {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(WidgetPreset.all) { preset in
                        PresetTile(preset: preset)
                    }
                }
            }
            SettingsCard("Look") {
                Picker("Size", selection: $prefs.widgetSize) {
                    Text("Small").tag("small")
                    Text("Normal").tag("regular")
                    Text("Big").tag("large")
                }
                .pickerStyle(SegmentedPickerStyle())
                .frame(width: 330)
                Picker("Style", selection: $prefs.widgetStyle) {
                    Text("Glass").tag("glass")
                    Text("Tinted").tag("tinted")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(SegmentedPickerStyle())
                .frame(width: 330)
                WidgetGridSettings()
            }
            SettingsCard("All widgets") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(WidgetKind.allCases) { kind in
                        WidgetToggleTile(kind: kind)
                    }
                }
            }
            WidgetOptions()
            Button("Put widgets back in their starting spots") {
                NotificationCenter.default.post(name: .glassMacResetWidgets, object: nil)
            }
        }
    }
}

struct PresetTile: View {
    let preset: WidgetPreset

    var body: some View {
        HStack(spacing: 10) {
            Text(preset.emoji).font(.system(size: 22))
            VStack(alignment: .leading, spacing: 1) {
                Text(preset.name).font(.system(size: 13, weight: .semibold))
                Text(preset.blurb).font(.system(size: 10)).opacity(0.65).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(GlassBackground(radius: 14))
        .contentShape(Rectangle())
        .modifier(GlassPress())
        .onTapGesture { preset.apply() }
    }
}

/// Settings for the widgets that need a little information.
struct WidgetOptions: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard("Weather") {
                HStack {
                    Text("Your city").font(.system(size: 13))
                    TextField("e.g. London", text: $prefs.weatherCity)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .frame(width: 220)
                }
                Toggle("Use Celsius", isOn: $prefs.useCelsius)
                Toggle("Show the weather in the top bar", isOn: $prefs.showTopBarWeather)
                Hint("Free weather from Open-Meteo. Only the city name is sent, nothing else.")
            }
            SettingsCard("News") {
                Picker("Headlines from", selection: $prefs.newsSource) {
                    Text("BBC News").tag("bbc")
                    Text("BBC Technology").tag("bbctech")
                    Text("NPR").tag("npr")
                    Text("The Verge").tag("verge")
                    Text("Hacker News").tag("hn")
                    Text("9to5Mac").tag("9to5mac")
                }
                .frame(width: 300)
                Hint("Free public news feeds. Click a headline to read it in your browser.")
            }
            SettingsCard("Countdown") {
                HStack {
                    Text("Counting down to").font(.system(size: 13))
                    TextField("e.g. Exams", text: $prefs.countdownTitle)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .frame(width: 180)
                }
                DatePicker("Date", selection: countdownBinding, displayedComponents: .date)
                    .frame(width: 260)
            }
            SettingsCard("Focus timer") {
                Stepper("Focus for \(prefs.focusMinutes) minutes", value: $prefs.focusMinutes, in: 5...90, step: 5)
                Stepper("Break for \(prefs.focusBreakMinutes) minutes", value: $prefs.focusBreakMinutes, in: 1...30)
            }
            SettingsCard("World clock") {
                ForEach(prefs.worldClocks, id: \.self) { id in
                    HStack {
                        Text(WorldClockRow.city(id)).font(.system(size: 12))
                        Spacer()
                        Button("Remove") { prefs.worldClocks.removeAll { $0 == id } }
                            .buttonStyle(PlainButtonStyle())
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                MenuButton("Add a city…") {
                    ForEach(WorldClockRow.common, id: \.self) { id in
                        Button(WorldClockRow.city(id)) {
                            if !prefs.worldClocks.contains(id) { prefs.worldClocks.append(id) }
                        }
                    }
                }
                .menuButtonStyle(BorderlessButtonMenuButtonStyle())
                .frame(width: 140)
            }
            SettingsCard("Vinyl widget") {
                Toggle("Show play controls (turn off for a purely decorative record)", isOn: $prefs.vinylWidgetControls)
                Hint("Tip: the record button on the Vinyl and Now Playing widgets starts Vinyl Mode.")
            }
            SettingsCard("Audio mixer") {
                Hint("Controls your Mac's volume, mute, microphone level, and which speakers and mic to use, plus the volume of Music or Spotify. macOS doesn't let apps change other apps' volume one by one without installing a sound driver, so that part isn't included.")
            }
        }
    }

    private var countdownBinding: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: prefs.countdownDate) },
                set: { prefs.countdownDate = $0.timeIntervalSince1970 })
    }
}

struct WidgetToggleTile: View {
    @ObservedObject var prefs = Prefs.shared
    let kind: WidgetKind

    var body: some View {
        let on = prefs.isWidgetOn(kind)
        return HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 28)
            Text(kind.title).font(.system(size: 13, weight: .medium))
            Spacer()
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundColor(on ? .accentColor : .secondary)
        }
        .padding(12)
        .background(GlassBackground(radius: 14))
        .opacity(on ? 1 : 0.75)
        .contentShape(Rectangle())
        .modifier(GlassPress())
        .onTapGesture { prefs.setWidget(kind, on: !on) }
    }
}

extension Notification.Name {
    static let glassMacResetWidgets = Notification.Name("GlassMacResetWidgets")
    static let glassMacOpenPage = Notification.Name("GlassMacOpenPage")
}

// MARK: - Shortcuts & startup

struct ExtrasPage: View {
    var onShowWelcome: () -> Void
    @State private var loginOn = LoginItem.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard("Keyboard shortcut") {
                HStack {
                    Text("Hide or show everything")
                    Spacer()
                    Text("⌥ ⌘ G")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(GlassBackground(radius: 8))
                }
                Hint("Works in any app. Handy for full-screen videos or screen sharing.")
            }
            SettingsCard("Startup") {
                if LoginItem.isSupported {
                    Toggle("Start GlassMac when I log in", isOn: Binding(
                        get: { loginOn },
                        set: { LoginItem.set($0); loginOn = LoginItem.isEnabled }))
                } else {
                    Hint("To start GlassMac automatically: System Preferences → Users & Groups → Login Items → + → GlassMac.")
                }
            }
            UpdatesCard()
            SettingsCard("Welcome screen") {
                Button("Show the welcome screen again") { onShowWelcome() }
            }
        }
    }
}

// MARK: - About

struct AboutPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles").font(.system(size: 34, weight: .semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GlassMac \(AppInfo.version)").font(.system(size: 18, weight: .bold, design: .rounded))
                        Text("Liquid Glass for every Mac").opacity(0.7)
                    }
                }
            }
            SettingsCard("Good to know") {
                Hint("• Push the mouse to the bottom edge for the dock, and to the top edge for the top bar and Apple's menus.\n• Click the time in the top bar for a calendar.\n• Move the mouse into the bottom-left corner to see the version.\n• ⌥⌘G hides or shows everything.\n• Click the ✨ in the menu bar for quick switches.")
            }
            SettingsCard("Undo everything") {
                Hint("GlassMac never changes system files. To put your Mac back how it was, choose ✨ → “Quit and restore Mac's Dock & menu bar”.")
            }
        }
    }
}

struct UpdatesCard: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var updater = Updater.shared

    var body: some View {
        SettingsCard("Updates") {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(updater.statusText).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Update automatically (checks every few hours)", isOn: $prefs.autoUpdate)
            HStack {
                Button("Check now") { updater.check() }
                    .disabled(updater.state == .checking || updater.state == .installing)
                if updater.isAvailable {
                    Button("Update now") { updater.install() }
                }
            }
            Hint("GlassMac downloads the newest version, rebuilds itself and restarts. Your settings and widgets stay as they are.")
        }
    }

    private var icon: String {
        switch updater.state {
        case .upToDate: return "checkmark.circle.fill"
        case .available: return "arrow.down.circle.fill"
        case .installing, .checking: return "arrow.triangle.2.circlepath"
        case .failed, .notSetUp: return "exclamationmark.triangle"
        case .idle: return "clock"
        }
    }
}

// MARK: - Help

struct HelpPage: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("VERSION").font(.system(size: 11, weight: .semibold)).opacity(0.55)
                        Text(AppInfo.version)
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                        Text("Build \(AppInfo.build)").font(.system(size: 11)).opacity(0.6)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(updater.statusText)
                            .font(.system(size: 11))
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        if updater.isAvailable {
                            Button("Install update now") { updater.install() }
                                .buttonStyle(GlassButtonStyle(prominent: true))
                        } else {
                            Button("Check for updates") { updater.check() }
                        }
                    }
                    .frame(maxWidth: 220, alignment: .trailing)
                }
            }
            SettingsCard("Send feedback") {
                FeedbackCard()
            }
            SettingsCard("How to") {
                HelpRow(symbol: "dock.rectangle", text: "Hover the little glass bar at the bottom of the screen, or rest the mouse on the bottom edge, to bring up the dock.")
                HelpRow(symbol: "menubar.rectangle", text: "Push the mouse to the very top of the screen for Apple's menus (File, Edit…).")
                HelpRow(symbol: "calendar", text: "Click the time in the glass top bar to open a calendar.")
                HelpRow(symbol: "keyboard", text: "Press ⌥⌘G to hide or show everything.")
                HelpRow(symbol: "hand.point.up.left", text: "Right-click a dock icon to keep, remove or quit it. Drag widgets by their glass.")
                HelpRow(symbol: "arrow.uturn.backward", text: "To undo everything: ✨ menu → Quit and restore Mac's Dock & menu bar.")
            }
            SettingsCard("Version history") {
                ForEach(AppInfo.history) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Text(entry.version)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(GlassBackground(radius: 8))
                            .frame(width: 52, alignment: .leading)
                        Text(entry.notes)
                            .font(.system(size: 12))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct HelpRow: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).frame(width: 20)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Windows

struct WindowsPage: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var wm = WindowManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard("Permission") {
                HStack(spacing: 8) {
                    Image(systemName: wm.trusted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(wm.trusted ? .green : .orange)
                    Text(wm.trusted ? "GlassMac can arrange your windows." : "GlassMac needs permission to move windows.")
                        .font(.system(size: 13, weight: .medium))
                }
                if !wm.trusted {
                    Hint("Click the button, then switch GlassMac on in Privacy & Security → Accessibility. After an update you may need to switch it off and on again.")
                    Button("Allow window control") { wm.requestAccess() }
                }
            }
            SettingsCard("Snapping") {
                Toggle("Drag a window to a screen edge or corner to snap it", isOn: $prefs.windowSnapping)
                Hint("Left or right edge = half the screen. Corners = a quarter. Top edge = fill the screen. A glass preview shows where it will go.")
                LabeledSlider(label: "Space between windows", left: "None", right: "Roomy", value: $prefs.windowGap, range: 0...24)
            }
            SettingsCard("Top bar") {
                Toggle("Show the layout and window-switcher buttons", isOn: $prefs.showWindowButtons)
            }
            SettingsCard("Keyboard shortcuts") {
                Toggle("Use window shortcuts", isOn: $prefs.windowShortcuts)
                VStack(spacing: 4) {
                    ShortcutRow(name: "Window switcher", keys: "⌃⌥W")
                    ForEach(WindowLayout.allCases) { layout in
                        ShortcutRow(name: layout.title, keys: layout.shortcut)
                    }
                }
            }
        }
    }
}

struct ShortcutRow: View {
    let name: String
    let keys: String

    var body: some View {
        HStack {
            Text(name).font(.system(size: 12))
            Spacer()
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(GlassBackground(radius: 6))
        }
    }
}

// MARK: - Music & Siri

struct MediaPage: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var media = MediaController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard("Now playing") {
                if media.hasTrack {
                    HStack(spacing: 12) {
                        ArtworkView(size: 54, radius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                            Text(media.artist).font(.system(size: 12)).opacity(0.7).lineLimit(1)
                        }
                        Spacer()
                        MediaButtons(size: 14)
                    }
                } else {
                    Hint("Nothing is playing. Start a song in Apple Music or Spotify and it shows up here, in the top bar and in the Now Playing widget.")
                }
                if media.permissionProblem {
                    Hint("macOS is blocking GlassMac from talking to your music app. Open System Settings → Privacy & Security → Automation and switch on Music (and Spotify) under GlassMac.")
                }
            }
            SettingsCard("Music controls") {
                Toggle("Control Apple Music and Spotify", isOn: $prefs.mediaEnabled)
                Toggle("Mini player in the top bar", isOn: $prefs.showTopBarMedia)
                Toggle(isOn: Binding(get: { prefs.isWidgetOn(.nowPlaying) }, set: { prefs.setWidget(.nowPlaying, on: $0) })) {
                    Text("Now Playing widget on the desktop")
                }
                Hint("Click the mini player for the big glass player with artwork, scrubbing, volume and shuffle. ⌃⌥P plays or pauses from anywhere. The first time, macOS asks if GlassMac may control Music: click OK.")
            }
            SettingsCard("Vinyl Mode") {
                VinylSettings()
            }
            SettingsCard("Album wallpaper & lyrics") {
                AlbumVibeSettings()
            }
            SettingsCard("Siri glow") {
                Toggle("Rainbow glow around the screen while Siri is listening", isOn: $prefs.siriGlow)
                Picker("Colours", selection: $prefs.siriPalette) {
                    Text("Apple").tag("apple")
                    Text("Ocean").tag("ocean")
                    Text("Sunset").tag("sunset")
                    Text("Aurora").tag("aurora")
                    Text("My theme").tag("theme")
                }
                .pickerStyle(SegmentedPickerStyle())
                LabeledSlider(label: "Thickness", left: "Thin", right: "Bold", value: $prefs.siriThickness, range: 0.4...2.0)
                LabeledSlider(label: "Speed", left: "Calm", right: "Lively", value: $prefs.siriSpeed, range: 0.3...2.5)
                LabeledSlider(label: "Brightness", left: "Soft", right: "Vivid", value: $prefs.siriBrightness, range: 0.3...1.0)
                Button("Preview the glow") { SiriGlowController.shared.preview(seconds: 6) }
                SiriColorSettings()
                SiriLearnRow()
                Hint("Changes show up the next time the glow appears, so press Preview again after moving a slider.")
            }
        }
    }
}

// MARK: - Island & Tools (4.0)

struct ToolsPage: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var clips = ClipboardHistory.shared
    @ObservedObject var awake = KeepAwake.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard("Dynamic Island") {
                IslandSettings()
            }
            SettingsCard("Touch Bar") {
                TouchBarSettings()
            }
            SettingsCard("Clean Up button") {
                CleanUpSettings()
            }
            SettingsCard("App launcher") {
                Hint("A full-screen glass grid of all your apps, like Launchpad. Type to search, use the arrow keys, press Return to open.")
                ShortcutRow(name: "Open the launcher", keys: "⌥Space")
                Toggle("Show the Apps button in the dock", isOn: $prefs.dockLauncherButton)
            }
            SettingsCard("Clipboard history") {
                Toggle("Remember what I copy", isOn: $prefs.clipboardHistory)
                Hint("Keeps your last 60 copied texts (pin the ones you want to keep). Passwords from password managers are skipped, and nothing leaves your Mac.")
                ShortcutRow(name: "Open clipboard history", keys: "⌃⌥V")
                HStack {
                    Text(clips.items.isEmpty ? "Nothing saved yet" : "\(clips.items.count) saved")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Spacer()
                    Button("Clear unpinned") { clips.clearUnpinned() }
                }
            }
            SettingsCard("Menu bar icons") {
                Toggle("Tidy up menu bar icons", isOn: $prefs.menuBarHider)
                Hint("Adds a ‹ button to the menu bar. Hold ⌘ and drag the icons you rarely use to the left of the small dot. Click ‹ to tuck them away and › to bring them back.")
            }
            SettingsCard("Top bar extras") {
                Toggle("Keep Awake button (stops your Mac from sleeping)", isOn: $prefs.showKeepAwake)
                Toggle("Network speed", isOn: $prefs.showNetSpeed)
                HStack {
                    Text(awake.isOn ? "Keep Awake is on" : "Keep Awake is off")
                        .font(.system(size: 12)).foregroundColor(.secondary)
                    Spacer()
                    Button(awake.isOn ? "Turn off" : "Turn on") { awake.toggle() }
                }
            }
        }
    }
}

struct IslandSettings: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Show a Dynamic Island at the top of the screen", isOn: $prefs.dynamicIsland)
            Hint("It springs open for a moment when a song changes, the charger goes in or out, Keep Awake switches, or an update is ready. Just like the iPhone.")
            Toggle("Always show it (a small pill rests at the top, with dancing bars while music plays)", isOn: $prefs.islandAlwaysOn)
            Picker("Style", selection: $prefs.islandStyle) {
                Text("Black").tag("black")
                Text("Glass").tag("glass")
                Text("Theme colour").tag("color")
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(width: 330)
            Picker("Size", selection: $prefs.islandSize) {
                Text("Small").tag("compact")
                Text("Normal").tag("regular")
                Text("Big").tag("large")
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(width: 330)
            LabeledSlider(label: "Stays open for \(Int(prefs.islandSeconds.rounded())) seconds", left: "2 s", right: "15 s",
                          value: $prefs.islandSeconds, range: 2...15)
            Text("Pop up for").font(.system(size: 12, weight: .semibold))
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("New songs", isOn: $prefs.islandMusic)
                    Toggle("Charger in or out", isOn: $prefs.islandCharging)
                    Toggle("Updates", isOn: $prefs.islandUpdates)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Keep Awake", isOn: $prefs.islandKeepAwake)
                    Toggle("Clean Up", isOn: $prefs.islandCleanUp)
                    Toggle("Copied text", isOn: $prefs.islandClipboard)
                }
            }
            Button("Try it") {
                IslandCenter.shared.show(IslandActivity(symbol: "sparkles", title: "Hello from GlassMac",
                                                        subtitle: "This is your Dynamic Island", tint: Color(red: 0.35, green: 0.85, blue: 1.0),
                                                        progress: 0.72))
            }
        }
    }
}

/// "Glow doesn't appear?" Click, open Siri, and GlassMac learns what Siri's window is called on this Mac.
struct SiriLearnRow: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var learning = false
    @State private var result = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button(learning ? "Open Siri now…" : "Glow not showing? Teach GlassMac") {
                    learning = true
                    result = ""
                    SiriGlowController.shared.learn { text in
                        learning = false
                        result = text
                    }
                }
                .disabled(learning)
                if !prefs.siriLearnedOwners.isEmpty {
                    Button("Forget") { prefs.siriLearnedOwners = [] }
                }
            }
            if learning {
                Hint("Now press Siri on the Touch Bar (or ⌘Space held down) within 10 seconds, and leave it open for a couple of seconds.")
            } else if !result.isEmpty {
                Hint(result + " A report is in ~/Library/Logs/GlassMac-siri.log.")
            }
        }
    }
}

struct TouchBarSettings: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Add a ✨ GlassMac button to the Touch Bar", isOn: $prefs.touchBarButton)
            Hint("It sits in the Control Strip on the right, next to Siri. Tap it for music controls, a volume slider, Clean Up, Apps, Keep Awake, clipboard and window snapping. Tap ✕ to go back.")
            if !TouchBarController.shared.isSupported {
                Hint("This Mac doesn't have a Touch Bar, or macOS didn't allow the button.")
            }
            HStack {
                Button("Test the light show") { TouchBarController.shared.testLightShow() }
                Button("Open the Touch Bar log") {
                    TouchBarController.log("Log opened from Settings")
                    NSWorkspace.shared.open(TouchBarController.logURL)
                }
            }
            Hint("The test lights up the Touch Bar for 8 seconds. If nothing shows, open the log and send it with Feedback in Help.")
        }
    }
}

struct DesktopIconsToggle: View {
    @State private var hidden: Bool = MacTweaks.desktopIconsHidden

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Hide files and folders on the desktop", isOn: Binding(get: { hidden }, set: { v in
                hidden = v
                MacTweaks.setDesktopIconsHidden(v)
            }))
            Hint("Keeps your wallpaper clean. Nothing is moved or deleted: your files stay in Finder → Desktop. Shortcut: ✨ menu → Hide Desktop Icons.")
        }
    }
}

struct WidgetGridSettings: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Snap widgets to a grid", isOn: $prefs.widgetGrid)
            if prefs.widgetGrid {
                Stepper("Grid spacing: \(Int(prefs.widgetGridSize)) points", value: $prefs.widgetGridSize, in: 12...64, step: 4)
                Hint("Faint dots show the grid while you drag. Let go and the widget clicks into place.")
            }
        }
    }
}

struct AlbumVibeSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var lyrics = Lyrics.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Album wallpaper: set my desktop picture to match the song", isOn: $prefs.albumWallpaper)
            Hint("A soft, colour-graded version of the cover that changes with each song. Your own wallpaper is saved and comes back when you turn this off or quit GlassMac.")
            Toggle("Show the lyrics on my wallpaper, line by line", isOn: $prefs.desktopLyrics)
            LabeledSlider(label: "Lyrics size", left: "Small", right: "Huge", value: $prefs.lyricsSize, range: 0.6...1.6)
            Hint("Synced lyrics come from LRCLIB, a free open lyrics library (only the song, artist and album are sent). Not every song has them, especially new or rare ones.")
            if !lyrics.status.isEmpty {
                Text(lyrics.status).font(.system(size: 11)).foregroundColor(.secondary)
            }
        }
    }
}

/// Shown on the Glass page while the mood is colouring the glass.
struct MoodGlassNote: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Group {
            if prefs.moodEnabled && prefs.moodGlass {
                HStack {
                    Hint("The mood is colouring the glass right now (Settings → Mood).")
                    Spacer()
                    Button("Use my own colour") { prefs.moodGlass = false }
                }
            }
        }
    }
}

import AppKit
import SwiftUI
import Combine
import QuartzCore
import Carbon.HIToolbox
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let prefs = Prefs.shared
    private let dockModel = DockModel()

    private var statusItem: NSStatusItem!
    private var topBar: GlassPanel?
    private var dock: GlassPanel?
    private var widgets: [WidgetKind: GlassPanel] = [:]
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var dropdown: GlassPanel?
    private var openDropdownKind: Dropdown?
    private var windowHotKeys: [HotKey] = []
    private var dropdownClickMonitor: Any?
    private var focusHotKey: HotKey?
    private var focusHidden = false      // ⌥⌘G "hide everything"
    private var focusItem: NSMenuItem!
    private var updateItem: NSMenuItem!
    private var cancellables = Set<AnyCancellable>()

    // Auto-hide state
    private var topBarShownFrame: NSRect = .zero
    private var dockShownFrame: NSRect = .zero
    private var topBarRevealed = false
    private var dockRevealed = false
    private var topBarLeftAt: Date?
    private var dockLeftAt: Date?
    private var dockEdgeSince: Date?
    private var dockHandle: GlassPanel?
    private var topBarYielding = false   // full-width bar steps aside when a window reaches the top of the screen
    private var yieldCheckTick = 0
    private var dockHandleShown = false
    private var mouseTimer: Timer?
    private var versionBadge: GlassPanel?
    // 4.0
    private var islandPanel: GlassPanel?
    private var launcherPanel: GlassPanel?
    private var clipboardPanel: GlassPanel?
    private var toolHotKeys: [HotKey] = []
    private var keepAwakeItem: NSMenuItem!
    private var cleanUpPanel: GlassPanel?
    private var desktopItem: NSMenuItem!
    private var badgeShown = false

    // Menu items whose tick marks we update
    private var showTopBarItem: NSMenuItem!
    private var autoHideTopBarItem: NSMenuItem!
    private var showDockItem: NSMenuItem!
    private var autoHideDockItem: NSMenuItem!

    // MARK: Launch

    func applicationWillTerminate(_ notification: Notification) {
        // Put your own wallpaper back (it comes back to the album one next launch if the option is on).
        AlbumWallpaper.shared.restore()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = SystemStats.shared   // start the clock / CPU / battery timer
        setupStatusItem()
        refreshAll()

        // Any settings change → update the panels.
        prefs.objectWillChange
            .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.settingsMaybeChanged() }
            .store(in: &cancellables)

        // Dock contents changed → resize the dock window.
        dockModel.objectWillChange
            .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.layoutDock() }
            .store(in: &cancellables)

        // Music starts or stops → the island grows or shrinks to fit the mini player.
        MediaController.shared.$title
            .map { !$0.isEmpty }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutTopBar() }
            .store(in: &cancellables)

        // Battery appears a moment after launch → island width can change.
        SystemStats.shared.$batteryPercent
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutTopBar() }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resetWidgets),
                                               name: .glassMacResetWidgets, object: nil)

        setupVersionBadge()

        // Watch the mouse so auto-hidden bars slide in at the screen edges.
        mouseTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.checkMouseForAutoHide()
        }

        // 3.0: music, window control and the Siri glow.
        _ = MediaController.shared
        _ = WindowManager.shared
        SnapController.shared.start()
        SiriGlowController.shared.start()
        registerWindowHotKeys()
        // Window control needs Accessibility permission. Ask once per new build (macOS forgets it after an update).
        if !AXIsProcessTrusted() && UserDefaults.standard.string(forKey: "axPromptBuild") != AppInfo.build {
            UserDefaults.standard.set(AppInfo.build, forKey: "axPromptBuild")
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }

        // ⌥⌘G hides or shows everything, from any app.
        focusHotKey = HotKey(keyCode: kVK_ANSI_G, modifiers: cmdKey | optionKey, id: 1) { [weak self] in
            self?.toggleFocus()
        }

        // If GlassMac quit during Vinyl Mode, put the glass back how it was.
        if let previous = UserDefaults.standard.string(forKey: "tintBeforeVinyl") {
            if let colours = UserDefaults.standard.array(forKey: "wallpaperColorsBeforeVinyl") as? [Double] { prefs.wallpaperColors = colours }
            prefs.tint = previous
            UserDefaults.standard.removeObject(forKey: "tintBeforeVinyl")
            UserDefaults.standard.removeObject(forKey: "wallpaperColorsBeforeVinyl")
        }
        if prefs.glassTint == .wallpaper { WallpaperColors.refresh(prefs) }
        MacTweaks.reapplyIfNeeded()   // keep Apple's Dock tucked away if you chose to hide it
        MenuBarLock.shared.restoreAtLaunch()   // keep Apple's menu bar gone if you hid it

        // Self-updating: check now and then, install quietly, restart.
        Updater.shared.onInstallStarting = { [weak self] in
            self?.showToast("Updating GlassMac… it will restart in a moment ✨")
        }
        Updater.shared.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self = self, self.prefs.glassTint == .wallpaper, !VinylMode.shared.isOn else { return }
            WallpaperColors.refresh(self.prefs)
        }

        setupFour()

        if !prefs.hasLaunchedBefore {
            prefs.hasLaunchedBefore = true
            showWelcome()
        }
    }

    // MARK: 4.0: Dynamic Island, app launcher, clipboard, weather

    private func setupFour() {
        _ = ClipboardHistory.shared
        _ = NetworkSpeed.shared
        _ = WeatherService.shared
        DockModel.openLauncher = { [weak self] in self?.toggleLauncher() }
        setupIsland()

        // ⌥Space opens the app launcher, ⌃⌥V the clipboard history.
        toolHotKeys = [
            HotKey(keyCode: kVK_Space, modifiers: optionKey, id: 200) { [weak self] in self?.toggleLauncher() },
            HotKey(keyCode: kVK_ANSI_V, modifiers: controlKey | optionKey, id: 201) { [weak self] in
                guard Prefs.shared.clipboardHistory else { return }
                self?.toggleClipboard()
            },
            HotKey(keyCode: kVK_ANSI_K, modifiers: controlKey | optionKey, id: 202) { CleanUp.run() },
            HotKey(keyCode: kVK_ANSI_R, modifiers: controlKey | optionKey, id: 203) { VinylMode.shared.toggle() }
        ]

        // New city or units → fetch the weather again (after you stop typing).
        // 4.2: widget sizes, news source and the Touch Bar.
        prefs.$widgetSize.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.rebuildWidgets() } }
            .store(in: &cancellables)
        prefs.$vinylLevelSource.removeDuplicates().dropFirst()
            .sink { _ in DispatchQueue.main.async { MusicLevel.shared.sourceChanged() } }
            .store(in: &cancellables)
        prefs.$newsSource.removeDuplicates().dropFirst()
            .sink { _ in DispatchQueue.main.async { NewsService.shared.refresh() } }
            .store(in: &cancellables)
        // 4.8: album wallpaper, lyrics on the desktop, widget grid.
        AlbumWallpaper.shared.restoreIfLeftOver()
        // 5.0: the mood engine, and the wallpaper that can follow it.
        MoodEngine.shared.start()
        if !UserDefaults.standard.bool(forKey: "seenMoodIntro") {
            UserDefaults.standard.set(true, forKey: "seenMoodIntro")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                IslandCenter.shared.show(IslandActivity(symbol: "sparkles", title: "GlassMac 5: your Mac has a mood",
                                                        subtitle: "Settings → Mood to choose where it comes from",
                                                        tint: MoodEngine.shared.palette.accent.color))
            }
        }
        Publishers.CombineLatest3(prefs.$albumWallpaper, prefs.$moodWallpaper, prefs.$moodEnabled)
            .sink { _ in DispatchQueue.main.async { AlbumWallpaper.shared.sync() } }
            .store(in: &cancellables)
        prefs.$desktopLyrics.removeDuplicates()
            .sink { _ in DispatchQueue.main.async { DesktopLyrics.shared.setEnabled(Prefs.shared.desktopLyrics) } }
            .store(in: &cancellables)
        prefs.$widgetGrid.removeDuplicates().dropFirst()
            .sink { _ in DispatchQueue.main.async { WidgetGrid.shared.snapAll() } }
            .store(in: &cancellables)
        prefs.$widgetGridSize.removeDuplicates().dropFirst()
            .debounce(for: .seconds(0.4), scheduler: RunLoop.main)
            .sink { _ in DispatchQueue.main.async { WidgetGrid.shared.snapAll() } }
            .store(in: &cancellables)
        TouchBarController.shared.onOpenApps = { [weak self] in self?.toggleLauncher() }
        TouchBarController.shared.onOpenClipboard = { [weak self] in self?.toggleClipboard() }

        prefs.$weatherCity.removeDuplicates().dropFirst()
            .debounce(for: .seconds(1.2), scheduler: RunLoop.main)
            .sink { _ in DispatchQueue.main.async { WeatherService.shared.refresh() } }
            .store(in: &cancellables)
        prefs.$useCelsius.removeDuplicates().dropFirst()
            .sink { _ in DispatchQueue.main.async { WeatherService.shared.refresh() } }
            .store(in: &cancellables)
        // Weather arrives → the island grows to fit it.
        WeatherService.shared.$temperature
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layoutTopBar() }
            .store(in: &cancellables)
    }

    /// The black pill at the top of the screen that springs open for a moment when something happens.
    private func setupIsland() {
        let panel = GlassPanel(level: .statusBar)
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: IslandView())
        islandPanel = panel
        layoutIsland()
        panel.orderFrontRegardless()

        // A new song starts.
        let media = MediaController.shared
        media.$title
            .removeDuplicates()
            .filter { !$0.isEmpty }
            .debounce(for: .milliseconds(900), scheduler: RunLoop.main)   // wait for the artwork to load
            .sink { title in
                IslandCenter.shared.show(IslandActivity(symbol: media.artwork == nil ? "music.note" : nil,
                                                        image: media.artwork,
                                                        title: title, subtitle: media.artist,
                                                        tint: media.artworkColors.first ?? .pink, kind: "music"))
            }
            .store(in: &cancellables)

        // Charger plugged in or out.
        SystemStats.shared.$charging
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { charging in
                let pct: Int = SystemStats.shared.batteryPercent ?? 0
                let symbol: String = charging ? "bolt.fill" : "battery.25"
                let title: String = charging ? "Charging" : "On battery"
                let tint: Color = charging ? Color.green : Color.white
                let level: Double = Double(pct) / 100
                IslandCenter.shared.show(IslandActivity(symbol: symbol, title: title, subtitle: "\(pct)%",
                                                        tint: tint, progress: level, kind: "charging"))
            }
            .store(in: &cancellables)

        // An update is found.
        Updater.shared.$state
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { state in
                if case .available = state {
                    IslandCenter.shared.show(IslandActivity(symbol: "sparkles", title: "GlassMac update ready",
                                                            subtitle: Prefs.shared.autoUpdate ? "Installing by itself…" : "Open the menu to install",
                                                            tint: Color(red: 0.35, green: 0.85, blue: 1.0), kind: "update"))
                }
            }
            .store(in: &cancellables)

        // First launch after an update: a little hello from the new version.
        let seen = UserDefaults.standard.string(forKey: "lastSeenVersion")
        if seen != AppInfo.version {
            UserDefaults.standard.set(AppInfo.version, forKey: "lastSeenVersion")
            if seen != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    IslandCenter.shared.show(IslandActivity(symbol: "sparkles", title: "Welcome to GlassMac \(AppInfo.version)",
                                                            subtitle: "See what's new in Help", tint: Color(red: 0.35, green: 0.85, blue: 1.0), kind: "update"), seconds: 4.5)
                }
            }
        }
    }

    private func layoutIsland() {
        guard let panel = islandPanel, let screen = mainScreen else { return }
        let size = IslandView.windowSize
        var top: CGFloat = screen.frame.maxY
        if IslandView.moldsTopBar(prefs) && topBarShownFrame != .zero {
            // Line the island's middle up with the glass top bar's middle, so it sits in the bar's gap.
            let barMiddle: CGFloat = topBarShownFrame.maxY - TopBarView.shadowMargin - TopBarView.islandHeight / 2
            let halfPill: CGFloat = IslandView.idleSize.height * IslandView.scale(prefs) / 2
            top = min(screen.frame.maxY, barMiddle + halfPill + 6)
        }
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: top - size.height,
                              width: size.width, height: size.height), display: true)
    }

    /// Full-screen glass grid of every app (Launchpad is gone in macOS 26, and people missed it).
    @objc func toggleLauncher() {
        if let p = launcherPanel { closeTool(p); launcherPanel = nil; return }
        guard let screen = mainScreen else { return }
        closeDropdown(animated: false)
        let panel = GlassPanel(level: .modalPanel)
        panel.allowsKey = true
        panel.contentView = NSHostingView(rootView: LauncherView(onClose: { [weak self] in
            guard let self = self, let p = self.launcherPanel else { return }
            self.closeTool(p)
            self.launcherPanel = nil
        }))
        panel.setFrame(screen.frame, display: true)
        launcherPanel = panel
        openTool(panel) { [weak self] in self?.launcherPanel = nil }
    }

    /// Search and paste anything you copied recently.
    @objc func toggleClipboard() {
        if let p = clipboardPanel { closeTool(p); clipboardPanel = nil; return }
        guard let screen = mainScreen else { return }
        let size = ClipboardView.windowSize
        let panel = GlassPanel(level: .modalPanel)
        panel.allowsKey = true
        panel.contentView = NSHostingView(rootView: ClipboardView(onClose: { [weak self] in
            guard let self = self, let p = self.clipboardPanel else { return }
            self.closeTool(p)
            self.clipboardPanel = nil
        }))
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2 + 60,
                              width: size.width, height: size.height), display: true)
        clipboardPanel = panel
        openTool(panel) { [weak self] in self?.clipboardPanel = nil }
    }

    /// Fade a keyboard panel in, and close it by itself when you click somewhere else.
    private func openTool(_ panel: GlassPanel, onLostFocus: @escaping () -> Void) {
        panel.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1
        }
        var token: NSObjectProtocol?
        token = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
            if let t = token { NotificationCenter.default.removeObserver(t) }
            guard let panel = panel, panel.isVisible, panel.alphaValue > 0.5 else { return }
            self?.closeTool(panel)
            onLostFocus()
        }
    }

    private func closeTool(_ panel: GlassPanel) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    @objc private func toggleKeepAwake() { KeepAwake.shared.toggle() }

    // MARK: Menu bar icon

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "GlassMac")

        let menu = NSMenu()
        menu.addItem(withTitle: "GlassMac Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Welcome & Quick Setup…", action: #selector(showWelcome), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Help & Version \(AppInfo.version)…", action: #selector(openHelp), keyEquivalent: "").target = self
        menu.addItem(.separator())
        updateItem = menu.addItem(withTitle: "Install Update", action: #selector(installUpdate), keyEquivalent: "")
        updateItem.target = self
        updateItem.isHidden = true
        menu.addItem(withTitle: "Open Apps   ⌥Space", action: #selector(toggleLauncher), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clipboard History   ⌃⌥V", action: #selector(toggleClipboard), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Vinyl Mode   ⌃⌥R", action: #selector(toggleVinyl), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clean Up (close other apps)   ⌃⌥K", action: #selector(cleanUpNow), keyEquivalent: "").target = self
        desktopItem = menu.addItem(withTitle: "Hide Desktop Icons", action: #selector(toggleDesktopIcons), keyEquivalent: "")
        desktopItem.target = self
        keepAwakeItem = menu.addItem(withTitle: "Keep Mac Awake", action: #selector(toggleKeepAwake), keyEquivalent: "")
        keepAwakeItem.target = self
        focusItem = menu.addItem(withTitle: "Hide Everything   ⌥⌘G", action: #selector(toggleFocus), keyEquivalent: "")
        focusItem.target = self
        showTopBarItem = menu.addItem(withTitle: "Show Top Bar", action: #selector(toggleShowTopBar), keyEquivalent: "")
        autoHideTopBarItem = menu.addItem(withTitle: "Auto-hide Top Bar", action: #selector(toggleAutoHideTopBar), keyEquivalent: "")
        showDockItem = menu.addItem(withTitle: "Show Dock", action: #selector(toggleShowDock), keyEquivalent: "")
        autoHideDockItem = menu.addItem(withTitle: "Auto-hide Dock", action: #selector(toggleAutoHideDock), keyEquivalent: "")
        for item in [showTopBarItem, autoHideTopBarItem, showDockItem, autoHideDockItem] { item?.target = self }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit GlassMac", action: #selector(quit), keyEquivalent: "q").target = self
        menu.addItem(withTitle: "Quit and restore Mac's Dock & menu bar", action: #selector(quitAndRestore), keyEquivalent: "").target = self
        menu.delegate = self
        statusItem.menu = menu
    }

    // Refresh the tick marks every time the menu opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        showTopBarItem.state = prefs.showTopBar ? .on : .off
        autoHideTopBarItem.state = prefs.autoHideTopBar ? .on : .off
        showDockItem.state = prefs.showDock ? .on : .off
        autoHideDockItem.state = prefs.autoHideDock ? .on : .off
        updateItem.isHidden = !Updater.shared.isAvailable
        updateItem.title = "✨ Install Update and Restart"
        keepAwakeItem.state = KeepAwake.shared.isOn ? .on : .off
        desktopItem.state = UserDefaults.standard.bool(forKey: "desktopIconsHidden") ? .on : .off
        focusItem.title = focusHidden ? "Show Everything   ⌥⌘G" : "Hide Everything   ⌥⌘G"
    }

    /// ⌃⌥ + arrows / letters arrange the front window; ⌃⌥W opens the window switcher.
    private func registerWindowHotKeys() {
        windowHotKeys = []
        for (i, layout) in WindowLayout.allCases.enumerated() {
            windowHotKeys.append(HotKey(keyCode: layout.keyCode, modifiers: controlKey | optionKey, id: UInt32(100 + i)) {
                guard Prefs.shared.windowShortcuts else { return }
                WindowManager.shared.apply(layout)
            })
        }
        windowHotKeys.append(HotKey(keyCode: kVK_ANSI_W, modifiers: controlKey | optionKey, id: 99) { [weak self] in
            guard Prefs.shared.windowShortcuts else { return }
            self?.toggleDropdown(.windows)
        })
        windowHotKeys.append(HotKey(keyCode: kVK_ANSI_P, modifiers: controlKey | optionKey, id: 98) {
            MediaController.shared.playPause()
        })
    }

    @objc func installUpdate() { Updater.shared.install() }

    @objc func toggleFocus() {
        focusHidden.toggle()
        closeDropdown()
        refreshAll()
    }

    @objc private func toggleShowTopBar() { prefs.showTopBar.toggle() }
    @objc private func toggleAutoHideTopBar() { prefs.autoHideTopBar.toggle() }
    @objc private func toggleShowDock() { prefs.showDock.toggle() }
    @objc private func toggleAutoHideDock() { prefs.autoHideDock.toggle() }

    @objc func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(onShowWelcome: { [weak self] in self?.showWelcome() })
            settingsWindow = GlassWindow.make(size: SettingsView.size, title: "GlassMac", content: view)
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func openHelp() {
        openSettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .glassMacOpenPage, object: SettingsPage.help.rawValue)
        }
    }

    @objc func showWelcome() {
        welcomeWindow?.close()
        let view = WelcomeView(onClose: { [weak self] in self?.welcomeWindow?.close() },
                               onOpenSettings: { [weak self] in self?.openSettings() })
        let w = GlassWindow.make(size: NSSize(width: 520, height: 560), title: "Welcome to GlassMac", content: view)
        welcomeWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    // MARK: Toast (small glass message at the top of the screen)

    private var toast: GlassPanel?

    func showToast(_ text: String, seconds: TimeInterval = 6) {
        guard let screen = mainScreen else { return }
        toast?.orderOut(nil)
        let panel = GlassPanel(level: .statusBar)
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: ToastView(text: text))
        let size = NSSize(width: 460, height: 80)
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.maxY - size.height - 30,
                              width: size.width, height: size.height), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 1
        }
        toast = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self, weak panel] in
            guard let panel = panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                if self?.toast === panel { self?.toast = nil }
            })
        }
    }

    // MARK: Dropdowns under the top bar (calendar, music player, window layouts, window switcher)

    enum Dropdown { case calendar, media, layout, windows }

    private func toggleDropdown(_ kind: Dropdown) {
        if openDropdownKind == kind { closeDropdown(); return }
        closeDropdown(animated: false)
        guard let screen = mainScreen else { return }
        let panel = GlassPanel(level: .floating)
        panel.allowsKey = false
        let size: CGSize
        let anchor: CGFloat   // 0 = left edge of the bar, 0.5 = middle, 1 = right edge
        switch kind {
        case .calendar:
            panel.contentView = NSHostingView(rootView: CalendarDropdownView())
            size = CalendarDropdownView.windowSize; anchor = 1
        case .media:
            panel.contentView = NSHostingView(rootView: MediaDropdownView())
            size = MediaDropdownView.windowSize; anchor = 0.42
        case .layout:
            panel.contentView = NSHostingView(rootView: LayoutPickerView(onDone: { [weak self] in self?.closeDropdown() }))
            size = LayoutPickerView.windowSize; anchor = 0
        case .windows:
            panel.contentView = NSHostingView(rootView: WindowSwitcherView(onDone: { [weak self] in self?.closeDropdown() }))
            size = WindowSwitcherView.windowSize; anchor = 0
        }
        let bar = topBarShownFrame == .zero
            ? NSRect(x: screen.frame.minX, y: screen.frame.maxY - TopBarView.fullHeight, width: screen.frame.width, height: TopBarView.fullHeight)
            : topBarShownFrame
        var x = bar.minX + (bar.width - size.width) * anchor
        if anchor == 0 { x = bar.minX + 30 }
        x = max(screen.frame.minX, min(x, screen.frame.maxX - size.width))
        let top = min(bar.minY + (prefs.topBarStyle == "full" ? 0 : TopBarView.shadowMargin), screen.frame.maxY - TopBarView.fullHeight)
        let target = NSRect(x: x, y: top - size.height + 14, width: size.width, height: size.height)
        // Drops down with a little spring, like Control Center.
        panel.setFrame(target.offsetBy(dx: 0, dy: 12), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.1)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }
        dropdown = panel
        openDropdownKind = kind
        // Click anywhere else to close it.
        dropdownClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeDropdown()
        }
    }

    private func closeDropdown(animated: Bool = true) {
        if let m = dropdownClickMonitor { NSEvent.removeMonitor(m) }
        dropdownClickMonitor = nil
        openDropdownKind = nil
        guard let panel = dropdown else { return }
        dropdown = nil
        if !animated { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0
            panel.animator().setFrame(panel.frame.offsetBy(dx: 0, dy: 8), display: true)
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func quitAndRestore() {
        MacTweaks.restoreRealDock()
        if UserDefaults.standard.bool(forKey: "desktopIconsHidden") {
            UserDefaults.standard.set(false, forKey: "desktopIconsHidden")
            _ = MacTweaks.run("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", "true"])
            _ = MacTweaks.run("/usr/bin/killall", ["Finder"])
        }
        MacTweaks.setMenuBarAutoHide(false)
        AlbumWallpaper.shared.restore()
        NSApp.terminate(nil)
    }

    // MARK: Panels

    private var mainScreen: NSScreen? { NSScreen.screens.first }

    /// The mood fading its colours (every play or pause, for example) also touches the settings,
    /// but only real setting changes should rebuild the windows. Those are always saved, so
    /// compare what's saved and skip the rest. (This used to pop the widgets forward.)
    private var lastSavedSettings: NSDictionary?

    private func settingsMaybeChanged() {
        let id: String = Bundle.main.bundleIdentifier ?? "com.glassmac.app"
        let now: NSDictionary = (UserDefaults.standard.persistentDomain(forName: id) ?? [:]) as NSDictionary
        if let last = lastSavedSettings, last.isEqual(now) { return }
        lastSavedSettings = now
        refreshAll()
    }

    private func refreshAll() {
        switch prefs.appearanceMode {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        layoutTopBar()
        layoutDock()
        layoutWidgets()
        MenuBarHider.shared.setEnabled(prefs.menuBarHider)
        layoutCleanUpButton()
        TouchBarController.shared.setEnabled(prefs.touchBarButton)
    }

    /// Widgets never hide under the glass top bar or the Dynamic Island.
    private func keepClearOfTopBar(_ panel: GlassPanel, screen: NSScreen) {
        let limit: CGFloat = screen.frame.maxY - 64 + WidgetKind.margin
        var f = panel.frame
        if f.maxY > limit {
            f.origin.y = limit - f.height
            panel.setFrame(f, display: false)
        }
    }

    /// New widget size: rebuild the widget windows (they keep their spots).
    private func rebuildWidgets() {
        for (_, panel) in widgets { removeWidgetPanel(panel) }
        widgets.removeAll()
        layoutWidgets()
    }

    /// The glass Clean Up button on the desktop (bottom left, above the dock; drag it anywhere).
    private func layoutCleanUpButton() {
        guard prefs.showCleanUpButton, !focusHidden, let screen = mainScreen else {
            cleanUpPanel?.orderOut(nil)
            cleanUpPanel = nil
            return
        }
        guard cleanUpPanel == nil else { return }
        let size = CleanUpButtonView.windowSize
        let panel = GlassPanel(level: .desktopWidget)
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: CleanUpButtonView())
        let origin = NSPoint(x: screen.visibleFrame.minX + 20, y: screen.visibleFrame.minY + 90)
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        _ = panel.setFrameAutosaveName("GlassMacCleanUpButton")
        _ = panel.setFrameUsingName("GlassMacCleanUpButton")
        panel.setContentSize(size)
        panel.orderFrontRegardless()
        cleanUpPanel = panel
    }

    @objc private func cleanUpNow() { CleanUp.run() }
    @objc private func toggleVinyl() { VinylMode.shared.toggle() }
    @objc private func toggleDesktopIcons() {
        MacTweaks.setDesktopIconsHidden(!UserDefaults.standard.bool(forKey: "desktopIconsHidden"))
    }

    @objc private func screensChanged() {
        layoutIsland()
        layoutTopBar()
        layoutDock()
        layoutVersionBadge()
    }

    private func layoutTopBar() {
        guard prefs.showTopBar, !focusHidden, let screen = mainScreen else {
            topBar?.orderOut(nil)
            topBar = nil
            topBarShownFrame = .zero
            layoutIsland()
            return
        }
        if topBar == nil {
            let panel = GlassPanel(level: .floating)
            panel.contentView = NSHostingView(rootView: TopBarView(openSettings: { [weak self] in self?.openSettings() },
                                                                onClockTap: { [weak self] in self?.toggleDropdown(.calendar) },
                                                                onMediaTap: { [weak self] in self?.toggleDropdown(.media) },
                                                                onLayoutTap: { [weak self] in self?.toggleDropdown(.layout) },
                                                                onWindowsTap: { [weak self] in self?.toggleDropdown(.windows) }))
            topBar = panel
        }
        let frame: NSRect
        if prefs.topBarStyle == "full" {
            let h = TopBarView.fullHeight
            frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h)
        } else {
            let w = min(TopBarView.islandWidth(prefs: prefs), screen.frame.width - 40)
            let h = TopBarView.islandHeight + TopBarView.shadowMargin * 2
            frame = NSRect(x: screen.frame.midX - w / 2,
                           y: screen.visibleFrame.maxY - h + 4,
                           width: w, height: h)
        }
        topBarShownFrame = frame
        layoutIsland()
        if let panel = topBar { place(panel, shown: frame, hidden: topBarHiddenFrame(frame, screen),
                                      visible: (!prefs.autoHideTopBar || topBarRevealed) && !topBarYielding, animated: false) }
    }

    private func layoutDock() {
        guard prefs.showDock, !focusHidden, let screen = mainScreen else {
            dock?.orderOut(nil)
            dock = nil
            updateDockHandle(animated: false)
            return
        }
        if dock == nil {
            let panel = GlassPanel(level: .floating)
            panel.contentView = NSHostingView(rootView: DockView(model: dockModel))
            dock = panel
        }
        let size = DockView.windowSize(prefs: prefs, itemCount: dockModel.itemCount,
                                       dividers: dockModel.dividerCount)
        let w = min(size.width, screen.frame.width)
        let frame = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.minY, width: w, height: size.height)
        dockShownFrame = frame
        if let panel = dock { place(panel, shown: frame, hidden: dockHiddenFrame(frame, screen),
                                    visible: !prefs.autoHideDock || dockRevealed, animated: false) }
        updateDockHandle(animated: false)
    }

    // MARK: Dock handle (the little glass bar that marks where the hidden dock is)

    private var dockHandleFrame: NSRect {
        guard let screen = mainScreen else { return .zero }
        let size = DockHandleView.windowSize
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY, width: size.width, height: size.height)
    }

    private func updateDockHandle(animated: Bool = true) {
        let wanted = dock != nil && prefs.autoHideDock && prefs.showDockHandle && !dockRevealed && !focusHidden
        if dockHandle == nil {
            let panel = GlassPanel(level: .floating)
            panel.ignoresMouseEvents = true      // hovering is detected by the mouse watcher, clicks pass through
            panel.contentView = NSHostingView(rootView: DockHandleView())
            panel.alphaValue = 0
            dockHandle = panel
        }
        guard let panel = dockHandle else { return }
        panel.setFrame(dockHandleFrame, display: true)
        panel.orderFrontRegardless()
        guard wanted != dockHandleShown || !animated else { return }
        dockHandleShown = wanted
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = wanted ? 0.35 : 0.15
                panel.animator().alphaValue = wanted ? 1 : 0
            }
        } else {
            panel.alphaValue = wanted ? 1 : 0
        }
    }

    // MARK: Auto-hide

    /// True when the frontmost app has a normal window whose top sits under the full-width bar.
    private func frontWindowTouchesTop(screen: NSScreen) -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int32, owner == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }
            // Window coordinates start at the top-left of the main screen.
            if bounds.height > 100 && bounds.minY < TopBarView.fullHeight - 1 { return true }
        }
        return false
    }

    private func topBarHiddenFrame(_ f: NSRect, _ screen: NSScreen) -> NSRect {
        NSRect(x: f.minX, y: screen.frame.maxY + 2, width: f.width, height: f.height)   // just above the screen
    }

    private func dockHiddenFrame(_ f: NSRect, _ screen: NSScreen) -> NSRect {
        NSRect(x: f.minX, y: screen.frame.minY - f.height - 2, width: f.width, height: f.height)   // just below the screen
    }

    /// Moves a bar to its on-screen or tucked-away spot, sliding and fading if animated.
    private func place(_ panel: GlassPanel, shown: NSRect, hidden: NSRect, visible: Bool, animated: Bool) {
        let target = visible ? shown : hidden
        let alpha: CGFloat = visible ? 1 : 0
        panel.orderFrontRegardless()
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
                panel.animator().alphaValue = alpha
            }
        } else {
            panel.setFrame(target, display: true)
            panel.alphaValue = alpha
        }
    }

    // MARK: Version badge (bottom-left corner)

    private func setupVersionBadge() {
        let panel = GlassPanel(level: .floating)
        panel.ignoresMouseEvents = true      // just a label: never blocks clicks
        panel.contentView = NSHostingView(rootView: VersionBadgeView())
        panel.alphaValue = 0
        versionBadge = panel
        layoutVersionBadge()
    }

    private func layoutVersionBadge() {
        guard let panel = versionBadge, let screen = mainScreen else { return }
        let size = VersionBadgeView.windowSize
        panel.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    private func updateVersionBadge(mouse: NSPoint, screen: NSScreen) {
        guard let panel = versionBadge else { return }
        let corner = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 36, height: 36)
        let zone = badgeShown ? panel.frame : corner
        let wantShown = zone.contains(mouse)
        guard wantShown != badgeShown else { return }
        badgeShown = wantShown
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = wantShown ? 0.18 : 0.3
            panel.animator().alphaValue = wantShown ? 1 : 0
        }
    }

    private func checkMouseForAutoHide() {
        guard let screen = mainScreen else { return }
        let mouse = NSEvent.mouseLocation
        updateVersionBadge(mouse: mouse, screen: screen)
        let edge: CGFloat = 3
        let hideDelay: TimeInterval = 0.35
        let dockDwell: TimeInterval = 0.25   // rest the mouse at the bottom this long before the dock appears

        // Dock: appears only after the mouse rests on the bottom edge under it,
        // stays while the mouse is over the dock itself, and tucks away as soon as you leave.
        if let panel = dock, prefs.autoHideDock {
            let atEdge = mouse.y <= screen.frame.minY + edge
                && mouse.x >= dockShownFrame.minX + 30 && mouse.x <= dockShownFrame.maxX - 30
            if atEdge {
                if dockEdgeSince == nil { dockEdgeSince = Date() }
            } else {
                dockEdgeSince = nil
            }
            let dwelled = dockEdgeSince.map { Date().timeIntervalSince($0) >= dockDwell } ?? false
            // Only the glass part (plus room for a magnified icon), not the whole see-through window.
            let size = CGFloat(prefs.dockIconSize)
            let dockZone = NSRect(x: dockShownFrame.minX + 24, y: dockShownFrame.minY,
                                  width: dockShownFrame.width - 48,
                                  height: size * (prefs.dockMagnify ? DockView.magnification : 1) + 40)
            let over = dockZone.contains(mouse)
            // Hovering the little glass handle brings the dock up straight away.
            let onHandle = dockHandleShown && dockHandleFrame.insetBy(dx: -10, dy: 0).contains(mouse)
            if dwelled || onHandle || (dockRevealed && (over || atEdge)) {
                dockLeftAt = nil
                if !dockRevealed {
                    dockRevealed = true
                    place(panel, shown: dockShownFrame, hidden: dockHiddenFrame(dockShownFrame, screen), visible: true, animated: true)
                    updateDockHandle()
                }
            } else if dockRevealed {
                if dockLeftAt == nil { dockLeftAt = Date() }
                if let left = dockLeftAt, Date().timeIntervalSince(left) > hideDelay {
                    dockRevealed = false
                    dockLeftAt = nil
                    place(panel, shown: dockShownFrame, hidden: dockHiddenFrame(dockShownFrame, screen), visible: false, animated: true)
                    updateDockHandle()
                }
            }
        }

        // Full-width bar: if the front window goes all the way to the top of the screen,
        // step aside so its title bar and its red/yellow/green buttons stay reachable.
        yieldCheckTick += 1
        if yieldCheckTick % 5 == 0, let panel = topBar, prefs.topBarStyle == "full", !prefs.autoHideTopBar {
            let shouldYield = frontWindowTouchesTop(screen: screen)
            if shouldYield != topBarYielding {
                topBarYielding = shouldYield
                place(panel, shown: topBarShownFrame, hidden: topBarHiddenFrame(topBarShownFrame, screen),
                      visible: !shouldYield, animated: true)
            }
        } else if topBarYielding && (prefs.topBarStyle != "full" || prefs.autoHideTopBar) {
            topBarYielding = false
        }

        // Top bar: appears when the mouse touches the top edge above it, stays while the mouse is over it.
        if let panel = topBar, prefs.autoHideTopBar {
            let atEdge = mouse.y >= screen.frame.maxY - edge
                && mouse.x >= topBarShownFrame.minX && mouse.x <= topBarShownFrame.maxX
            // Include the gap between the screen top and an island, so moving down to it doesn't hide it.
            let zone = NSRect(x: topBarShownFrame.minX, y: topBarShownFrame.minY - 4,
                              width: topBarShownFrame.width, height: screen.frame.maxY - topBarShownFrame.minY + 4)
            let over = zone.contains(mouse)
            if atEdge || (topBarRevealed && over) {
                topBarLeftAt = nil
                if !topBarRevealed {
                    topBarRevealed = true
                    place(panel, shown: topBarShownFrame, hidden: topBarHiddenFrame(topBarShownFrame, screen), visible: true, animated: true)
                }
            } else if topBarRevealed {
                if topBarLeftAt == nil { topBarLeftAt = Date() }
                if let left = topBarLeftAt, Date().timeIntervalSince(left) > hideDelay {
                    topBarRevealed = false
                    topBarLeftAt = nil
                    place(panel, shown: topBarShownFrame, hidden: topBarHiddenFrame(topBarShownFrame, screen), visible: false, animated: true)
                }
            }
        }
    }

    private func layoutWidgets() {
        guard let screen = mainScreen else { return }
        let area = screen.visibleFrame
        var created: [WidgetKind] = []
        var x = area.maxX - 10
        var y = min(area.maxY - 50, screen.frame.maxY - 90)   // start below the glass top bar and island
        for kind in WidgetKind.allCases {
            let size = kind.windowSize
            let on = prefs.isWidgetOn(kind) && !focusHidden

            // Starting spot: stacked down the right side, wrapping into a new column if needed.
            if on && y - size.height < area.minY + 80 {
                x -= size.width - WidgetKind.margin
                y = area.maxY - 50
            }
            let defaultOrigin = NSPoint(x: x - size.width, y: y - size.height)
            if on { y -= size.height - WidgetKind.margin }

            if on {
                if widgets[kind] == nil {
                    let panel = GlassPanel(level: .desktopWidget)
                    panel.allowsKey = (kind == .note)       // the note needs typing
                    panel.isMovableByWindowBackground = true
                    panel.contentView = NSHostingView(rootView: WidgetView(kind: kind))
                    panel.setFrame(NSRect(origin: defaultOrigin, size: size), display: false)
                    // Remember where you dragged it, across restarts.
                    let name = "GlassMacWidget-\(kind.rawValue)"
                    _ = panel.setFrameAutosaveName(name)
                    _ = panel.setFrameUsingName(name)
                    panel.setContentSize(size)
                    keepClearOfTopBar(panel, screen: screen)
                    WidgetGrid.shared.watch(panel)
                    widgets[kind] = panel
                    created.append(kind)
                }
                // Only bring a widget out if it isn't showing already, so changing a setting
                // never pops widgets in front of things.
                if let panel = widgets[kind], !panel.isVisible { panel.orderFrontRegardless() }
            } else if let panel = widgets[kind] {
                removeWidgetPanel(panel)
                widgets[kind] = nil
            }
        }
        separateOverlappingWidgets(new: created, area: area)
    }

    /// Widgets that just opened never land on top of each other (or off the screen):
    /// any that would are moved to the nearest free spot, gliding there.
    private func separateOverlappingWidgets(new: [WidgetKind], area: NSRect) {
        guard !new.isEmpty else { return }
        let m = WidgetKind.margin
        let spacing: CGFloat = 12
        func card(_ f: NSRect) -> NSRect { f.insetBy(dx: m, dy: m) }

        var placed: [NSRect] = widgets.filter { !new.contains($0.key) }.map { card($0.value.frame) }
        for kind in WidgetKind.allCases where new.contains(kind) {
            guard let panel = widgets[kind] else { continue }
            let c = card(panel.frame)
            let onScreen = area.contains(c)
            let clashes = placed.contains { $0.insetBy(dx: -spacing / 2, dy: -spacing / 2).intersects(c) }
            if onScreen && !clashes { placed.append(c); continue }

            // Scan columns from the right edge, top to bottom, for the first free spot.
            var found: NSRect?
            var colRight = area.maxX - 10
            while found == nil && colRight - c.width > area.minX {
                var top = area.maxY - 40
                while top - c.height > area.minY + 60 {
                    let candidate = NSRect(x: colRight - c.width, y: top - c.height, width: c.width, height: c.height)
                    if !placed.contains(where: { $0.insetBy(dx: -spacing / 2, dy: -spacing / 2).intersects(candidate) }) {
                        found = candidate
                        break
                    }
                    top -= 20
                }
                colRight -= 40
            }
            let target = found ?? NSRect(x: area.maxX - 10 - c.width, y: area.maxY - 40 - c.height, width: c.width, height: c.height)
            placed.append(target)
            let frame = target.insetBy(dx: -m, dy: -m)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
            }
        }
    }

    private func removeWidgetPanel(_ panel: GlassPanel) {
        WidgetGrid.shared.unwatch(panel)
        _ = panel.setFrameAutosaveName("")   // free the name so a new panel can use it (saved spot is kept)
        panel.orderOut(nil)
    }

    @objc private func resetWidgets() {
        for (kind, panel) in widgets {
            removeWidgetPanel(panel)
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame GlassMacWidget-\(kind.rawValue)")
        }
        widgets.removeAll()
        layoutWidgets()
    }
}

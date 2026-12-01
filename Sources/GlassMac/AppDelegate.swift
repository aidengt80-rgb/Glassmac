import AppKit
import SwiftUI
import Combine
import QuartzCore
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let prefs = Prefs.shared
    private let dockModel = DockModel()

    private var statusItem: NSStatusItem!
    private var topBar: GlassPanel?
    private var dock: GlassPanel?
    private var widgets: [WidgetKind: GlassPanel] = [:]
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var calendarDropdown: GlassPanel?
    private var dropdownClickMonitor: Any?
    private var focusHotKey: HotKey?
    private var focusHidden = false      // ⌥⌘G "hide everything"
    private var focusItem: NSMenuItem!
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
    private var badgeShown = false

    // Menu items whose tick marks we update
    private var showTopBarItem: NSMenuItem!
    private var autoHideTopBarItem: NSMenuItem!
    private var showDockItem: NSMenuItem!
    private var autoHideDockItem: NSMenuItem!

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = SystemStats.shared   // start the clock / CPU / battery timer
        setupStatusItem()
        refreshAll()

        // Any settings change → update the panels.
        prefs.objectWillChange
            .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refreshAll() }
            .store(in: &cancellables)

        // Dock contents changed → resize the dock window.
        dockModel.objectWillChange
            .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.layoutDock() }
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

        // ⌥⌘G hides or shows everything, from any app.
        focusHotKey = HotKey(keyCode: kVK_ANSI_G, modifiers: cmdKey | optionKey, id: 1) { [weak self] in
            self?.toggleFocus()
        }

        if prefs.glassTint == .wallpaper { WallpaperColors.refresh(prefs) }
        MacTweaks.reapplyIfNeeded()   // keep Apple's Dock tucked away if you chose to hide it

        // Self-updating: check now and then, install quietly, restart.
        Updater.shared.onInstallStarting = { [weak self] in
            self?.showToast("Updating GlassMac… it will restart in a moment ✨")
        }
        Updater.shared.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self = self, self.prefs.glassTint == .wallpaper else { return }
            WallpaperColors.refresh(self.prefs)
        }

        if !prefs.hasLaunchedBefore {
            prefs.hasLaunchedBefore = true
            showWelcome()
        }
    }

    // MARK: Menu bar icon

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "GlassMac")

        let menu = NSMenu()
        menu.addItem(withTitle: "GlassMac Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Welcome & Quick Setup…", action: #selector(showWelcome), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Help & Version \(AppInfo.version)…", action: #selector(openHelp), keyEquivalent: "").target = self
        menu.addItem(.separator())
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
        focusItem.title = focusHidden ? "Show Everything   ⌥⌘G" : "Hide Everything   ⌥⌘G"
    }

    @objc func toggleFocus() {
        focusHidden.toggle()
        closeCalendarDropdown()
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

    // MARK: Calendar dropdown (click the time in the top bar)

    private func toggleCalendarDropdown() {
        if calendarDropdown != nil { closeCalendarDropdown(); return }
        guard let screen = mainScreen else { return }
        let panel = GlassPanel(level: .floating)
        panel.contentView = NSHostingView(rootView: CalendarDropdownView())
        let size = CalendarDropdownView.windowSize
        let barFrame = topBarShownFrame
        let x = min(barFrame.maxX - size.width + 6, screen.frame.maxX - size.width)
        let y = min(barFrame.minY, screen.visibleFrame.maxY) - size.height + 8
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 1
        }
        calendarDropdown = panel
        // Click anywhere else to close it.
        dropdownClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeCalendarDropdown()
        }
    }

    private func closeCalendarDropdown() {
        if let m = dropdownClickMonitor { NSEvent.removeMonitor(m) }
        dropdownClickMonitor = nil
        guard let panel = calendarDropdown else { return }
        calendarDropdown = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func quitAndRestore() {
        MacTweaks.restoreRealDock()
        MacTweaks.setMenuBarAutoHide(false)
        NSApp.terminate(nil)
    }

    // MARK: Panels

    private var mainScreen: NSScreen? { NSScreen.screens.first }

    private func refreshAll() {
        switch prefs.appearanceMode {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        layoutTopBar()
        layoutDock()
        layoutWidgets()
    }

    @objc private func screensChanged() {
        layoutTopBar()
        layoutDock()
        layoutVersionBadge()
    }

    private func layoutTopBar() {
        guard prefs.showTopBar, !focusHidden, let screen = mainScreen else {
            topBar?.orderOut(nil)
            topBar = nil
            return
        }
        if topBar == nil {
            let panel = GlassPanel(level: .floating)
            panel.contentView = NSHostingView(rootView: TopBarView(openSettings: { [weak self] in self?.openSettings() },
                                                                onClockTap: { [weak self] in self?.toggleCalendarDropdown() }))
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
        var x = area.maxX - 10
        var y = area.maxY - 50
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
                    widgets[kind] = panel
                }
                widgets[kind]?.orderFrontRegardless()
            } else if let panel = widgets[kind] {
                removeWidgetPanel(panel)
                widgets[kind] = nil
            }
        }
    }

    private func removeWidgetPanel(_ panel: GlassPanel) {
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

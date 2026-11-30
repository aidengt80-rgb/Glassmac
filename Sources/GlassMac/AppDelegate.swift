import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Prefs.shared
    private let dockModel = DockModel()

    private var statusItem: NSStatusItem!
    private var topBar: GlassPanel?
    private var dock: GlassPanel?
    private var widgets: [WidgetKind: GlassPanel] = [:]
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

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

        if !prefs.hasLaunchedBefore {
            prefs.hasLaunchedBefore = true
            openSettings()
        }
    }

    // MARK: Menu bar icon

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "GlassMac")

        let menu = NSMenu()
        menu.addItem(withTitle: "GlassMac Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit GlassMac", action: #selector(quit), keyEquivalent: "q").target = self
        menu.addItem(withTitle: "Quit and restore Mac's Dock & menu bar", action: #selector(quitAndRestore), keyEquivalent: "").target = self
        statusItem.menu = menu
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 470),
                             styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "GlassMac"
            w.contentViewController = NSHostingController(rootView: SettingsView())
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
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
    }

    private func layoutTopBar() {
        guard prefs.showTopBar, let screen = mainScreen else {
            topBar?.orderOut(nil)
            topBar = nil
            return
        }
        if topBar == nil {
            let panel = GlassPanel(level: .floating)
            panel.contentView = NSHostingView(rootView: TopBarView(openSettings: { [weak self] in self?.openSettings() }))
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
        topBar?.setFrame(frame, display: true)
        topBar?.orderFrontRegardless()
    }

    private func layoutDock() {
        guard prefs.showDock, let screen = mainScreen else {
            dock?.orderOut(nil)
            dock = nil
            return
        }
        if dock == nil {
            let panel = GlassPanel(level: .floating)
            panel.contentView = NSHostingView(rootView: DockView(model: dockModel))
            dock = panel
        }
        let size = DockView.windowSize(prefs: prefs, itemCount: dockModel.itemCount,
                                       hasDivider: !dockModel.others.isEmpty)
        let w = min(size.width, screen.frame.width)
        let frame = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.minY, width: w, height: size.height)
        dock?.setFrame(frame, display: true)
        dock?.orderFrontRegardless()
    }

    private func layoutWidgets() {
        guard let screen = mainScreen else { return }
        let area = screen.visibleFrame
        var x = area.maxX - 10
        var y = area.maxY - 50
        for kind in WidgetKind.allCases {
            let size = kind.windowSize
            let on = prefs.isWidgetOn(kind)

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

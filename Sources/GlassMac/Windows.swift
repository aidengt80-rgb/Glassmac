import SwiftUI
import AppKit
import ApplicationServices

// MARK: - Layouts

/// Where a window can be placed. `unit` is a fraction of the usable screen, measured from the TOP-left.
enum WindowLayout: String, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf, maximize, center
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .maximize: return "Fill Screen"
        case .center: return "Center"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        case .leftThird: return "Left Third"
        case .centerThird: return "Middle Third"
        case .rightThird: return "Right Third"
        case .leftTwoThirds: return "Left Two Thirds"
        case .rightTwoThirds: return "Right Two Thirds"
        }
    }

    /// The keyboard shortcut, shown in Settings (all use ⌃⌥).
    var shortcut: String {
        switch self {
        case .leftHalf: return "⌃⌥←"
        case .rightHalf: return "⌃⌥→"
        case .topHalf: return "⌃⌥↑"
        case .bottomHalf: return "⌃⌥↓"
        case .maximize: return "⌃⌥↩"
        case .center: return "⌃⌥C"
        case .topLeft: return "⌃⌥U"
        case .topRight: return "⌃⌥I"
        case .bottomLeft: return "⌃⌥J"
        case .bottomRight: return "⌃⌥K"
        case .leftThird: return "⌃⌥D"
        case .centerThird: return "⌃⌥F"
        case .rightThird: return "⌃⌥G"
        case .leftTwoThirds: return "⌃⌥E"
        case .rightTwoThirds: return "⌃⌥T"
        }
    }

    var keyCode: Int {
        switch self {
        case .leftHalf: return 0x7B       // ←
        case .rightHalf: return 0x7C      // →
        case .bottomHalf: return 0x7D     // ↓
        case .topHalf: return 0x7E        // ↑
        case .maximize: return 0x24       // Return
        case .center: return 0x08         // C
        case .topLeft: return 0x20        // U
        case .topRight: return 0x22       // I
        case .bottomLeft: return 0x26     // J
        case .bottomRight: return 0x28    // K
        case .leftThird: return 0x02      // D
        case .centerThird: return 0x03    // F
        case .rightThird: return 0x05     // G
        case .leftTwoThirds: return 0x0E  // E
        case .rightTwoThirds: return 0x11 // T
        }
    }

    var unit: CGRect {
        switch self {
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: return CGRect(x: 0.15, y: 0.08, width: 0.7, height: 0.84)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1)
        case .centerThird: return CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .rightThird: return CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 2.0 / 3, height: 1)
        case .rightTwoThirds: return CGRect(x: 1.0 / 3, y: 0, width: 2.0 / 3, height: 1)
        }
    }

    /// The layouts shown in the glass layout picker, in rows.
    static let pickerRows: [[WindowLayout]] = [
        [.leftHalf, .rightHalf, .topHalf, .bottomHalf],
        [.topLeft, .topRight, .bottomLeft, .bottomRight],
        [.leftThird, .centerThird, .rightThird, .leftTwoThirds],
        [.rightTwoThirds, .center, .maximize]
    ]
}

// MARK: - Window manager (uses macOS Accessibility, which you allow once)

struct WindowInfo: Identifiable {
    let id = UUID()
    let element: AXUIElement
    let app: NSRunningApplication
    let title: String
    let minimized: Bool
}

final class WindowManager: ObservableObject {
    static let shared = WindowManager()

    @Published var trusted = AXIsProcessTrusted()
    /// The last app you used that isn't GlassMac (clicking GlassMac's glass doesn't change it).
    private(set) var lastApp: NSRunningApplication?

    private var trustTimer: Timer?

    init() {
        lastApp = NSWorkspace.shared.frontmostApplication
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self?.lastApp = app
        }
        // Notice when you switch the permission on in System Settings.
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            let now = AXIsProcessTrusted()
            if self?.trusted != now { self?.trusted = now }
        }
    }

    // MARK: Permission

    func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        openAccessibilitySettings()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Geometry

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Screen area windows may use: leaves room for the glass top bar and a pinned glass dock, plus a small gap.
    func usableFrame(for screen: NSScreen) -> CGRect {
        let prefs = Prefs.shared
        var f = screen.visibleFrame
        let isMain = screen == NSScreen.screens.first
        if isMain && prefs.showTopBar && prefs.topBarStyle == "full" && !prefs.autoHideTopBar {
            let top = min(f.maxY, screen.frame.maxY - TopBarView.fullHeight)
            f.size.height = top - f.minY
        }
        if isMain && prefs.showDock && !prefs.autoHideDock {
            let dockTop = screen.frame.minY + CGFloat(prefs.dockIconSize) + 40
            if f.minY < dockTop {
                f.size.height -= dockTop - f.minY
                f.origin.y = dockTop
            }
        }
        let gap = CGFloat(prefs.windowGap)
        return f.insetBy(dx: gap / 2, dy: gap / 2)
    }

    /// The target frame (Cocoa coordinates, bottom-left origin) for a layout on a screen.
    func targetFrame(_ layout: WindowLayout, on screen: NSScreen) -> CGRect {
        let area = usableFrame(for: screen)
        let u = layout.unit
        let gap = CGFloat(Prefs.shared.windowGap)
        let rect = CGRect(x: area.minX + u.minX * area.width,
                          y: area.maxY - (u.minY + u.height) * area.height,
                          width: u.width * area.width,
                          height: u.height * area.height)
        return rect.insetBy(dx: gap / 2, dy: gap / 2)
    }

    // MARK: Windows

    func focusedWindow() -> AXUIElement? {
        guard trusted, let app = lastApp ?? NSWorkspace.shared.frontmostApplication else { return nil }
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, 0.3)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let w = value, CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
        return (w as! AXUIElement)
    }

    /// Window frame in Cocoa coordinates.
    func frame(of window: AXUIElement) -> CGRect? {
        var posValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let pv = posValue, let sv = sizeValue,
              CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { return nil }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sv as! AXValue, .cgSize, &size)
        return CGRect(x: pos.x, y: primaryHeight - pos.y - size.height, width: size.width, height: size.height)
    }

    func setFrame(_ window: AXUIElement, _ cocoa: CGRect) {
        var pos = CGPoint(x: cocoa.minX, y: primaryHeight - cocoa.maxY)
        var size = cocoa.size
        guard let posValue = AXValueCreate(.cgPoint, &pos), let sizeValue = AXValueCreate(.cgSize, &size) else { return }
        // Position, size, then position again: some apps clamp the size against the old position.
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
    }

    func screen(for window: AXUIElement) -> NSScreen {
        if let f = frame(of: window) {
            let center = CGPoint(x: f.midX, y: f.midY)
            if let s = NSScreen.screens.first(where: { $0.frame.contains(center) }) { return s }
        }
        return NSScreen.screens.first ?? NSScreen.main!
    }

    /// Moves the window you were last using into a layout. Returns false if not allowed yet.
    @discardableResult
    func apply(_ layout: WindowLayout, to window: AXUIElement? = nil) -> Bool {
        guard trusted else { requestAccess(); return false }
        guard let w = window ?? focusedWindow() else { NSSound.beep(); return false }
        let s = screen(for: w)
        setFrame(w, targetFrame(layout, on: s))
        return true
    }

    /// Every normal window of every app, for the window switcher.
    func allWindows() -> [WindowInfo] {
        guard trusted else { return [] }
        var result: [WindowInfo] = []
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != me {
            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appEl, 0.2)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &value) == .success,
                  let windows = value as? [AXUIElement] else { continue }
            for w in windows {
                if let subrole = stringAttr(w, kAXSubroleAttribute), subrole != (kAXStandardWindowSubrole as String) { continue }
                let title = stringAttr(w, kAXTitleAttribute) ?? ""
                var minValue: CFTypeRef?
                let minimized = AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &minValue) == .success
                    && (minValue as? Bool) == true
                result.append(WindowInfo(element: w, app: app, title: title, minimized: minimized))
            }
        }
        return result
    }

    func focus(_ info: WindowInfo) {
        if info.minimized {
            AXUIElementSetAttributeValue(info.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(info.element, kAXRaiseAction as CFString)
        info.app.activate(options: [.activateIgnoringOtherApps])
    }

    private func stringAttr(_ el: AXUIElement, _ attr: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success else { return nil }
        return value as? String
    }
}

// MARK: - Drag-to-snap (drag a window to an edge or corner)

final class SnapController {
    static let shared = SnapController()

    private var monitors: [Any] = []
    private var window: AXUIElement?
    private var startFrame: CGRect?
    private var dragging = false
    private var lastCheck = Date.distantPast
    private var pending: WindowLayout?
    private var preview: GlassPanel?
    private var previewScreen: NSScreen?

    func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in self?.reset() }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in self?.dragged() }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in self?.released() }) { monitors.append(m) }
    }

    private func reset() {
        window = nil
        startFrame = nil
        dragging = false
        pending = nil
        hidePreview()
    }

    private func dragged() {
        let wm = WindowManager.shared
        guard Prefs.shared.windowSnapping, wm.trusted else { return }
        guard Date().timeIntervalSince(lastCheck) > 0.05 else { return }
        lastCheck = Date()

        if window == nil {
            window = wm.focusedWindow()
            if let w = window { startFrame = wm.frame(of: w) }
            return
        }
        guard let w = window else { return }
        if !dragging {
            // It's a window drag if the window moved but kept its size (not a resize, not a text selection).
            guard let start = startFrame, let now = wm.frame(of: w) else { return }
            let moved = abs(now.minX - start.minX) > 2 || abs(now.minY - start.minY) > 2
            let sameSize = abs(now.width - start.width) < 1 && abs(now.height - start.height) < 1
            if moved && sameSize { dragging = true } else { return }
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) }) else { return }
        let layout = SnapController.layout(at: mouse, in: screen.frame)
        if layout != pending || screen != previewScreen {
            pending = layout
            previewScreen = screen
            if let layout = layout {
                showPreview(wm.targetFrame(layout, on: screen))
            } else {
                hidePreview()
            }
        }
    }

    private func released() {
        defer { reset() }
        guard dragging, let w = window, let layout = pending else { return }
        // Let the app finish its own drag first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            WindowManager.shared.apply(layout, to: w)
        }
    }

    static func layout(at p: CGPoint, in f: CGRect) -> WindowLayout? {
        let edge: CGFloat = 5
        let corner: CGFloat = 80
        let left = p.x <= f.minX + edge
        let right = p.x >= f.maxX - edge
        let top = p.y >= f.maxY - edge
        let nearTop = p.y >= f.maxY - corner
        let nearBottom = p.y <= f.minY + corner
        if left { return nearTop ? .topLeft : (nearBottom ? .bottomLeft : .leftHalf) }
        if right { return nearTop ? .topRight : (nearBottom ? .bottomRight : .rightHalf) }
        if top {
            if p.x <= f.minX + corner { return .topLeft }
            if p.x >= f.maxX - corner { return .topRight }
            return .maximize
        }
        return nil
    }

    private func showPreview(_ frame: CGRect) {
        let panel: GlassPanel
        if let p = preview {
            panel = p
        } else {
            panel = GlassPanel(level: .floating)
            panel.ignoresMouseEvents = true
            panel.contentView = NSHostingView(rootView: SnapPreviewView())
            panel.alphaValue = 0
            panel.setFrame(frame.insetBy(dx: frame.width * 0.1, dy: frame.height * 0.1), display: false)
            preview = panel
        }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = 1
        }
    }

    private func hidePreview() {
        guard let panel = preview else { return }
        preview = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }
}

struct SnapPreviewView: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        GlassBackground(radius: 18)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(prefs.glassTint == .clear ? Color.white.opacity(0.7) : prefs.tintAccent.opacity(0.9), lineWidth: 2))
            .padding(4)
    }
}

// MARK: - Glass layout picker (top bar dropdown)

struct LayoutPickerView: View {
    @ObservedObject var wm = WindowManager.shared
    @ObservedObject var prefs = Prefs.shared
    var onDone: () -> Void
    static let windowSize = CGSize(width: 300 + 44, height: 300 + 44)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "rectangle.split.2x1")
                Text(wm.lastApp?.localizedName.map { "Arrange \($0)" } ?? "Arrange window")
                    .font(.system(size: 13, weight: .bold)).lineLimit(1)
            }
            if wm.trusted {
                VStack(spacing: 10) {
                    ForEach(0..<WindowLayout.pickerRows.count, id: \.self) { r in
                        HStack(spacing: 10) {
                            ForEach(WindowLayout.pickerRows[r]) { layout in
                                LayoutTile(layout: layout) {
                                    wm.apply(layout)
                                    onDone()
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                Text("Tip: drag a window to a screen edge or corner, or use ⌃⌥ + arrow keys.")
                    .font(.system(size: 10)).opacity(0.6)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                PermissionNeededView()
            }
        }
        .padding(18)
        .frame(width: 300, height: 300, alignment: .topLeading)
        .foregroundColor(.primary)
        .liquidGlass(radius: CGFloat(prefs.cornerRadius), shadow: 14)
        .padding(22)
    }
}

struct LayoutTile: View {
    let layout: WindowLayout
    let action: () -> Void
    @State private var hovering = false
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        let u = layout.unit
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.16 : 0.08))
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(prefs.glassTint == .clear ? Color.accentColor : prefs.tintAccent)
                    .opacity(hovering ? 1 : 0.75)
                    .frame(width: max(4, geo.size.width * u.width - 3), height: max(4, geo.size.height * u.height - 3))
                    .offset(x: geo.size.width * u.minX + 1.5, y: geo.size.height * u.minY + 1.5)
            }
            .padding(3)
        }
        .frame(width: 54, height: 36)
        .scaleEffect(hovering ? 1.08 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .help(layout.title + "  " + layout.shortcut)
    }
}

struct PermissionNeededView: View {
    @ObservedObject var wm = WindowManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GlassMac needs permission to move windows.")
                .font(.system(size: 12, weight: .semibold))
            Text("Click below, then switch GlassMac on in Privacy & Security → Accessibility. If it's already on, switch it off and on again (needed after each update).")
                .font(.system(size: 11)).opacity(0.75)
                .fixedSize(horizontal: false, vertical: true)
            Button("Allow window control") { wm.requestAccess() }
                .buttonStyle(GlassButtonStyle(prominent: true))
        }
    }
}

// MARK: - Window switcher (top bar dropdown, or ⌃⌥W)

struct WindowSwitcherView: View {
    @ObservedObject var wm = WindowManager.shared
    @ObservedObject var prefs = Prefs.shared
    var onDone: () -> Void
    @State private var windows: [WindowInfo] = []
    static let windowSize = CGSize(width: 340 + 44, height: 420 + 44)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "macwindow.on.rectangle")
                Text("Windows").font(.system(size: 13, weight: .bold))
                Spacer()
                Text("\(windows.count)").font(.system(size: 11, weight: .semibold, design: .rounded)).opacity(0.6)
            }
            if !wm.trusted {
                PermissionNeededView()
                Spacer()
            } else if windows.isEmpty {
                Spacer()
                Text("No open windows").opacity(0.6).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(windows) { w in
                            WindowRow(info: w) {
                                wm.focus(w)
                                onDone()
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 340, height: 420, alignment: .topLeading)
        .foregroundColor(.primary)
        .liquidGlass(radius: CGFloat(prefs.cornerRadius), shadow: 14)
        .padding(22)
        .onAppear { windows = wm.allWindows() }
    }
}

struct WindowRow: View {
    let info: WindowInfo
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: info.app.icon ?? NSImage())
                .resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.title.isEmpty ? (info.app.localizedName ?? "Window") : info.title)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(info.app.localizedName ?? "")
                    .font(.system(size: 10)).opacity(0.6).lineLimit(1)
            }
            Spacer(minLength: 0)
            if info.minimized {
                Image(systemName: "minus.rectangle").font(.system(size: 11)).opacity(0.6).help("Minimized")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(hovering ? 0.14 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
    }
}

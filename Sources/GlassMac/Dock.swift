import SwiftUI
import AppKit
import Combine

struct DockApp: Identifiable {
    enum Kind { case app, folder, trash, launcher }
    var kind: Kind = .app
    let bundleID: String
    let url: URL
    let name: String
    let icon: NSImage
    let isRunning: Bool
    let isPinned: Bool
    var id: String { bundleID }
}

/// Keeps track of pinned apps and running apps for the glass dock.
final class DockModel: ObservableObject {
    @Published var pinned: [DockApp] = []
    @Published var others: [DockApp] = []
    @Published var folders: [DockApp] = []   // Downloads + Trash

    /// Set by the app: opens the glass app launcher.
    static var openLauncher: (() -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var cancellable: AnyCancellable?

    init() {
        let nc = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification]
        for name in names {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reload()
            })
        }
        cancellable = Prefs.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.reload() }
        }
        reload()
    }

    var itemCount: Int { pinned.count + others.count + folders.count }
    var dividerCount: Int { (others.isEmpty ? 0 : 1) + (folders.isEmpty ? 0 : 1) }

    func reload() {
        let ws = NSWorkspace.shared
        let prefs = Prefs.shared
        let running = ws.runningApplications.filter { $0.activationPolicy == .regular }
        let runningIDs = Set(running.compactMap { $0.bundleIdentifier })

        var list: [DockApp] = []
        if prefs.dockLauncherButton {
            list.append(DockApp(kind: .launcher, bundleID: "glassmac:launcher", url: URL(fileURLWithPath: "/Applications"),
                                name: "Apps", icon: DockModel.launcherIcon, isRunning: false, isPinned: true))
        }
        for id in prefs.pinnedApps {
            guard let url = ws.urlForApplication(withBundleIdentifier: id) else { continue }
            list.append(DockApp(bundleID: id, url: url,
                                name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                                icon: ws.icon(forFile: url.path),
                                isRunning: runningIDs.contains(id), isPinned: true))
        }

        var extra: [DockApp] = []
        if prefs.showRunningApps {
            var seen = Set(prefs.pinnedApps)
            for app in running {
                guard let id = app.bundleIdentifier, let url = app.bundleURL,
                      id != Bundle.main.bundleIdentifier, !seen.contains(id) else { continue }
                seen.insert(id)
                extra.append(DockApp(bundleID: id, url: url,
                                     name: app.localizedName ?? id,
                                     icon: app.icon ?? ws.icon(forFile: url.path),
                                     isRunning: true, isPinned: false))
            }
        }

        // Only publish when something actually changed, to avoid flicker.
        if list.map({ "\($0.id)\($0.isRunning)" }) != pinned.map({ "\($0.id)\($0.isRunning)" }) { pinned = list }
        if extra.map({ $0.id }) != others.map({ $0.id }) { others = extra }

        var places: [DockApp] = []
        if prefs.showDockFolders {
            if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                places.append(DockApp(kind: .folder, bundleID: "folder:downloads", url: downloads, name: "Downloads",
                                      icon: ws.icon(forFile: downloads.path), isRunning: false, isPinned: true))
            }
            let trash = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")
            let items = (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []
            let full = items.contains { $0 != ".DS_Store" }
            let trashIcon = NSImage(named: full ? NSImage.trashFullName : NSImage.trashEmptyName) ?? ws.icon(forFile: trash.path)
            places.append(DockApp(kind: .trash, bundleID: full ? "trash:full" : "trash:empty", url: trash, name: "Trash",
                                  icon: trashIcon, isRunning: false, isPinned: true))
        }
        if places.map({ $0.id }) != folders.map({ $0.id }) { folders = places }
    }

    func open(_ app: DockApp) {
        if app.kind == .launcher {
            DockModel.openLauncher?()
            return
        }
        if app.kind != .app {
            NSWorkspace.shared.open(app.url)
            return
        }
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    func quit(_ app: DockApp) {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).forEach { $0.terminate() }
    }

    func pin(_ app: DockApp) {
        if !Prefs.shared.pinnedApps.contains(app.bundleID) { Prefs.shared.pinnedApps.append(app.bundleID) }
    }

    func emptyTrash() {
        MacTweaks.run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty trash"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.reload() }
    }

    func unpin(_ app: DockApp) {
        Prefs.shared.pinnedApps.removeAll { $0 == app.bundleID }
    }

    /// A glassy blue-to-purple tile with a 3×3 grid of dots, drawn once.
    static let launcherIcon: NSImage = {
        let size = NSSize(width: 256, height: 256)
        return NSImage(size: size, flipped: false) { rect in
            let tile = rect.insetBy(dx: 20, dy: 20)
            let path = NSBezierPath(roundedRect: tile, xRadius: 56, yRadius: 56)
            let gradient = NSGradient(colors: [NSColor(red: 0.35, green: 0.55, blue: 1.0, alpha: 1),
                                               NSColor(red: 0.70, green: 0.40, blue: 1.0, alpha: 1)])
            gradient?.draw(in: path, angle: -60)
            // Soft glass shine on the top half.
            let shine = NSBezierPath(roundedRect: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2),
                                     xRadius: 56, yRadius: 56)
            NSColor.white.withAlphaComponent(0.16).setFill()
            shine.fill()
            NSColor.white.withAlphaComponent(0.95).setFill()
            let dot: CGFloat = 34, gap: CGFloat = 22
            let total = dot * 3 + gap * 2
            let ox = tile.midX - total / 2, oy = tile.midY - total / 2
            for r in 0..<3 {
                for c in 0..<3 {
                    let step: CGFloat = dot + gap
                    let dx: CGFloat = ox + CGFloat(c) * step
                    let dy: CGFloat = oy + CGFloat(r) * step
                    let d = NSRect(x: dx, y: dy, width: dot, height: dot)
                    NSBezierPath(roundedRect: d, xRadius: 10, yRadius: 10).fill()
                }
            }
            return true
        }
    }()
}

struct DockView: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var model: DockModel

    static let magnification: CGFloat = 1.45

    var body: some View {
        let size = CGFloat(prefs.dockIconSize)
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(model.pinned) { app in
                    DockIcon(app: app, model: model)
                }
                if !model.others.isEmpty {
                    Rectangle()
                        .fill(Color.primary.opacity(0.25))
                        .frame(width: 1, height: size * 0.75)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 10)
                }
                ForEach(model.others) { app in
                    DockIcon(app: app, model: model)
                }
                if !model.folders.isEmpty {
                    Rectangle()
                        .fill(Color.primary.opacity(0.25))
                        .frame(width: 1, height: size * 0.75)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 10)
                }
                ForEach(model.folders) { app in
                    DockIcon(app: app, model: model)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
            .background(
                GlassBackground(radius: min(34, size * 0.55))
                    .frame(height: size + 22)
                    .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)
                    .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8),
                alignment: .bottom
            )
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// How big the dock window must be to fit everything (including a magnified icon and its label).
    static func windowSize(prefs: Prefs, itemCount: Int, dividers: Int) -> CGSize {
        let size = CGFloat(prefs.dockIconSize)
        let width = CGFloat(itemCount) * (size + 8) + 24
            + CGFloat(dividers) * 17
            + (prefs.dockMagnify ? size * (magnification - 1) : 0)
            + 60   // shadow room
        let height = size * (prefs.dockMagnify ? magnification : 1) + 90   // room for the label and launch bounce
        return CGSize(width: width, height: height)
    }
}

struct DockIcon: View {
    let app: DockApp
    @ObservedObject var model: DockModel
    @ObservedObject var prefs = Prefs.shared
    @State private var hovering = false
    @State private var bounce: CGFloat = 0

    var body: some View {
        let size = CGFloat(prefs.dockIconSize)
        let scale: CGFloat = (prefs.dockMagnify && hovering) ? DockView.magnification : 1
        return VStack(spacing: 3) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size * scale, height: size * scale)
                .offset(y: bounce)
                .shadow(color: Color.black.opacity(hovering ? 0.25 : 0.12), radius: hovering ? 8 : 3, x: 0, y: hovering ? 4 : 1)
            Circle()
                .fill(Color.primary.opacity(app.isRunning ? 0.85 : 0))
                .frame(width: 4, height: 4)
        }
        .padding(.top, 6)
        .overlay(
            Text(app.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(GlassBackground(radius: 10))
                .offset(y: -30)
                .opacity(hovering ? 1 : 0),
            alignment: .top
        )
        .animation(.spring(response: 0.28, dampingFraction: 0.65), value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            if app.kind == .app && !app.isRunning { launchBounce() }
            model.open(app)
        }
        .contextMenu {
            if app.kind == .trash {
                Button("Open Trash") { model.open(app) }
                Button("Empty Trash") { model.emptyTrash() }
            } else if app.kind == .launcher {
                Button("Open Apps") { model.open(app) }
                Button("Hide this button") { prefs.dockLauncherButton = false }
            } else if app.kind == .folder {
                Button("Open \(app.name)") { model.open(app) }
            } else {
                if app.isPinned {
                    Button("Remove from Dock") { model.unpin(app) }
                } else {
                    Button("Keep in Dock") { model.pin(app) }
                }
                if app.isRunning {
                    Button("Quit") { model.quit(app) }
                }
            }
        }
    }

    /// Two happy hops while an app opens, like the classic Dock.
    private func launchBounce() {
        let hop: CGFloat = -CGFloat(prefs.dockIconSize) * 0.35
        for i in 0..<2 {
            let start = Double(i) * 0.5
            DispatchQueue.main.asyncAfter(deadline: .now() + start) {
                withAnimation(.easeOut(duration: 0.2)) { bounce = hop }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + start + 0.2) {
                withAnimation(.interpolatingSpring(stiffness: 260, damping: 12)) { bounce = 0 }
            }
        }
    }
}

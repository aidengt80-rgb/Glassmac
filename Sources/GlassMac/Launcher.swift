import SwiftUI
import AppKit

// MARK: - Search field that also handles ↑ ↓ ← → Return and Esc

struct KeySearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onMove: (Int, Int) -> Void = { _, _ in }   // (dx, dy)
    var onSubmit: () -> Void = {}
    var onCancel: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let f = NSSearchField()
        f.placeholderString = placeholder
        f.delegate = context.coordinator
        f.focusRingType = .none
        f.font = NSFont.systemFont(ofSize: 18, weight: .regular)
        f.isBordered = false
        f.drawsBackground = false
        f.sendsSearchStringImmediately = true
        DispatchQueue.main.async { f.window?.makeFirstResponder(f) }
        return f
    }

    func updateNSView(_ f: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: KeySearchField
        init(_ p: KeySearchField) { parent = p }

        func controlTextDidChange(_ obj: Notification) {
            if let f = obj.object as? NSSearchField { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.moveUp(_:)): parent.onMove(0, -1); return true
            case #selector(NSResponder.moveDown(_:)): parent.onMove(0, 1); return true
            case #selector(NSResponder.moveLeft(_:)):
                if parent.text.isEmpty { parent.onMove(-1, 0); return true }
                return false
            case #selector(NSResponder.moveRight(_:)):
                if parent.text.isEmpty { parent.onMove(1, 0); return true }
                return false
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit(); return true
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel(); return true
            default: return false
            }
        }
    }
}

// MARK: - App catalog

struct AppEntry: Identifiable {
    let url: URL
    let name: String
    var id: String { url.path }
}

enum AppCatalog {
    private static var iconCache: [String: NSImage] = [:]

    static func load() -> [AppEntry] {
        let fm = FileManager.default
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     NSHomeDirectory() + "/Applications"]
        var seen = Set<String>()
        var apps: [AppEntry] = []
        func add(_ url: URL) {
            let name = fm.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            guard !seen.contains(name) else { return }
            seen.insert(name)
            apps.append(AppEntry(url: url, name: name))
        }
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items where !item.hasPrefix(".") {
                let url = URL(fileURLWithPath: root).appendingPathComponent(item)
                if item.hasSuffix(".app") {
                    add(url)
                } else if let sub = try? fm.contentsOfDirectory(atPath: url.path) {
                    // One level of folders (e.g. "Microsoft Office", "Utilities")
                    for s in sub where s.hasSuffix(".app") { add(url.appendingPathComponent(s)) }
                }
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func icon(_ app: AppEntry) -> NSImage {
        if let i = iconCache[app.id] { return i }
        let i = NSWorkspace.shared.icon(forFile: app.url.path)
        iconCache[app.id] = i
        return i
    }

    /// Simple fuzzy match: every typed letter appears in order. Names that start with the text rank first.
    static func filter(_ apps: [AppEntry], _ q: String) -> [AppEntry] {
        let query = q.lowercased().trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return apps }
        func score(_ name: String) -> Int? {
            let n = name.lowercased()
            if n.hasPrefix(query) { return 0 }
            if n.contains(" " + query) { return 1 }
            if n.contains(query) { return 2 }
            var idx = n.startIndex
            for ch in query {
                guard let f = n[idx...].firstIndex(of: ch) else { return nil }
                idx = n.index(after: f)
            }
            return 3
        }
        var scored: [(app: AppEntry, rank: Int)] = []
        for a in apps {
            if let r = score(a.name) { scored.append((app: a, rank: r)) }
        }
        scored.sort { (x: (app: AppEntry, rank: Int), y: (app: AppEntry, rank: Int)) -> Bool in
            if x.rank != y.rank { return x.rank < y.rank }
            return x.app.name < y.app.name
        }
        var result: [AppEntry] = []
        for item in scored { result.append(item.app) }
        return result
    }
}

// MARK: - Launcher (Launchpad replacement)

struct LauncherView: View {
    @ObservedObject var prefs = Prefs.shared
    var onClose: () -> Void

    @State private var apps: [AppEntry] = []
    @State private var query = ""
    @State private var selection = 0
    @State private var appeared = false

    static let columns = 7
    static let gridWidth: CGFloat = 7 * 136 + 20

    private var results: [AppEntry] { AppCatalog.filter(apps, query) }

    private var backdropGradient: Gradient {
        let first: Color = prefs.tintColors[0].opacity(0.25)
        let last: Color = prefs.tintColors[1].opacity(0.2)
        return Gradient(colors: [first, Color.clear, last])
    }

    var body: some View {
        ZStack {
            // Tap outside the grid to close.
            VisualEffect(material: .fullScreenUI)
                .overlay(Color.black.opacity(0.25))
                .overlay(LinearGradient(gradient: backdropGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                .onTapGesture { onClose() }

            VStack(spacing: 26) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).opacity(0.7)
                    KeySearchField(text: $query, placeholder: "Search apps",
                                   onMove: move, onSubmit: launchSelected, onCancel: onClose)
                        .frame(height: 26)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .frame(width: 420)
                .liquidGlass(radius: 22, shadow: 8)

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(118), spacing: 18), count: LauncherView.columns), spacing: 24) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { i, app in
                                LauncherIcon(app: app, selected: i == selection, index: i, appeared: appeared) {
                                    launch(app)
                                }
                                .id(i)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    .onChange(of: selection) { s in
                        withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(s, anchor: .center) }
                    }
                }
                .frame(maxWidth: LauncherView.gridWidth)
            }
            .padding(.top, 70)
            .padding(.bottom, 50)
            .foregroundColor(.white)
            .scaleEffect(appeared ? 1 : 1.06)
            .opacity(appeared ? 1 : 0)
        }
        .colorScheme(.dark)
        .onAppear {
            apps = AppCatalog.load()
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { appeared = true }
        }
        .onChange(of: query) { _ in selection = 0 }
    }

    private func move(_ dx: Int, _ dy: Int) {
        let n = results.count
        guard n > 0 else { return }
        selection = max(0, min(n - 1, selection + dx + dy * LauncherView.columns))
    }

    private func launchSelected() {
        let r = results
        guard !r.isEmpty else { return }
        launch(r[min(selection, r.count - 1)])
    }

    private func launch(_ app: AppEntry) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        onClose()
    }
}

struct LauncherIcon: View {
    let app: AppEntry
    let selected: Bool
    let index: Int
    let appeared: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: AppCatalog.icon(app))
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)
                .shadow(color: Color.black.opacity(0.3), radius: hovering ? 10 : 5, x: 0, y: hovering ? 6 : 3)
            Text(app.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .frame(width: 110)
        }
        .padding(8)
        .background(
            Group {
                if selected { GlassBackground(radius: 18) }
            }
        )
        .scaleEffect(hovering ? 1.08 : 1)
        // Icons float in one after another, like Launchpad.
        .offset(y: appeared ? 0 : 18)
        .opacity(appeared ? 1 : 0)
        .animation(.spring(response: 0.5, dampingFraction: 0.75).delay(Double(min(index, 28)) * 0.012), value: appeared)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
    }
}

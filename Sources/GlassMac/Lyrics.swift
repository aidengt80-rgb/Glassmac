import AppKit
import SwiftUI

// MARK: - Synced lyrics (from LRCLIB, a free open lyrics library: lrclib.net)

struct LyricLine: Equatable {
    let time: Double
    let text: String
}

/// Finds time-synced lyrics for the song that's playing and keeps track of the current line.
/// Apple Music doesn't share its lyrics with other apps, so they come from LRCLIB (no account or key).
final class Lyrics: ObservableObject {
    static let shared = Lyrics()

    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var index: Int = -1
    @Published private(set) var status: String = ""

    private var timer: Timer?
    private var users: Set<String> = []
    private var key = ""
    private var cache: [String: [LyricLine]] = [:]
    private var task: URLSessionDataTask?

    /// Each place that shows lyrics turns this on while it's visible ("vinyl", "desktop").
    func use(_ who: String, _ on: Bool) {
        if on { users.insert(who) } else { users.remove(who) }
        if users.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            tick()
        }
    }

    var current: String {
        guard index >= 0, index < lines.count else { return "" }
        return lines[index].text
    }

    private func tick() {
        let media = MediaController.shared
        let k: String = media.hasTrack ? (media.title + "|" + media.artist) : ""
        if k != key {
            key = k
            index = -1
            lines = []
            if !k.isEmpty { load(k) } else { status = "" }
        }
        guard !lines.isEmpty else { return }
        // A quarter of a second early, so the line lands as it's sung.
        let t: Double = media.livePosition + 0.25
        var i: Int = -1
        for (n, l) in lines.enumerated() {
            if l.time <= t { i = n } else { break }
        }
        if i != index {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) { index = i }
        }
    }

    private func load(_ k: String) {
        if let cached = cache[k] {
            lines = cached
            status = cached.isEmpty ? "No synced lyrics for this song" : ""
            return
        }
        status = "Looking for lyrics…"
        task?.cancel()
        let media = MediaController.shared
        var c = URLComponents(string: "https://lrclib.net/api/get")
        var q: [URLQueryItem] = [URLQueryItem(name: "track_name", value: media.title),
                                 URLQueryItem(name: "artist_name", value: media.artist)]
        if !media.album.isEmpty { q.append(URLQueryItem(name: "album_name", value: media.album)) }
        if media.duration > 0 { q.append(URLQueryItem(name: "duration", value: String(Int(media.duration.rounded())))) }
        c?.queryItems = q
        guard let url = c?.url else { return }
        fetch(url) { [weak self] found in
            guard let self = self, self.key == k else { return }
            if let f = found, !f.isEmpty {
                self.finish(k, f)
            } else {
                self.search(k, title: media.title, artist: media.artist)
            }
        }
    }

    /// The exact lookup missed (often a slightly different album or length): try a search instead.
    private func search(_ k: String, title: String, artist: String) {
        var c = URLComponents(string: "https://lrclib.net/api/search")
        c?.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        guard let url = c?.url else { return }
        var req = URLRequest(url: url)
        req.setValue("GlassMac", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        task = URLSession.shared.dataTask(with: req) { data, _, _ in
            var found: [LyricLine] = []
            if let d = data, let arr = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] {
                for item in arr {
                    if let synced = item["syncedLyrics"] as? String {
                        found = Lyrics.parse(synced)
                        if !found.isEmpty { break }
                    }
                }
            }
            DispatchQueue.main.async {
                guard self.key == k else { return }
                self.finish(k, found)
            }
        }
        task?.resume()
    }

    private func fetch(_ url: URL, done: @escaping ([LyricLine]?) -> Void) {
        var req = URLRequest(url: url)
        req.setValue("GlassMac", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        task = URLSession.shared.dataTask(with: req) { data, _, _ in
            var found: [LyricLine]?
            if let d = data, let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                if let synced = obj["syncedLyrics"] as? String { found = Lyrics.parse(synced) }
                if (obj["instrumental"] as? Bool) == true { found = [LyricLine(time: 0, text: "♪  Instrumental  ♪")] }
            }
            DispatchQueue.main.async { done(found) }
        }
        task?.resume()
    }

    private func finish(_ k: String, _ found: [LyricLine]) {
        cache[k] = found
        withAnimation(.easeInOut(duration: 0.5)) {
            lines = found
            status = found.isEmpty ? "No synced lyrics for this song" : ""
        }
    }

    /// Reads LRC text: "[01:23.45] a line". A line can carry several times.
    static func parse(_ lrc: String) -> [LyricLine] {
        guard let re = try? NSRegularExpression(pattern: "\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]") else { return [] }
        var out: [LyricLine] = []
        for raw in lrc.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = re.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let textStart: Int = last.range.location + last.range.length
            var text: String = ns.substring(from: textStart).trimmingCharacters(in: .whitespaces)
            if text.isEmpty { text = "♪" }
            for m in matches {
                let mins: Double = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let secs: Double = Double(ns.substring(with: m.range(at: 2))) ?? 0
                out.append(LyricLine(time: mins * 60 + secs, text: text))
            }
        }
        out.sort { $0.time < $1.time }
        return out
    }
}

// MARK: - How lyrics look

/// Lyrics that roll up line by line: the sung line big and glowing in the album's light, the
/// next ones waiting below, the last one drifting away above.
struct LyricsView: View {
    @ObservedObject var lyrics = Lyrics.shared
    @ObservedObject var theme = AlbumTheme.shared
    @ObservedObject var prefs = Prefs.shared
    var size: CGFloat = 40
    var align: HorizontalAlignment = .leading
    var width: CGFloat = 560
    var who: String = "vinyl"

    var body: some View {
        let shown: [Int] = visible()
        return VStack(alignment: align, spacing: size * 0.42) {
            if lyrics.lines.isEmpty {
                if !lyrics.status.isEmpty {
                    Text(lyrics.status)
                        .font(.system(size: size * 0.38, weight: .medium, design: .rounded))
                        .foregroundColor(theme.light.opacity(0.45))
                }
            } else {
                ForEach(shown, id: \.self) { i in
                    LyricRow(text: lyrics.lines[i].text, offset: i - lyrics.index, size: size,
                             align: align, light: theme.light, glow: theme.accent)
                }
            }
        }
        .frame(width: width, alignment: Alignment(horizontal: align, vertical: .center))
        .onAppear { lyrics.use(who, true) }
        .onDisappear { lyrics.use(who, false) }
    }

    private func visible() -> [Int] {
        guard !lyrics.lines.isEmpty else { return [] }
        let c: Int = max(0, lyrics.index)
        let lo: Int = max(0, c - 1)
        let hi: Int = min(lyrics.lines.count - 1, c + 2)
        guard lo <= hi else { return [] }
        return Array(lo...hi)
    }
}

struct LyricRow: View {
    let text: String
    let offset: Int        // 0 = being sung, -1 = just sung, 1, 2 = coming up
    let size: CGFloat
    let align: HorizontalAlignment
    let light: Color
    let glow: Color

    var body: some View {
        let now: Bool = offset == 0
        let opacity: Double = now ? 1 : (offset < 0 ? 0.22 : (offset == 1 ? 0.42 : 0.2))
        let anchor: UnitPoint = align == .leading ? .leading : (align == .trailing ? .trailing : .center)
        let textAlign: TextAlignment = align == .leading ? .leading : (align == .trailing ? .trailing : .center)
        return Text(text)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .multilineTextAlignment(textAlign)
            .lineLimit(3)
            .foregroundColor(light)
            .shadow(color: glow.opacity(now ? 0.75 : 0), radius: size * 0.45, x: 0, y: 0)
            .shadow(color: Color.black.opacity(0.35), radius: 3, x: 0, y: 2)
            .opacity(opacity)
            .blur(radius: now ? 0 : 1.2)
            .scaleEffect(now ? 1 : 0.74, anchor: anchor)
            .transition(.asymmetric(insertion: AnyTransition.opacity.combined(with: .move(edge: .bottom)),
                                    removal: AnyTransition.opacity.combined(with: .move(edge: .top))))
    }
}

// MARK: - Lyrics on the desktop

/// Lyrics on your wallpaper: under your windows and desktop icons, clicks go straight through.
final class DesktopLyrics {
    static let shared = DesktopLyrics()
    private var panel: GlassPanel?

    func setEnabled(_ on: Bool) {
        if on { show() } else { hide() }
    }

    private func show() {
        guard panel == nil, let screen = NSScreen.screens.first else { return }
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        let p = GlassPanel(level: level)
        p.ignoresMouseEvents = true
        p.contentView = NSHostingView(rootView: DesktopLyricsView())
        p.setFrame(screen.frame, display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        panel = p
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.8
            p.animator().alphaValue = 1
        }
    }

    private func hide() {
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            p.animator().alphaValue = 0
        }, completionHandler: { p.orderOut(nil) })
    }
}

struct DesktopLyricsView: View {
    @ObservedObject var media = MediaController.shared
    @ObservedObject var vinyl = VinylMode.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Vinyl Mode shows its own lyrics, so these step aside.
                if media.hasTrack && !vinyl.isOn {
                    VStack(spacing: 10) {
                        LyricsView(size: CGFloat(46 * prefs.lyricsSize), align: .center,
                                   width: min(geo.size.width * 0.8, 1100), who: "desktop")
                        Text(media.title + "  ·  " + media.artist)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(Color.white.opacity(0.5))
                            .shadow(color: Color.black.opacity(0.4), radius: 3, x: 0, y: 1)
                    }
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.62)
                    .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.6), value: media.hasTrack)
        }
    }
}

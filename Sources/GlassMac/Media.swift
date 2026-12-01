import SwiftUI
import AppKit
import Combine

// MARK: - Media engine (Apple Music + Spotify)

/// Talks to Apple Music and Spotify with AppleScript: reads what's playing and controls playback.
/// macOS asks once per app ("GlassMac wants to control Music") — click OK.
/// It only talks to a player that is already open, so it never launches Music by itself.
final class MediaController: ObservableObject {
    static let shared = MediaController()

    enum Player: String {
        case music = "Music", spotify = "Spotify"
        var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
        var symbol: String { self == .music ? "music.note" : "dot.radiowaves.left.and.right" }
    }

    @Published var player: Player?
    @Published var isPlaying = false
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var duration: Double = 0
    @Published var position: Double = 0 { didSet { positionStamp = Date() } }
    private(set) var positionStamp = Date()
    /// The playback position right now, filled in between the once-a-second polls.
    var livePosition: Double {
        guard isPlaying else { return position }
        return min(max(duration, position), position + Date().timeIntervalSince(positionStamp))
    }
    @Published var volume: Double = 50
    @Published var shuffle = false
    @Published var artwork: NSImage?
    @Published var artworkColors: [Color] = []
    @Published var permissionProblem = false

    var hasTrack: Bool { player != nil && !title.isEmpty }

    private var timer: Timer?
    private var trackID = ""
    private var lastPoll = Date()

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.tick() }
        poll()
    }

    // MARK: Reading

    private func tick() {
        // Move the progress bar smoothly between polls.
        if isPlaying, duration > 0 { position = min(duration, position + Date().timeIntervalSince(lastPoll)) }
        lastPoll = Date()
        poll()
    }

    private func isRunning(_ p: Player) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).isEmpty
    }

    func poll() {
        guard Prefs.shared.mediaEnabled else { clear(); return }
        let candidates = [Player.music, Player.spotify].filter { isRunning($0) }
        guard !candidates.isEmpty else { clear(); return }

        // Prefer whichever app is actually playing.
        var best: (Player, [String])?
        for p in candidates {
            guard let info = readInfo(p) else { continue }
            if info.first == "playing" { best = (p, info); break }
            if best == nil { best = (p, info) }
        }
        guard let (p, info) = best, info.count >= 10 else { clear(); return }

        player = p
        isPlaying = info[0] == "playing"
        title = info[1]; artist = info[2]; album = info[3]
        position = MediaController.number(info[4])
        duration = MediaController.number(info[5]) / (p == .spotify ? 1000 : 1)
        let id = info[6]
        volume = MediaController.number(info[7])
        shuffle = info[8] == "true"
        if id != trackID {
            trackID = id
            loadArtwork(p, urlString: info[9])
        }
    }

    private func clear() {
        if player != nil { player = nil }
        if !title.isEmpty { title = ""; artist = ""; album = "" }
        isPlaying = false
        trackID = ""
        if artwork != nil { artwork = nil; artworkColors = [] }
    }

    /// state, name, artist, album, position, duration, id, volume, shuffle, artworkURL
    private func readInfo(_ p: Player) -> [String]? {
        let app = p.rawValue
        let shuffleExpr = p == .music ? "shuffle enabled" : "shuffling"
        let artExpr = p == .spotify ? "artwork url of t" : "\"\""
        let script = """
        tell application "\(app)"
            if player state is stopped then return "stopped"
            set t to current track
            set sep to "\u{1F}"
            return (player state as string) & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & (player position as string) & sep & (duration of t as string) & sep & (id of t as string) & sep & (sound volume as string) & sep & (\(shuffleExpr) as string) & sep & (\(artExpr))
        end tell
        """
        guard let out = run(script) else { return nil }
        if out == "stopped" { return nil }
        return out.components(separatedBy: "\u{1F}")
    }

    private func loadArtwork(_ p: Player, urlString: String) {
        artwork = nil
        artworkColors = []
        if p == .music {
            let script = "tell application \"Music\" to get raw data of artwork 1 of current track"
            if let desc = runDescriptor(script), let image = NSImage(data: desc.data) { setArtwork(image) }
        } else if let url = URL(string: urlString), url.scheme == "https" {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data = data, let image = NSImage(data: data) else { return }
                DispatchQueue.main.async { self.setArtwork(image) }
            }.resume()
        }
    }

    private func setArtwork(_ image: NSImage) {
        artwork = image
        artworkColors = MediaController.dominantColors(image)
    }

    // MARK: Controls

    func playPause() { send("playpause"); isPlaying.toggle() }
    func next() { send("next track"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() } }
    func previous() { send("previous track"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() } }

    func seek(to seconds: Double) {
        position = seconds
        send("set player position to \(Int(seconds))")
    }

    func setVolume(_ v: Double) {
        volume = v
        send("set sound volume to \(Int(v))")
    }

    func toggleShuffle() {
        guard let p = player else { return }
        shuffle.toggle()
        send(p == .music ? "set shuffle enabled to \(shuffle)" : "set shuffling to \(shuffle)")
    }

    func openPlayer() {
        let p = player ?? .music
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: p.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    private func send(_ command: String) {
        guard let p = player else { return }
        _ = run("tell application \"\(p.rawValue)\" to \(command)")
    }

    // MARK: Helpers

    private func run(_ source: String) -> String? {
        runDescriptor(source)?.stringValue
    }

    private func runDescriptor(_ source: String) -> NSAppleEventDescriptor? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error = error {
            // -1743 = the user hasn't allowed GlassMac to control this app (System Settings → Privacy → Automation)
            if (error[NSAppleScript.errorNumber] as? Int) == -1743 { permissionProblem = true }
            return nil
        }
        permissionProblem = false
        return result
    }

    static func number(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    static func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Two rich colours from the album art (top-left and bottom-right), for the glass tint.
    static func dominantColors(_ image: NSImage) -> [Color] {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return [] }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        image.draw(in: NSRect(x: 0, y: 0, width: 2, height: 2), from: .zero, operation: .copy, fraction: 1)
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        var colors: [Color] = []
        for (x, y) in [(0, 0), (1, 1)] {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let rich = NSColor(deviceHue: h, saturation: min(1, s * 1.3 + 0.1), brightness: min(1, max(0.45, b)), alpha: 1)
            colors.append(Color(red: Double(rich.redComponent), green: Double(rich.greenComponent), blue: Double(rich.blueComponent)))
        }
        return colors
    }
}

// MARK: - Shared pieces

struct ArtworkView: View {
    @ObservedObject var media = MediaController.shared
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        ZStack {
            if let art = media.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(gradient: Gradient(colors: [Color.pink.opacity(0.8), Color.purple.opacity(0.8)]),
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(GlassBackground.rimGradient, lineWidth: 0.8))
        .shadow(color: (media.artworkColors.first ?? Color.black).opacity(0.5), radius: size * 0.12, x: 0, y: size * 0.05)
    }
}

/// Glass progress bar you can click or drag to jump around in the song.
struct Scrubber: View {
    @ObservedObject var media = MediaController.shared
    @State private var dragValue: Double?
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let fraction = media.duration > 0 ? CGFloat((dragValue ?? media.position) / media.duration) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.18))
                    Capsule().fill(Color.primary.opacity(0.85))
                        .frame(width: max(0, min(geo.size.width, geo.size.width * fraction)))
                }
                .frame(height: hovering || dragValue != nil ? 7 : 4)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let f = max(0, min(1, v.location.x / max(1, geo.size.width)))
                        dragValue = Double(f) * media.duration
                    }
                    .onEnded { _ in
                        if let v = dragValue { media.seek(to: v) }
                        dragValue = nil
                    })
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
            }
            .frame(height: 12)
            HStack {
                Text(MediaController.timeString(dragValue ?? media.position))
                Spacer()
                Text("-" + MediaController.timeString(max(0, media.duration - (dragValue ?? media.position))))
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .opacity(0.6)
        }
    }
}

struct MediaButtons: View {
    @ObservedObject var media = MediaController.shared
    var size: CGFloat = 18

    var body: some View {
        HStack(spacing: size * 1.3) {
            MediaButton(symbol: "backward.fill", size: size) { media.previous() }
            MediaButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: size * 1.35) { media.playPause() }
            MediaButton(symbol: "forward.fill", size: size) { media.next() }
        }
    }
}

struct MediaButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .frame(width: size * 1.9, height: size * 1.9)
            .background(Circle().fill(Color.white.opacity(hovering ? 0.16 : 0)))
            .scaleEffect(pressed ? 0.85 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: pressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .onTapGesture {
                pressed = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed = false }
                action()
            }
    }
}

/// The album art's colours washed over the glass, like iOS's Now Playing.
struct ArtworkGlow: View {
    @ObservedObject var media = MediaController.shared

    var body: some View {
        let colors = media.artworkColors.count == 2 ? media.artworkColors : [Color.clear, Color.clear]
        return LinearGradient(gradient: Gradient(colors: colors), startPoint: .topLeading, endPoint: .bottomTrailing)
            .opacity(0.45)
            .animation(.easeInOut(duration: 0.8), value: media.artworkColors.count)
    }
}

struct NothingPlayingView: View {
    @ObservedObject var media = MediaController.shared

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note.list").font(.system(size: 26, weight: .semibold)).opacity(0.7)
            Text("Nothing playing").font(.system(size: 13, weight: .semibold))
            if media.permissionProblem {
                Text("Allow GlassMac to control Music in System Settings → Privacy & Security → Automation.")
                    .font(.system(size: 10)).opacity(0.7).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Open Music") { media.openPlayer() }
                .buttonStyle(GlassButtonStyle(prominent: false))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Now Playing widget

struct NowPlayingWidget: View {
    @ObservedObject var media = MediaController.shared

    var body: some View {
        Group {
            if media.hasTrack {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        // Concentric corners: the art's radius is the card's radius minus the padding.
                        ArtworkView(size: 72, radius: max(6, CGFloat(Prefs.shared.cornerRadius) - 16))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(media.title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                            Text(media.artist).font(.system(size: 12)).opacity(0.75).lineLimit(1)
                            HStack(spacing: 4) {
                                Image(systemName: media.player?.symbol ?? "music.note")
                                Text(media.player?.rawValue ?? "")
                            }
                            .font(.system(size: 10, weight: .medium)).opacity(0.5)
                        }
                        Spacer(minLength: 0)
                        VinylModeButton()
                    }
                    Scrubber()
                    MediaButtons(size: 16).frame(maxWidth: .infinity)
                }
            } else {
                NothingPlayingView()
            }
        }
    }
}

// MARK: - Big player (dropdown from the top bar)

struct MediaDropdownView: View {
    @ObservedObject var media = MediaController.shared
    @ObservedObject var prefs = Prefs.shared
    static let windowSize = CGSize(width: 300 + 44, height: 500 + 44)
    static let padding: CGFloat = 18

    var body: some View {
        VStack(spacing: 11) {
            if media.hasTrack {
                // Edge-to-edge art with corners that follow the glass (radius = card radius − padding).
                ArtworkView(size: 300 - MediaDropdownView.padding * 2,
                            radius: max(6, CGFloat(prefs.cornerRadius) - MediaDropdownView.padding))
                    .scaleEffect(media.isPlaying ? 1 : 0.9)
                    .animation(.spring(response: 0.45, dampingFraction: 0.65), value: media.isPlaying)
                VStack(spacing: 2) {
                    Text(media.title).font(.system(size: 16, weight: .bold)).lineLimit(1)
                    Text(media.artist + (media.album.isEmpty ? "" : " — " + media.album))
                        .font(.system(size: 12)).opacity(0.7).lineLimit(1)
                }
                Scrubber()
                MediaButtons(size: 20)
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.system(size: 10)).opacity(0.6)
                    Slider(value: Binding(get: { media.volume }, set: { media.setVolume($0) }), in: 0...100)
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).opacity(0.6)
                }
                HStack {
                    Button(action: { media.toggleShuffle() }) {
                        Image(systemName: "shuffle").foregroundColor(media.shuffle ? .accentColor : .primary)
                    }
                    .buttonStyle(PlainButtonStyle())
                    Spacer()
                    Button(action: { media.openPlayer() }) {
                        HStack(spacing: 4) {
                            Image(systemName: media.player?.symbol ?? "music.note")
                            Text("Open \(media.player?.rawValue ?? "Music")")
                        }
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .font(.system(size: 12, weight: .medium))
                .opacity(0.8)
            } else {
                NothingPlayingView()
            }
        }
        .padding(MediaDropdownView.padding)
        .frame(width: 300, height: 500, alignment: .top)
        .foregroundColor(.primary)
        .liquidGlass(radius: CGFloat(prefs.cornerRadius), shadow: 14, glow: media.artworkColors)
        .padding(22)
    }
}

// MARK: - Mini player in the top bar

struct TopBarMediaItem: View {
    @ObservedObject var media = MediaController.shared
    var onOpen: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            ArtworkView(size: 18, radius: 5)
            VStack(alignment: .leading, spacing: 0) {
                Text(media.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: 150, alignment: .leading)
            EqualizerBars(playing: media.isPlaying)
        }
        .modifier(BarItem(action: onOpen))
    }
}

/// Little bouncing bars that show music is playing.
struct EqualizerBars: View {
    let playing: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .frame(width: 2.5, height: barHeight(i))
            }
        }
        .frame(height: 11, alignment: .bottom)
        .opacity(0.8)
        .animation(.easeInOut(duration: 0.3), value: playing)
        .onAppear {
            withAnimation(Animation.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { phase = true }
        }
    }

    private func barHeight(_ i: Int) -> CGFloat {
        let up: [CGFloat] = [9, 5, 11]
        let down: [CGFloat] = [4, 10, 6]
        if !playing { return 3 }
        return phase ? up[i] : down[i]
    }
}

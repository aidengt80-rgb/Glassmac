import SwiftUI
import AppKit

/// Something worth a moment in the Dynamic Island: a new song, the charger, a copy, an update…
struct IslandActivity: Identifiable, Equatable {
    let id = UUID()
    var symbol: String? = nil
    var image: NSImage? = nil
    var title: String
    var subtitle: String = ""
    var tint: Color = .white
    var progress: Double? = nil     // 0...1, drawn as a ring next to the text
    var kind: String = "other"      // music, charging, update, awake, cleanUp, clipboard, other

    static func == (a: IslandActivity, b: IslandActivity) -> Bool { a.id == b.id }
}

/// Queues activities and plays them one at a time, like the iPhone's Dynamic Island.
final class IslandCenter: ObservableObject {
    static let shared = IslandCenter()

    @Published var current: IslandActivity?
    private var queue: [IslandActivity] = []
    private var hideWork: DispatchWorkItem?

    /// Whether you want the island to pop up for this kind of thing (Settings → Island & Tools).
    static func wants(_ kind: String) -> Bool {
        let p = Prefs.shared
        switch kind {
        case "music": return p.islandMusic
        case "charging": return p.islandCharging
        case "update": return p.islandUpdates
        case "awake": return p.islandKeepAwake
        case "cleanUp": return p.islandCleanUp
        case "clipboard": return p.islandClipboard
        default: return true
        }
    }

    func show(_ activity: IslandActivity, seconds: TimeInterval? = nil) {
        guard Prefs.shared.dynamicIsland, IslandCenter.wants(activity.kind) else { return }
        let seconds: TimeInterval = seconds ?? max(1.5, Prefs.shared.islandSeconds)
        if current == nil {
            present(activity, seconds: seconds)
        } else if queue.count < 3 {
            queue.append(activity)
        }
    }

    private func present(_ activity: IslandActivity, seconds: TimeInterval) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { current = activity }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { self.current = nil }
            if !self.queue.isEmpty {
                let next = self.queue.removeFirst()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.present(next, seconds: seconds) }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

struct IslandView: View {
    @ObservedObject var mood = MoodEngine.shared
    @ObservedObject var center = IslandCenter.shared
    @ObservedObject var prefs = Prefs.shared
    static let windowSize = CGSize(width: 460, height: 120)

    @ObservedObject var media = MediaController.shared

    private var scale: CGFloat { IslandView.scale(prefs) }

    static func scale(_ prefs: Prefs) -> CGFloat {
        switch prefs.islandSize {
        case "compact": return 0.85
        case "large": return 1.12
        default: return 1
        }
    }

    /// Resting pill size (before scaling).
    static let idleSize = CGSize(width: 120, height: 30)

    /// The glass top bar wraps around the island when both are on.
    static func moldsTopBar(_ prefs: Prefs) -> Bool {
        prefs.dynamicIsland && prefs.showTopBar && prefs.topBarStyle != "full"
    }

    private var textColor: Color { prefs.islandStyle == "glass" ? .primary : .white }

    var body: some View {
        let open: Bool = center.current != nil
        let resting: Bool = prefs.islandAlwaysOn || IslandView.moldsTopBar(prefs)
        let visible: Bool = open || (resting && prefs.dynamicIsland)
        return ZStack(alignment: .top) {
            // The capsule morphs from a tiny pill into a wide card, like the iPhone.
            capsule(open: open)

            if let a = center.current {
                card(a)
            } else if visible {
                idle
            }
        }
        .scaleEffect(scale, anchor: .top)
        .opacity(visible ? 1 : 0)
        .frame(width: IslandView.windowSize.width, height: IslandView.windowSize.height, alignment: .top)
        .padding(.top, 6)
    }

    private func card(_ a: IslandActivity) -> some View {
        let appear: AnyTransition = AnyTransition.opacity.combined(with: .scale(scale: 0.6, anchor: .top))
        return HStack(spacing: 12) {
            leading(a)
            VStack(alignment: .leading, spacing: 1) {
                Text(a.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if !a.subtitle.isEmpty {
                    Text(a.subtitle).font(.system(size: 12)).opacity(0.7).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let p = a.progress {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.2), lineWidth: 3.5)
                    Circle().trim(from: 0, to: CGFloat(p))
                        .stroke(a.tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 26, height: 26)
            } else if MediaController.shared.isPlaying && a.image != nil {
                EqualizerBars(playing: true).foregroundColor(a.tint)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 20)
        .frame(width: 400, height: 64)
        .foregroundColor(textColor)
        .transition(.asymmetric(insertion: appear, removal: .opacity))
    }

    /// The resting pill when "Always show" is on: a tiny album cover and dancing bars while music plays.
    private var idle: some View {
        HStack(spacing: 6) {
            if media.isPlaying, let art = media.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 20, height: 20)
                    .clipShape(Circle())
                Spacer(minLength: 0)
                EqualizerBars(playing: true)
                    .foregroundColor(media.artworkColors.first ?? textColor)
                    .frame(height: 12)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 6)
        .frame(width: IslandView.idleSize.width, height: IslandView.idleSize.height)
        .foregroundColor(textColor)
        .transition(.opacity)
    }

    /// Always a perfect pill: the ends are exact half circles at every size, even mid-animation.
    private func capsule(open: Bool) -> some View {
        let width: CGFloat = open ? 400 : IslandView.idleSize.width
        let height: CGFloat = open ? 64 : IslandView.idleSize.height
        let style: String = prefs.islandStyle
        let shadow: Color = Color.black.opacity(open ? 0.3 : 0)
        let glowOn: Bool = prefs.moodEnabled && prefs.moodIsland
        let glow: Color = glowOn ? mood.palette.accent.color.opacity(open ? 0.35 : 0.55) : Color.clear
        let shape = Capsule(style: .continuous)
        let colors: [Color] = prefs.tintColors
        return ZStack {
            if style == "glass" {
                GlassBackground(radius: height / 2)
            } else if style == "color" {
                shape.fill(LinearGradient(gradient: Gradient(colors: colors), startPoint: .leading, endPoint: .trailing))
                shape.fill(Color.black.opacity(0.3))
            } else {
                // Solid black, like the real thing: no rim, no see-through.
                shape.fill(Color.black)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        // GlassMac 5: a soft halo in the mood's colour.
        .shadow(color: glow, radius: open ? 20 : 9, x: 0, y: 0)
        .shadow(color: shadow, radius: 18, x: 0, y: 8)
    }

    @ViewBuilder private func leading(_ a: IslandActivity) -> some View {
        if let img = a.image {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 44, height: 44)
                .clipShape(Circle())
        } else if let s = a.symbol {
            Image(systemName: s)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(a.tint)
                .frame(width: 40, height: 40)
        }
    }
}

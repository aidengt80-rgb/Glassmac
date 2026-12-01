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

    static func == (a: IslandActivity, b: IslandActivity) -> Bool { a.id == b.id }
}

/// Queues activities and plays them one at a time, like the iPhone's Dynamic Island.
final class IslandCenter: ObservableObject {
    static let shared = IslandCenter()

    @Published var current: IslandActivity?
    private var queue: [IslandActivity] = []
    private var hideWork: DispatchWorkItem?

    func show(_ activity: IslandActivity, seconds: TimeInterval = 3.2) {
        guard Prefs.shared.dynamicIsland else { return }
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
    @ObservedObject var center = IslandCenter.shared
    @ObservedObject var prefs = Prefs.shared
    static let windowSize = CGSize(width: 460, height: 120)

    var body: some View {
        let open = center.current != nil
        return ZStack(alignment: .top) {
            // The black capsule morphs from a tiny pill into a wide card, like the iPhone.
            RoundedRectangle(cornerRadius: open ? 26 : 17, style: .continuous)
                .fill(Color.black.opacity(prefs.islandStyle == "black" ? 0.92 : 0))
                .background(
                    Group {
                        if prefs.islandStyle != "black" {
                            GlassBackground(radius: open ? 26 : 17)
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: open ? 26 : 17, style: .continuous)
                        .strokeBorder(GlassBackground.rimGradient, lineWidth: prefs.islandStyle == "black" ? 0.6 : 0)
                )
                .frame(width: open ? 400 : 120, height: open ? 64 : 30)
                .shadow(color: Color.black.opacity(open ? 0.35 : 0), radius: 18, x: 0, y: 8)

            if let a = center.current {
                HStack(spacing: 12) {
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
                .padding(.horizontal, 16)
                .frame(width: 400, height: 64)
                .foregroundColor(prefs.islandStyle == "black" ? .white : .primary)
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.6, anchor: .top)),
                                        removal: .opacity))
            }
        }
        .opacity(open ? 1 : 0)
        .frame(width: IslandView.windowSize.width, height: IslandView.windowSize.height, alignment: .top)
        .padding(.top, 6)
    }

    @ViewBuilder private func leading(_ a: IslandActivity) -> some View {
        if let img = a.image {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else if let s = a.symbol {
            Image(systemName: s)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(a.tint)
                .frame(width: 40, height: 40)
        }
    }
}

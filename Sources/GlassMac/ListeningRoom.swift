import SwiftUI
import AppKit

// MARK: - Vinyl Mode: the Listening Room
//
// References: Apple Music's full-screen player (living, blurred artwork), a record pulled half out of
// its sleeve on a shelf, and a late-night listening room lit by one warm lamp. The whole screen
// becomes the album: its colours flow slowly behind everything and breathe with the beat, the
// record slides out of the sleeve when the music plays, and the lyrics roll by beside it.

struct ListeningRoom: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var media = MediaController.shared
    var onExit: () -> Void

    var body: some View {
        GeometryReader { geo in
            room(geo.size)
        }
    }

    private func room(_ size: CGSize) -> some View {
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let sleeve: CGFloat = min(h * 0.44, w * 0.27)
        let showLyrics: Bool = prefs.vinylLyrics
        return ZStack {
            LivingArtwork()
            CozyLight()
            if prefs.vinylAtmosphere {
                AtmosphereView().opacity(0.8)
            }
            HStack(alignment: .center, spacing: w * 0.06) {
                VStack(alignment: .leading, spacing: sleeve * 0.12) {
                    RecordInSleeve(size: sleeve)
                    NowPlayingText(width: sleeve * 1.5)
                }
                .frame(width: sleeve * 1.6, alignment: .leading)
                if showLyrics {
                    LyricsView(size: max(26, min(52, h * 0.05)) * CGFloat(prefs.lyricsSize), align: .leading,
                               width: w * 0.36, who: "vinyl")
                        .frame(height: h * 0.6)
                }
            }
            .frame(width: w, height: h)
            .offset(x: showLyrics ? 0 : w * 0.12)
            LeaveButton(onExit: onExit)
                .position(x: 96, y: 74)
            GrainView().opacity(0.05)
        }
        .frame(width: w, height: h)
        .clipped()
    }
}

/// The album cover as the room itself: blurred, slowly turning and drifting, with pools of its
/// colours wandering around and everything swelling gently on the beat.
struct LivingArtwork: View {
    @ObservedObject var theme = AlbumTheme.shared
    @ObservedObject var music = MusicLevel.shared

    var body: some View {
        GeometryReader { geo in
            canvas(geo.size)
        }
    }

    private func canvas(_ size: CGSize) -> some View {
        let t: Double = music.time
        let lvl: Double = music.level
        let big: CGFloat = max(size.width, size.height) * 1.5
        let swell: CGFloat = CGFloat(1.0 + 0.035 * lvl + 0.02 * music.beat)
        let p1 = UnitPoint(x: CGFloat(0.5 + 0.32 * sin(t * 0.07)), y: CGFloat(0.45 + 0.25 * cos(t * 0.09)))
        let p2 = UnitPoint(x: CGFloat(0.5 + 0.38 * cos(t * 0.05 + 2)), y: CGFloat(0.55 + 0.3 * sin(t * 0.06 + 1)))
        let p3 = UnitPoint(x: CGFloat(0.5 + 0.3 * sin(t * 0.04 + 4)), y: CGFloat(0.5 + 0.35 * sin(t * 0.08 + 3)))
        return ZStack {
            Rectangle().fill(theme.deep)
            CoverLayer(image: theme.room, version: theme.version)
                .frame(width: big, height: big)
                .rotationEffect(.degrees(t * 1.2))
                .scaleEffect(swell)
                .opacity(0.95)
            ColorPool(color: theme.accent.opacity(0.32 + 0.2 * lvl), center: p1, endRadius: size.width * 0.42)
            ColorPool(color: theme.mid.opacity(0.55), center: p2, endRadius: size.width * 0.5)
            ColorPool(color: theme.light.opacity(0.14 + 0.12 * music.beat), center: p3, endRadius: size.width * 0.3)
            // Night falls towards the floor and the corners.
            ColorFade(color: theme.deep.opacity(0.7), from: .top, to: .bottom)
            RadialGradient(gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.55)]),
                           center: .center, startRadius: size.width * 0.25, endRadius: size.width * 0.8)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        // Drawn as one GPU layer: smooth at 30 frames a second, even on Intel Macs.
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

/// One warm lamp in the corner, the cosy part of the room.
struct CozyLight: View {
    @ObservedObject var theme = AlbumTheme.shared

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ColorPool(color: Color(red: 1, green: 0.78, blue: 0.5).opacity(0.13), center: UnitPoint(x: 0.04, y: 0.02),
                          endRadius: geo.size.width * 0.55)
                ColorPool(color: theme.light.opacity(0.08), center: UnitPoint(x: 0.3, y: 0.55), endRadius: geo.size.width * 0.35)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The record half out of its sleeve. It slides out and spins when the music plays, and tucks
/// back in when you pause. The sleeve pulses very slightly on the beat.
struct RecordInSleeve: View {
    let size: CGFloat
    @ObservedObject var media = MediaController.shared

    var body: some View {
        let out: CGFloat = media.isPlaying ? size * 0.52 : size * 0.16
        return ZStack(alignment: .leading) {
            RecordView(radius: size * 0.48)
                .offset(x: out + size * 0.02)
                .shadow(color: Color.black.opacity(0.5), radius: 16, x: 6, y: 10)
                .animation(.spring(response: 1.1, dampingFraction: 0.82), value: media.isPlaying)
            Pulsing {
                SleeveArt(size: size)
            }
        }
        .frame(width: size * 1.6, height: size, alignment: .leading)
    }
}

struct SleeveArt: View {
    let size: CGFloat
    @ObservedObject var media = MediaController.shared
    @ObservedObject var theme = AlbumTheme.shared

    var body: some View {
        ZStack {
            art
            // Card sleeve: a soft sheen and slightly worn edges.
            LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.16), Color.clear, Color.black.opacity(0.18)]),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .shadow(color: theme.accent.opacity(0.4), radius: 50, x: 0, y: 0)
        .shadow(color: Color.black.opacity(0.55), radius: 24, x: 0, y: 18)
    }

    @ViewBuilder private var art: some View {
        if let a = media.artwork {
            Image(nsImage: a).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Rectangle().fill(theme.mid)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.3, weight: .semibold))
                    .foregroundColor(theme.light.opacity(0.6))
            }
        }
    }
}

/// Wraps anything so it swells a touch on each beat.
struct Pulsing<Content: View>: View {
    @ObservedObject var music = MusicLevel.shared
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content.scaleEffect(CGFloat(1 + 0.014 * music.beat))
    }
}

/// Song, artist and album in big soft type, the progress line and three glass buttons.
struct NowPlayingText: View {
    let width: CGFloat
    @ObservedObject var media = MediaController.shared
    @ObservedObject var theme = AlbumTheme.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(media.hasTrack ? media.title : "Put a record on")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .lineLimit(2)
            Text(media.hasTrack ? media.artist : "Play something in Music or Spotify")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .opacity(0.75)
                .lineLimit(1)
            if !media.album.isEmpty {
                Text(media.album)
                    .font(.system(size: 13, weight: .regular, design: .serif))
                    .italic()
                    .opacity(0.5)
                    .lineLimit(1)
            }
            if media.hasTrack {
                Scrubber().frame(width: min(width, 320)).padding(.top, 8)
            }
            HStack(spacing: 14) {
                RoomButton(symbol: "backward.fill", big: false) { media.previous() }
                RoomButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", big: true) { media.playPause() }
                RoomButton(symbol: "forward.fill", big: false) { media.next() }
            }
            .padding(.top, 6)
        }
        .foregroundColor(theme.light)
        .shadow(color: Color.black.opacity(0.35), radius: 6, x: 0, y: 2)
        .frame(width: width, alignment: .leading)
    }
}

struct RoomButton: View {
    let symbol: String
    let big: Bool
    let action: () -> Void
    @ObservedObject var theme = AlbumTheme.shared
    @State private var pressed = false
    @State private var hover = false

    var body: some View {
        let d: CGFloat = big ? 56 : 42
        return ZStack {
            Circle().fill(Color.white.opacity(hover ? 0.2 : 0.12))
            Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: big ? 20 : 14, weight: .bold))
                .foregroundColor(theme.light)
        }
        .frame(width: d, height: d)
        .scaleEffect(pressed ? 0.88 : (hover ? 1.06 : 1))
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressed)
        .animation(.easeOut(duration: 0.15), value: hover)
        .contentShape(Circle())
        .onHover { hover = $0 }
        .onTapGesture {
            pressed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed = false }
            action()
        }
    }
}

/// A small glass pill in the corner to leave Vinyl Mode.
struct LeaveButton: View {
    var onExit: () -> Void
    @ObservedObject var theme = AlbumTheme.shared
    @State private var hover = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            Text("Leave").font(.system(size: 12, weight: .semibold, design: .rounded))
            Text("⌃⌥R").font(.system(size: 10, weight: .medium, design: .rounded)).opacity(0.55)
        }
        .foregroundColor(theme.light)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.white.opacity(hover ? 0.18 : 0.1)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .opacity(hover ? 1 : 0.7)
        .contentShape(Capsule())
        .onHover { hover = $0 }
        .onTapGesture { onExit() }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

import SwiftUI

struct VersionNote: Identifiable {
    let version: String
    let notes: String
    var id: String { version }
}

enum AppInfo {
    /// Bump this (and Info.plist) with each release.
    static let fallbackVersion = "5.0b3"

    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? fallbackVersion
    }

    /// Version history shown in Help (newest first).
    static let history: [VersionNote] = [
        VersionNote(version: "5.0b3", notes: "Fix: playing or pausing music no longer pops the widgets forward (the mood's colour fade was rebuilding every window)"),
        VersionNote(version: "5.0b2", notes: "Hiding Apple's menu bar now keeps it gone (it no longer slides down at the top of the screen, even after restarts) until you press Show it again. ⌃F2 still reaches app menus"),
        VersionNote(version: "5.0b1", notes: "GlassMac 5 prerelease 1: your Mac has a mood. One shared vibe from your music, the sky and sun, the weather, your wallpaper or a preset (Lo-fi Night, Neon City, Rainy Café…). The glass, the island glow, the Touch Bar and an optional wallpaper all follow it and fade smoothly"),
        VersionNote(version: "4.8", notes: "Vinyl Mode is now a Listening Room: the album flows across the whole screen and breathes with the beat, the record slides out of its sleeve, lyrics roll by. Diffused edge-to-edge Touch Bar glow (tap, swipe, hold). Album wallpaper, synced lyrics on your desktop, and widgets that snap to a grid"),
        VersionNote(version: "4.7", notes: "Vinyl Mode made from your album cover: the room, turntable, platter, mat, tonearm, knobs, meters and lights all take their colours from the art and fade to each new song. Touch Bar light show fixed (it was too wide to fit), plus a Test button and a log"),
        VersionNote(version: "4.6.1", notes: "Hide desktop files and folders for a clean wallpaper (Settings → Top Bar, or the ✨ menu)"),
        VersionNote(version: "4.6", notes: "Vinyl Mode atmosphere: lamp beam with floating dust, light on the wood and a room glow that pulse with the music, colour washes from each new album cover, brass VU meters, and a Touch Bar light show"),
        VersionNote(version: "4.5", notes: "Siri glow can spot the Siri orb by its colours: drag a box onto the orb, press Siri on the Touch Bar, and GlassMac learns it"),
        VersionNote(version: "4.4", notes: "Vinyl Mode in high detail: figured walnut, real grooves with sheen and dust, brushed platter with strobe dots, felt mat, a full tonearm and a brass power knob; Vinyl Mode buttons on the music widgets; decorative Vinyl widget option; solid-black island; Settings always closes"),
        VersionNote(version: "4.3.2", notes: "Settings closes with a glass ✕, ⌘W or Esc; widgets stay clear of the top bar and island"),
        VersionNote(version: "4.3.1", notes: "Siri glow notices the small Siri orb in the top-right corner, and Teach GlassMac learns Siri by its window size too"),
        VersionNote(version: "4.3", notes: "Vinyl Mode (⌃⌥R): your desktop becomes a turntable with a spinning record, a tonearm that drops on play, drag-to-scrub, warm lamp light, film grain, crackle, walnut and brass glass and a full-screen listening view when you are away"),
        VersionNote(version: "4.2", notes: "9 new widgets (News, Audio Mixer, Vinyl, Focus Timer, Countdown, World Clock, Analog Clock, Daily Quote, Network), widget sizes and styles, one-click presets, Touch Bar button, feedback from Help, a perfect-pill Dynamic Island with the top bar wrapped around it"),
        VersionNote(version: "4.1.2", notes: "Hide Apple's menu bar works instantly on macOS 11, no permission prompt needed"),
        VersionNote(version: "4.1.1", notes: "Siri glow finds Siri on macOS 11 (Touch Bar too), plus a Teach GlassMac button that learns Siri on your Mac"),
        VersionNote(version: "4.1", notes: "Clean Up button on the desktop (⌃⌥K) that closes everything except Claude and apps you keep; Dynamic Island can stay on screen, with size, colour, timing and event choices; Siri glow colours, thickness, speed and brightness"),
        VersionNote(version: "4.0.2", notes: "Builds faster on older Swift: simpler app search, island and dock icon code"),
        VersionNote(version: "4.0.1", notes: "Fixes launching on macOS 11 Big Sur (colours and icons that only exist on macOS 12)"),
        VersionNote(version: "4.0", notes: "Dynamic Island for songs, charging and updates; full-screen app launcher (⌥Space) and an Apps button in the dock; clipboard history (⌃⌥V); tidy menu bar icons; Weather widget and top bar weather; Keep Awake; network speed"),
        VersionNote(version: "3.0.2", notes: "Music player corners line up: artwork corners follow the glass, album colours stay inside the edges"),
        VersionNote(version: "3.0.1", notes: "Clear \"Install update now\" buttons in Help and the ✨ menu"),
        VersionNote(version: "3.0", notes: "Window snapping with glass previews, ⌃⌥ shortcuts, layout picker and window switcher; Apple Music & Spotify player in the top bar, big glass player and Now Playing widget; Siri rainbow glow; widgets never overlap"),
        VersionNote(version: "2.5.1", notes: "Full-screen apps work normally again: GlassMac steps aside so you can leave full screen"),
        VersionNote(version: "2.5", notes: "Glass dock handle at the bottom of the screen, Help page with version info and history"),
        VersionNote(version: "2.1", notes: "Calmer dock that waits for the mouse, self-updating, Apple's Dock stays hidden"),
        VersionNote(version: "2.0", notes: "One-click setup, 8 themes, glass settings window, Downloads & Trash, ⌥⌘G, new widgets"),
        VersionNote(version: "1.2", notes: "iOS-style Liquid Glass and the corner version tag"),
        VersionNote(version: "1.1", notes: "Auto-hiding top bar and dock"),
        VersionNote(version: "1.0", notes: "First release: glass top bar, dock and desktop widgets")
    ]

    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "dev"
    }
}

/// The little glass tag that pops up when the mouse goes to the bottom-left corner.
struct VersionBadgeView: View {
    static let windowSize = CGSize(width: 200, height: 64)

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 10, weight: .semibold))
            Text("GlassMac")
                .font(.system(size: 11, weight: .semibold))
            Text("v\(AppInfo.version) (\(AppInfo.build))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .opacity(0.7)
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .liquidGlass(radius: 14, shadow: 6)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// A small glass message, e.g. "Updating GlassMac…".
struct ToastView: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(2)
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .liquidGlass(radius: 20, shadow: 8)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The small glass bar at the bottom of the screen that shows where the hidden dock is
/// (like the home indicator on an iPhone). Hover it and the dock slides up.
struct DockHandleView: View {
    static let windowSize = CGSize(width: 190, height: 18)
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Capsule()
            .fill(Color.white.opacity(0.35))
            .background(VisualEffect(material: .hudWindow).clipShape(Capsule()))
            .overlay(Capsule().strokeBorder(GlassBackground.rimGradient, lineWidth: 0.8))
            .overlay(Capsule().fill(prefs.tintAccent.opacity(prefs.glassTint == .clear ? 0 : 0.35)))
            .frame(width: 130, height: 5)
            .shadow(color: Color.black.opacity(0.35), radius: 3, x: 0, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: -1)
    }
}

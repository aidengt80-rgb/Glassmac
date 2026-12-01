import SwiftUI
import AppKit

/// One-click looks: each sets the colour, clarity, tint strength, roundness and light/dark together.
struct ThemePreset: Identifiable {
    let name: String
    let emoji: String
    let tint: GlassTint
    let clarity: Double
    let strength: Double
    let radius: Double
    let appearance: String
    var id: String { name }

    static let all: [ThemePreset] = [
        ThemePreset(name: "Crystal",   emoji: "💎", tint: .clear,     clarity: 0.80, strength: 0.30, radius: 30, appearance: "auto"),
        ThemePreset(name: "Wallpaper", emoji: "🖼️", tint: .wallpaper, clarity: 0.60, strength: 0.60, radius: 28, appearance: "auto"),
        ThemePreset(name: "Ocean",     emoji: "🌊", tint: .ocean,     clarity: 0.55, strength: 0.55, radius: 28, appearance: "auto"),
        ThemePreset(name: "Aurora",    emoji: "🌌", tint: .lavender,  clarity: 0.50, strength: 0.65, radius: 30, appearance: "dark"),
        ThemePreset(name: "Sunset",    emoji: "🌅", tint: .sunset,    clarity: 0.50, strength: 0.60, radius: 26, appearance: "auto"),
        ThemePreset(name: "Mint",      emoji: "🌿", tint: .mint,      clarity: 0.60, strength: 0.50, radius: 28, appearance: "light"),
        ThemePreset(name: "Midnight",  emoji: "🌙", tint: .graphite,  clarity: 0.30, strength: 0.70, radius: 22, appearance: "dark"),
        ThemePreset(name: "Blossom",   emoji: "🌸", tint: .rose,      clarity: 0.65, strength: 0.45, radius: 32, appearance: "light")
    ]

    func apply(to prefs: Prefs) {
        if tint == .wallpaper { WallpaperColors.refresh(prefs) }
        prefs.tint = tint.rawValue
        prefs.glassClarity = clarity
        prefs.glassStrength = strength
        prefs.cornerRadius = radius
        prefs.appearanceMode = appearance
    }

    func isActive(_ prefs: Prefs) -> Bool {
        prefs.tint == tint.rawValue && abs(prefs.glassClarity - clarity) < 0.01
            && abs(prefs.glassStrength - strength) < 0.01 && abs(prefs.cornerRadius - radius) < 0.5
            && prefs.appearanceMode == appearance
    }
}

/// Picks two colours out of the current desktop picture so the glass can match it.
enum WallpaperColors {
    static func refresh(_ prefs: Prefs) {
        if let colors = sample() { prefs.wallpaperColors = colors }
    }

    /// Returns [r,g,b, r,g,b]: the average colour of the top half and of the bottom half.
    static func sample() -> [Double]? {
        guard let screen = NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let image = NSImage(contentsOf: url),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep)
        else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: 1, height: 2), from: .zero, operation: .copy, fraction: 1)
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        var out: [Double] = []
        for y in 0..<2 {   // y = 0 is the top row in bitmap coordinates
            guard let c = rep.colorAt(x: 0, y: y)?.usingColorSpace(.deviceRGB) else { return nil }
            // Make it a bit richer so the tint isn't muddy.
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let rich = NSColor(deviceHue: h, saturation: min(1, s * 1.35 + 0.08),
                               brightness: min(1, max(0.45, b * 1.1)), alpha: 1)
            out += [Double(rich.redComponent), Double(rich.greenComponent), Double(rich.blueComponent)]
        }
        return out
    }
}

/// A small glass sample used to preview themes in Settings.
struct ThemePreviewCard: View {
    let preset: ThemePreset
    let selected: Bool

    var body: some View {
        let colors = preset.tint == .wallpaper ? Prefs.shared.tintColorsFor(.wallpaper) : preset.tint.colors
        return VStack(spacing: 6) {
            ZStack {
                // A pretend "wallpaper" behind the glass
                LinearGradient(gradient: Gradient(colors: [colors[0].opacity(0.9), colors[1].opacity(0.9), Color.black.opacity(0.6)]),
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RoundedRectangle(cornerRadius: CGFloat(preset.radius) / 2.2, style: .continuous)
                    .fill(Color.white.opacity(0.10 + 0.15 * preset.clarity))
                    .overlay(
                        RoundedRectangle(cornerRadius: CGFloat(preset.radius) / 2.2, style: .continuous)
                            .strokeBorder(GlassBackground.rimGradient, lineWidth: 1)
                    )
                    .padding(14)
                    .shadow(color: Color.black.opacity(0.2), radius: 6, x: 0, y: 3)
                Text(preset.emoji).font(.system(size: 22))
            }
            .frame(width: 92, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 3 : 1))
            Text(preset.name).font(.system(size: 11, weight: selected ? .bold : .medium))
        }
        .modifier(GlassPress())
    }
}

extension Prefs {
    func tintColorsFor(_ tint: GlassTint) -> [Color] {
        if tint == .wallpaper, wallpaperColors.count == 6 {
            let c = wallpaperColors
            return [Color(red: c[0], green: c[1], blue: c[2]), Color(red: c[3], green: c[4], blue: c[5])]
        }
        return tint.colors
    }
}

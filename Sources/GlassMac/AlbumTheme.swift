import AppKit
import SwiftUI
import CoreImage
import Combine

/// Vinyl Mode's look, taken from the album cover: a palette (deep, body, accent, light) and two
/// blurred versions of the cover, one for the room and one for the turntable's surface.
/// Everything fades smoothly to the new look when the track changes.
final class AlbumTheme: ObservableObject {
    static let shared = AlbumTheme()

    @Published private(set) var deep: Color = AlbumTheme.fallback[0]
    @Published private(set) var mid: Color = AlbumTheme.fallback[1]
    @Published private(set) var accent: Color = AlbumTheme.fallback[2]
    @Published private(set) var light: Color = AlbumTheme.fallback[3]
    /// A tinted metal colour for knobs, the tonearm and the platter (multiplied over silver).
    @Published private(set) var metal: Color = Color(red: 1.0, green: 0.82, blue: 0.7)
    /// Dark text that reads well on the light colour.
    @Published private(set) var ink: Color = Color(white: 0.1)
    /// Heavily blurred cover, for the room behind the turntable.
    @Published private(set) var room: NSImage?
    /// Softly blurred cover, for the turntable's lacquered surface.
    @Published private(set) var surface: NSImage?
    /// Changes every time the look changes (for cross-fades).
    @Published private(set) var version: Int = 0

    private(set) var nsColors: [NSColor] = []
    /// Bright, saturated neighbours of the album's colours, for the diffused Touch Bar glow.
    private(set) var glowColors: [NSColor] = AlbumTheme.rainbow
    private var lastImage: NSImage?
    private(set) var palette: Palette?
    private var observer: Any?
    private let context = CIContext(options: nil)

    /// Like an RGB light bar: cyan, green, yellow, magenta, violet.
    static let rainbow: [NSColor] = [NSColor(red: 0.2, green: 0.85, blue: 1, alpha: 1), NSColor(red: 0.3, green: 1, blue: 0.55, alpha: 1),
                                     NSColor(red: 1, green: 0.85, blue: 0.3, alpha: 1), NSColor(red: 1, green: 0.25, blue: 0.75, alpha: 1),
                                     NSColor(red: 0.62, green: 0.4, blue: 1, alpha: 1)]

    /// A deep plum with a warm accent, for when nothing is playing.
    static let fallback: [Color] = [Color(red: 0.10, green: 0.07, blue: 0.14), Color(red: 0.30, green: 0.20, blue: 0.36),
                                    Color(red: 0.98, green: 0.56, blue: 0.40), Color(red: 1.00, green: 0.89, blue: 0.80)]

    init() {
        nsColors = [NSColor(red: 0.98, green: 0.56, blue: 0.40, alpha: 1), NSColor(red: 1, green: 0.89, blue: 0.8, alpha: 1)]
        observer = MediaController.shared.$artwork.sink { [weak self] _ in
            // @Published sends before the value changes, so read it on the next pass.
            DispatchQueue.main.async { self?.update() }
        }
    }

    func update() {
        let image: NSImage? = MediaController.shared.artwork
        if image === lastImage && version > 0 { return }
        lastImage = image
        guard let img = image, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            apply(palette: nil, room: nil, surface: nil)
            return
        }
        let ctx = context
        DispatchQueue.global(qos: .userInitiated).async {
            let pal: Palette? = AlbumTheme.extract(cg)
            let r: NSImage? = AlbumTheme.blurred(cg, size: 360, radius: 28, saturation: 1.35, brightness: -0.08, context: ctx)
            let s: NSImage? = AlbumTheme.blurred(cg, size: 640, radius: 9, saturation: 1.2, brightness: -0.02, context: ctx)
            DispatchQueue.main.async {
                // Only use it if the track hasn't changed again meanwhile.
                guard MediaController.shared.artwork === img else { return }
                self.apply(palette: pal, room: r, surface: s)
            }
        }
    }

    private func apply(palette: Palette?, room r: NSImage?, surface s: NSImage?) {
        withAnimation(.easeInOut(duration: 1.4)) {
            if let p = palette {
                deep = p.deep.swiftUI
                mid = p.body.swiftUI
                accent = p.accent.swiftUI
                light = p.light.swiftUI
                metal = p.metal.swiftUI
                ink = p.ink.swiftUI
                nsColors = [p.accent.ns, p.light.ns, p.body.ns.blended(withFraction: 0.4, of: .white) ?? p.body.ns]
                glowColors = AlbumTheme.glow(from: p.accent.ns, and: p.body.ns)
            } else {
                deep = AlbumTheme.fallback[0]
                mid = AlbumTheme.fallback[1]
                accent = AlbumTheme.fallback[2]
                light = AlbumTheme.fallback[3]
                metal = Color(red: 1.0, green: 0.82, blue: 0.7)
                ink = Color(white: 0.1)
                nsColors = [NSColor(red: 0.98, green: 0.56, blue: 0.40, alpha: 1), NSColor(red: 1, green: 0.89, blue: 0.8, alpha: 1)]
                glowColors = AlbumTheme.rainbow
            }
            room = r
            surface = s
            version += 1
        }
        self.palette = palette
        tintGlass()
    }

    /// The glass follows the album while Vinyl Mode is on (it borrows the Wallpaper tint's colours).
    func tintGlass() {
        guard VinylMode.shared.isOn, Prefs.shared.vinylWalnutTheme else { return }
        let a: RGB = palette?.accent ?? RGB(r: 0.98, g: 0.56, b: 0.40)
        let l: RGB = palette?.body ?? RGB(r: 0.30, g: 0.20, b: 0.36)
        Prefs.shared.wallpaperColors = [a.r, a.g, a.b, l.r, l.g, l.b]
    }

    /// Five glowing colours around the album's accent and main hues, spread like an RGB light bar.
    static func glow(from accent: NSColor, and main: NSColor) -> [NSColor] {
        var ah: CGFloat = 0, asat: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var mh: CGFloat = 0, ms: CGFloat = 0, mb: CGFloat = 0, ma: CGFloat = 0
        accent.usingColorSpace(.deviceRGB)?.getHue(&ah, saturation: &asat, brightness: &ab, alpha: &aa)
        main.usingColorSpace(.deviceRGB)?.getHue(&mh, saturation: &ms, brightness: &mb, alpha: &ma)
        if asat < 0.15 { return rainbow }   // black and white covers get the full rainbow
        func wrap(_ h: CGFloat) -> CGFloat { h - floor(h) }
        let s: CGFloat = 0.85
        return [NSColor(deviceHue: wrap(ah - 0.09), saturation: s, brightness: 1, alpha: 1),
                NSColor(deviceHue: ah, saturation: 0.9, brightness: 1, alpha: 1),
                NSColor(deviceHue: wrap(ah + 0.08), saturation: 0.75, brightness: 1, alpha: 1),
                NSColor(deviceHue: wrap(mh), saturation: max(0.6, ms), brightness: 1, alpha: 1),
                NSColor(deviceHue: wrap(mh + 0.12), saturation: 0.8, brightness: 0.95, alpha: 1)]
    }

    // MARK: Palette

    struct RGB {
        var r: Double
        var g: Double
        var b: Double
        var swiftUI: Color { Color(red: r, green: g, blue: b) }
        var ns: NSColor { NSColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }

        static func hsb(_ h: Double, _ s: Double, _ v: Double) -> RGB {
            let c = NSColor(deviceHue: CGFloat(h), saturation: CGFloat(max(0, min(1, s))), brightness: CGFloat(max(0, min(1, v))), alpha: 1)
            return RGB(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
        }
    }

    struct Palette {
        var deep: RGB
        var body: RGB
        var accent: RGB
        var light: RGB
        var metal: RGB
        var ink: RGB
    }

    /// Reads the cover at 32x32, groups pixels by hue, and picks a main colour (the most common)
    /// and an accent (the most vivid). Each becomes a family of shades so surfaces stay readable.
    static func extract(_ cg: CGImage) -> Palette? {
        let n: Int = 32
        let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: n * n * 4)
        defer { pixels.deallocate() }
        pixels.initialize(repeating: 0, count: n * n * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: pixels, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))

        let bins: Int = 18
        var weight = [Double](repeating: 0, count: bins)
        var vivid = [Double](repeating: 0, count: bins)
        var sumS = [Double](repeating: 0, count: bins)
        var sumV = [Double](repeating: 0, count: bins)
        var sumX = [Double](repeating: 0, count: bins)
        var sumY = [Double](repeating: 0, count: bins)
        var grey: Double = 0
        var greyV: Double = 0
        for i in 0..<(n * n) {
            let r: CGFloat = CGFloat(pixels[i * 4]) / 255
            let g: CGFloat = CGFloat(pixels[i * 4 + 1]) / 255
            let b: CGFloat = CGFloat(pixels[i * 4 + 2]) / 255
            let c = NSColor(deviceRed: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            let sat: Double = Double(s)
            let val: Double = Double(v)
            if sat < 0.12 || val < 0.08 {
                grey += 1
                greyV += val
                continue
            }
            let k: Int = min(bins - 1, Int(Double(h) * Double(bins)))
            weight[k] += 1
            vivid[k] += sat * sat * val
            sumS[k] += sat
            sumV[k] += val
            // Hue as a vector, so reds near 0 and 1 average properly.
            let ang: Double = Double(h) * 2 * Double.pi
            sumX[k] += cos(ang)
            sumY[k] += sin(ang)
        }

        func hue(_ k: Int) -> Double {
            var a: Double = atan2(sumY[k], sumX[k]) / (2 * Double.pi)
            if a < 0 { a += 1 }
            return a
        }

        var mainK: Int = -1
        var vividK: Int = -1
        for k in 0..<bins {
            if weight[k] > 0 && (mainK < 0 || weight[k] > weight[mainK]) { mainK = k }
            if vivid[k] > 0 && (vividK < 0 || vivid[k] > vivid[vividK]) { vividK = k }
        }

        // A black and white cover: elegant greys with a soft silver accent.
        let colourful: Double = Double(n * n) - grey
        if mainK < 0 || colourful < Double(n * n) * 0.04 {
            let avg: Double = grey > 0 ? greyV / grey : 0.5
            return Palette(deep: RGB(r: 0.06, g: 0.06, b: 0.07),
                           body: RGB.hsb(0, 0, 0.16 + avg * 0.12),
                           accent: RGB(r: 0.86, g: 0.86, b: 0.9),
                           light: RGB(r: 0.95, g: 0.95, b: 0.96),
                           metal: RGB(r: 0.92, g: 0.92, b: 0.95),
                           ink: RGB(r: 0.08, g: 0.08, b: 0.1))
        }

        let mainH: Double = hue(mainK)
        let mainS: Double = sumS[mainK] / weight[mainK]
        let accH: Double = hue(vividK)
        let accS: Double = sumS[vividK] / weight[vividK]
        // If the cover only has one colour, lift the accent so it still pops.
        let sameFamily: Bool = vividK == mainK
        let deep: RGB = RGB.hsb(mainH, min(0.75, mainS * 0.9 + 0.1), 0.11)
        let body: RGB = RGB.hsb(mainH, min(0.7, mainS * 0.85 + 0.08), 0.34)
        let accent: RGB = RGB.hsb(accH, min(1, max(0.55, accS * 1.15)), sameFamily ? 0.98 : 0.92)
        let light: RGB = RGB.hsb(accH, min(0.28, accS * 0.35), 0.97)
        let metal: RGB = RGB.hsb(accH, min(0.5, accS * 0.6), 1.0)
        let ink: RGB = RGB.hsb(mainH, min(0.8, mainS + 0.2), 0.16)
        return Palette(deep: deep, body: body, accent: accent, light: light, metal: metal, ink: ink)
    }

    // MARK: Blurred cover

    static func blurred(_ cg: CGImage, size: CGFloat, radius: Double, saturation: Double, brightness: Double, context: CIContext) -> NSImage? {
        var img = CIImage(cgImage: cg)
        let scale: CGFloat = size / max(img.extent.width, img.extent.height)
        img = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent: CGRect = img.extent
        img = img.clampedToExtent()
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(img, forKey: kCIInputImageKey)
        blur.setValue(radius, forKey: kCIInputRadiusKey)
        guard var out = blur.outputImage else { return nil }
        if let cc = CIFilter(name: "CIColorControls") {
            cc.setValue(out, forKey: kCIInputImageKey)
            cc.setValue(saturation, forKey: kCIInputSaturationKey)
            cc.setValue(brightness, forKey: kCIInputBrightnessKey)
            if let o = cc.outputImage { out = o }
        }
        guard let result = context.createCGImage(out, from: extent) else { return nil }
        return NSImage(cgImage: result, size: NSSize(width: extent.width, height: extent.height))
    }
}

/// Cross-fades between blurred covers when the track changes.
struct CoverLayer: View {
    let image: NSImage?
    let version: Int

    var body: some View {
        ZStack {
            if let img = image {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .id(version)
                    .transition(.opacity)
            }
        }
    }
}

/// A soft pool of colour. The colour fades smoothly between albums (a gradient can't, a fill can).
struct ColorPool: View {
    let color: Color
    var center: UnitPoint = .center
    var startRadius: CGFloat = 0
    var endRadius: CGFloat = 600

    var body: some View {
        Rectangle()
            .fill(color)
            .mask(RadialGradient(gradient: Gradient(colors: [Color.white, Color.clear]),
                                 center: center, startRadius: startRadius, endRadius: endRadius))
            .allowsHitTesting(false)
    }
}

/// A fill that fades from clear at one edge to the colour at the other, animating with the album.
struct ColorFade: View {
    let color: Color
    var from: UnitPoint = .top
    var to: UnitPoint = .bottom

    var body: some View {
        Rectangle()
            .fill(color)
            .mask(LinearGradient(gradient: Gradient(colors: [Color.clear, Color.white]), startPoint: from, endPoint: to))
            .allowsHitTesting(false)
    }
}

import AppKit
import SwiftUI
import Combine

// MARK: - GlassMac 5: the mood engine
//
// One shared "vibe" for the whole Mac: a palette (deep, mid, accent, light), a name and an energy.
// It comes from the album that's playing, the time of day and the sun, the weather, your wallpaper,
// or a preset. The glass, the island, the Touch Bar and the wallpaper all follow it, and every
// change fades smoothly instead of snapping.

struct MoodRGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    var color: Color { Color(red: r, green: g, blue: b) }
    var ns: NSColor { NSColor(deviceRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }

    func mix(_ o: MoodRGB, _ t: Double) -> MoodRGB {
        let k: Double = max(0, min(1, t))
        return MoodRGB(r: r + (o.r - r) * k, g: g + (o.g - g) * k, b: b + (o.b - b) * k)
    }

    func scaled(_ f: Double) -> MoodRGB {
        MoodRGB(r: min(1, r * f), g: min(1, g * f), b: min(1, b * f))
    }

    /// Moves towards grey (t = 1 is fully grey).
    func desaturated(_ t: Double) -> MoodRGB {
        let grey: Double = r * 0.3 + g * 0.59 + b * 0.11
        return mix(MoodRGB(r: grey, g: grey, b: grey), t)
    }

    static let white = MoodRGB(r: 1, g: 1, b: 1)

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(_ ns: NSColor) {
        let c: NSColor = ns.usingColorSpace(.deviceRGB) ?? ns
        self.r = Double(c.redComponent)
        self.g = Double(c.greenComponent)
        self.b = Double(c.blueComponent)
    }
}

struct MoodPalette: Equatable {
    var deep: MoodRGB
    var mid: MoodRGB
    var accent: MoodRGB
    var light: MoodRGB

    func mix(_ o: MoodPalette, _ t: Double) -> MoodPalette {
        MoodPalette(deep: deep.mix(o.deep, t), mid: mid.mix(o.mid, t), accent: accent.mix(o.accent, t), light: light.mix(o.light, t))
    }

    func desaturated(_ t: Double) -> MoodPalette {
        MoodPalette(deep: deep.desaturated(t), mid: mid.desaturated(t), accent: accent.desaturated(t), light: light.desaturated(t))
    }

    /// Washes every colour towards another one (rain towards slate, snow towards ice).
    func washed(_ c: MoodRGB, _ t: Double) -> MoodPalette {
        MoodPalette(deep: deep.mix(c.scaled(0.3), t), mid: mid.mix(c, t), accent: accent.mix(c, t * 0.6), light: light.mix(c.mix(MoodRGB.white, 0.6), t))
    }

    /// How different two palettes look (0 = same, 1 = black vs white).
    func distance(_ o: MoodPalette) -> Double {
        let pairs: [(MoodRGB, MoodRGB)] = [(deep, o.deep), (mid, o.mid), (accent, o.accent), (light, o.light)]
        var most: Double = 0
        for (a, b) in pairs {
            most = max(most, abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b))
        }
        return most
    }

    /// The two glass tint colours.
    var glass: [MoodRGB] { [accent, mid.mix(light, 0.35)] }
}

/// A one-click look: a palette plus a widget style.
struct MoodPreset: Identifiable {
    let id: String
    let name: String
    let emoji: String
    let palette: MoodPalette
    let widgetStyle: String
    let energy: Double

    static func p(_ d: [Double], _ m: [Double], _ a: [Double], _ l: [Double]) -> MoodPalette {
        MoodPalette(deep: MoodRGB(r: d[0], g: d[1], b: d[2]), mid: MoodRGB(r: m[0], g: m[1], b: m[2]),
                    accent: MoodRGB(r: a[0], g: a[1], b: a[2]), light: MoodRGB(r: l[0], g: l[1], b: l[2]))
    }

    static let all: [MoodPreset] = [
        MoodPreset(id: "lofi", name: "Lo-fi Night", emoji: "🌙",
                   palette: p([0.07, 0.05, 0.12], [0.32, 0.22, 0.45], [0.98, 0.60, 0.75], [1.0, 0.88, 0.92]), widgetStyle: "dark", energy: 0.3),
        MoodPreset(id: "summer", name: "Summer Drive", emoji: "🌴",
                   palette: p([0.10, 0.08, 0.12], [0.95, 0.45, 0.35], [1.0, 0.78, 0.30], [1.0, 0.95, 0.80]), widgetStyle: "tinted", energy: 0.8),
        MoodPreset(id: "cafe", name: "Rainy Café", emoji: "☕️",
                   palette: p([0.08, 0.07, 0.06], [0.36, 0.28, 0.22], [0.85, 0.62, 0.42], [0.96, 0.90, 0.82]), widgetStyle: "dark", energy: 0.25),
        MoodPreset(id: "neon", name: "Neon City", emoji: "🌃",
                   palette: p([0.04, 0.02, 0.10], [0.25, 0.10, 0.45], [1.0, 0.20, 0.75], [0.40, 0.95, 1.0]), widgetStyle: "dark", energy: 0.9),
        MoodPreset(id: "forest", name: "Forest Morning", emoji: "🌲",
                   palette: p([0.04, 0.10, 0.07], [0.20, 0.42, 0.30], [0.55, 0.90, 0.55], [0.92, 1.0, 0.90]), widgetStyle: "glass", energy: 0.4),
        MoodPreset(id: "ocean", name: "Ocean Calm", emoji: "🌊",
                   palette: p([0.02, 0.08, 0.14], [0.10, 0.40, 0.55], [0.30, 0.85, 0.95], [0.88, 0.98, 1.0]), widgetStyle: "glass", energy: 0.35),
        MoodPreset(id: "sakura", name: "Cherry Blossom", emoji: "🌸",
                   palette: p([0.16, 0.08, 0.12], [0.85, 0.55, 0.65], [1.0, 0.60, 0.75], [1.0, 0.93, 0.95]), widgetStyle: "tinted", energy: 0.5),
        MoodPreset(id: "jazz", name: "Midnight Jazz", emoji: "🎷",
                   palette: p([0.05, 0.04, 0.03], [0.30, 0.20, 0.10], [0.95, 0.70, 0.35], [1.0, 0.90, 0.75]), widgetStyle: "dark", energy: 0.45)
    ]

    static func find(_ id: String) -> MoodPreset {
        for preset in all where preset.id == id { return preset }
        return all[0]
    }
}

/// A point in the day: from this minute on, the sky looks like this.
struct SkyKey {
    let minute: Int
    let name: String
    let symbol: String
    let palette: MoodPalette
}

final class MoodEngine: ObservableObject {
    static let shared = MoodEngine()

    /// The colours right now (fades smoothly from one mood to the next).
    @Published private(set) var palette: MoodPalette
    @Published private(set) var name: String = ""
    @Published private(set) var detail: String = ""
    @Published private(set) var symbol: String = "sparkles"
    @Published private(set) var energy: Double = 0.4
    /// Goes up once each time a new mood is reached (not on every fade step).
    @Published private(set) var version: Int = 0

    private var target: MoodPalette
    private var from: MoodPalette
    private var step: Int = 0
    private let steps: Int = 30
    private var tween: Timer?
    private var clock: Timer?
    private var bag = Set<AnyCancellable>()
    private var started = false

    init() {
        let now: MoodPalette = MoodEngine.sky(at: MoodEngine.minuteNow(), sunrise: 390, sunset: 1110).palette
        palette = now
        target = now
        from = now
    }

    /// Starts listening to everything the mood can come from. Called once at launch.
    func start() {
        guard !started else { return }
        started = true
        let prefs = Prefs.shared
        let media = MediaController.shared
        let weather = WeatherService.shared
        let kick: () -> Void = { [weak self] in
            // @Published sends before values change, so look on the next pass.
            DispatchQueue.main.async { self?.refresh() }
        }
        AlbumTheme.shared.$version.sink { _ in kick() }.store(in: &bag)
        media.$isPlaying.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        media.$title.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        weather.$code.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        weather.$sunset.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        prefs.$moodEnabled.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        prefs.$moodSource.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        prefs.$moodPreset.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        prefs.$moodGlass.removeDuplicates().sink { _ in kick() }.store(in: &bag)
        // The sky changes slowly: look again every minute.
        clock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    // MARK: Working out the mood

    func refresh() {
        let prefs = Prefs.shared
        guard prefs.moodEnabled else {
            if !prefs.moodColors.isEmpty { prefs.moodColors = [] }
            return
        }
        let m: (MoodPalette, String, String, String, Double) = compute(prefs.moodSource)
        let renamed: Bool = m.1 != name
        name = m.1
        detail = m.2
        symbol = m.3
        energy = m.4
        go(to: m.0)
        // A new name without a fade (say, Morning → Midday) still counts as a new mood.
        if renamed && tween == nil { version += 1 }
    }

    /// Palette, name, detail, SF Symbol and energy for a source.
    private func compute(_ source: String) -> (MoodPalette, String, String, String, Double) {
        let media = MediaController.shared
        let hasArt: Bool = media.hasTrack && media.artwork != nil && AlbumTheme.shared.palette != nil
        switch source {
        case "album":
            if hasArt { return album() }
            let s = weatherSky()
            return (s.0, s.1, "No music playing, so following the time of day", s.3, s.4)
        case "time":
            let k = MoodEngine.sky(at: MoodEngine.minuteNow(), sunrise: sunrise, sunset: sunset)
            return (k.palette, k.name, sunDetail(), k.symbol, 0.4)
        case "weather":
            return weatherSky()
        case "wallpaper":
            if Prefs.shared.moodWallpaper || Prefs.shared.albumWallpaper {
                // The wallpaper is GlassMac's own picture then, so it would only chase itself.
                let s = weatherSky()
                return (s.0, s.1, "Your wallpaper is following the mood or the album, so this uses the sky instead", s.3, s.4)
            }
            if let c = wallpaperColors(), c.count == 6 {
                let p = MoodEngine.fromTwo(MoodRGB(r: c[0], g: c[1], b: c[2]), MoodRGB(r: c[3], g: c[4], b: c[5]))
                return (p, "Wallpaper", "Colours taken from your desktop picture", "photo", 0.4)
            }
            return weatherSky()
        case "fixed":
            let preset = MoodPreset.find(Prefs.shared.moodPreset)
            return (preset.palette, preset.name, "A preset mood", "paintpalette", preset.energy)
        default:
            // Automatic: the album while music plays, otherwise the sky and the weather.
            if hasArt && media.isPlaying { return album() }
            return weatherSky()
        }
    }

    private func album() -> (MoodPalette, String, String, String, Double) {
        let media = MediaController.shared
        guard let a = AlbumTheme.shared.palette else { return weatherSky() }
        let p = MoodPalette(deep: MoodRGB(r: a.deep.r, g: a.deep.g, b: a.deep.b),
                            mid: MoodRGB(r: a.body.r, g: a.body.g, b: a.body.b),
                            accent: MoodRGB(r: a.accent.r, g: a.accent.g, b: a.accent.b),
                            light: MoodRGB(r: a.light.r, g: a.light.g, b: a.light.b))
        return (p, media.album.isEmpty ? media.title : media.album, "From the album you're playing", "opticaldisc", media.isPlaying ? 0.7 : 0.4)
    }

    private var wallCache: [Double]?
    private var wallCacheTime = Date.distantPast

    /// Reading the wallpaper is slow, so it's done at most every 10 minutes.
    private func wallpaperColors() -> [Double]? {
        if let c = wallCache, Date().timeIntervalSince(wallCacheTime) < 600 { return c }
        wallCache = WallpaperColors.sample()
        wallCacheTime = Date()
        return wallCache
    }

    private var sunrise: Int { WeatherService.shared.sunrise ?? 390 }
    private var sunset: Int { WeatherService.shared.sunset ?? 1110 }

    private func sunDetail() -> String {
        if WeatherService.shared.sunset == nil {
            return "Set your city under Widgets → Weather for real sunrise and sunset times"
        }
        return "Sunrise " + MoodEngine.clockText(sunrise) + ", sunset " + MoodEngine.clockText(sunset)
    }

    /// The sky for now, coloured by the weather.
    private func weatherSky() -> (MoodPalette, String, String, String, Double) {
        let k = MoodEngine.sky(at: MoodEngine.minuteNow(), sunrise: sunrise, sunset: sunset)
        let w = WeatherService.shared
        guard w.temperature != nil else { return (k.palette, k.name, sunDetail(), k.symbol, 0.4) }
        let code: Int = w.code
        let slate = MoodRGB(r: 0.30, g: 0.38, b: 0.50)
        let ice = MoodRGB(r: 0.82, g: 0.90, b: 0.98)
        switch code {
        case 51...67, 80...82:
            return (k.palette.washed(slate, 0.45), "Rainy " + k.name.lowercased(), "Rain outside, so everything's a little softer", "cloud.rain.fill", 0.25)
        case 95...99:
            return (k.palette.washed(MoodRGB(r: 0.35, g: 0.30, b: 0.55), 0.5), "Stormy " + k.name.lowercased(), "Thunder about", "cloud.bolt.rain.fill", 0.6)
        case 71...77, 85, 86:
            return (k.palette.washed(ice, 0.4), "Snowy " + k.name.lowercased(), "Snow outside, so frosty glass", "cloud.snow.fill", 0.3)
        case 45, 48:
            return (k.palette.desaturated(0.5), "Foggy " + k.name.lowercased(), "Fog outside", "cloud.fog.fill", 0.25)
        case 3:
            return (k.palette.desaturated(0.25), "Cloudy " + k.name.lowercased(), "Clouds overhead", "cloud.fill", 0.35)
        default:
            return (k.palette, k.name, sunDetail(), k.symbol, 0.45)
        }
    }

    // MARK: The sky through the day

    static func minuteNow() -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 12) * 60 + (c.minute ?? 0)
    }

    static func clockText(_ minute: Int) -> String {
        let h: Int = (minute / 60) % 24
        let m: Int = minute % 60
        return String(format: "%d:%02d", h, m)
    }

    static let night = MoodPreset.p([0.04, 0.05, 0.12], [0.12, 0.14, 0.32], [0.45, 0.50, 1.0], [0.80, 0.85, 1.0])
    static let dawn = MoodPreset.p([0.16, 0.08, 0.18], [0.55, 0.30, 0.45], [1.0, 0.55, 0.55], [1.0, 0.86, 0.80])
    static let morning = MoodPreset.p([0.08, 0.14, 0.20], [0.35, 0.55, 0.70], [0.45, 0.80, 1.0], [0.90, 0.97, 1.0])
    static let midday = MoodPreset.p([0.06, 0.14, 0.22], [0.30, 0.60, 0.85], [0.30, 0.75, 1.0], [0.95, 0.98, 1.0])
    static let golden = MoodPreset.p([0.20, 0.10, 0.05], [0.75, 0.45, 0.20], [1.0, 0.62, 0.25], [1.0, 0.90, 0.70])
    static let dusk = MoodPreset.p([0.12, 0.06, 0.16], [0.45, 0.22, 0.45], [0.95, 0.40, 0.60], [1.0, 0.80, 0.85])

    /// Key moments of the day, built around the real sunrise and sunset.
    static func keys(sunrise: Int, sunset: Int) -> [SkyKey] {
        let noon: Int = (sunrise + sunset) / 2
        return [
            SkyKey(minute: max(0, sunrise - 90), name: "Night", symbol: "moon.stars.fill", palette: night),
            SkyKey(minute: sunrise, name: "Dawn", symbol: "sunrise.fill", palette: dawn),
            SkyKey(minute: sunrise + 120, name: "Morning", symbol: "sun.min.fill", palette: morning),
            SkyKey(minute: noon, name: "Midday", symbol: "sun.max.fill", palette: midday),
            SkyKey(minute: sunset - 75, name: "Golden hour", symbol: "sun.haze.fill", palette: golden),
            SkyKey(minute: sunset + 15, name: "Dusk", symbol: "sunset.fill", palette: dusk),
            SkyKey(minute: min(1439, sunset + 110), name: "Night", symbol: "moon.stars.fill", palette: night)
        ]
    }

    /// The sky at a minute of the day, blended between the nearest key moments.
    static func sky(at minute: Int, sunrise: Int, sunset: Int) -> SkyKey {
        let k: [SkyKey] = keys(sunrise: sunrise, sunset: sunset)
        if minute < k[0].minute || minute >= k[k.count - 1].minute {
            return SkyKey(minute: minute, name: "Night", symbol: "moon.stars.fill", palette: night)
        }
        for i in 0..<(k.count - 1) {
            let a: SkyKey = k[i]
            let b: SkyKey = k[i + 1]
            if minute >= a.minute && minute < b.minute {
                let span: Double = Double(max(1, b.minute - a.minute))
                let t: Double = Double(minute - a.minute) / span
                // Ease, so each moment lingers before blending into the next.
                let eased: Double = t * t * (3 - 2 * t)
                let near: SkyKey = t < 0.5 ? a : b
                return SkyKey(minute: minute, name: near.name, symbol: near.symbol, palette: a.palette.mix(b.palette, eased))
            }
        }
        return k[0]
    }

    /// A palette from two picked colours (the wallpaper's).
    static func fromTwo(_ c1: MoodRGB, _ c2: MoodRGB) -> MoodPalette {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c2.ns.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let accentNS = NSColor(deviceHue: h, saturation: min(1, s * 1.25 + 0.1), brightness: max(0.75, v), alpha: 1)
        let accent = MoodRGB(accentNS)
        return MoodPalette(deep: c1.scaled(0.22), mid: c1.mix(c2, 0.4).scaled(0.75), accent: accent, light: c2.mix(MoodRGB.white, 0.75))
    }

    // MARK: Fading between moods

    private func go(to p: MoodPalette) {
        let prefs = Prefs.shared
        if p == target {
            push(prefs)
            return
        }
        tween?.invalidate()
        tween = nil
        // The sky drifts a tiny bit each minute: small changes are just set, without a fade.
        if p.distance(palette) < 0.03 {
            target = p
            palette = p
            push(prefs)
            return
        }
        from = palette
        target = p
        step = 0
        let t = Timer(timeInterval: 1.6 / Double(steps), repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            self.step += 1
            let x: Double = Double(self.step) / Double(self.steps)
            let eased: Double = x * x * (3 - 2 * x)
            self.palette = self.from.mix(self.target, eased)
            // The glass redraws a lot of windows, so it gets every third step (still smooth).
            if self.step % 3 == 0 { self.push(Prefs.shared) }
            if self.step >= self.steps {
                timer.invalidate()
                self.tween = nil
                self.palette = self.target
                self.push(Prefs.shared)
                self.version += 1
            }
        }
        RunLoop.main.add(t, forMode: .common)
        tween = t
    }

    /// Hands the colours to the glass.
    private func push(_ prefs: Prefs) {
        guard prefs.moodEnabled && prefs.moodGlass else {
            if !prefs.moodColors.isEmpty { prefs.moodColors = [] }
            return
        }
        let g: [MoodRGB] = palette.glass
        prefs.moodColors = [g[0].r, g[0].g, g[0].b, g[1].r, g[1].g, g[1].b]
    }

    // MARK: For the Touch Bar and the wallpaper

    /// The Touch Bar glow's colours: the mood's, or the album's when the mood is off.
    static var touchBarColors: [NSColor] {
        let prefs = Prefs.shared
        guard prefs.moodEnabled && prefs.moodTouchBar else { return AlbumTheme.shared.glowColors }
        let p: MoodPalette = MoodEngine.shared.palette
        return AlbumTheme.glow(from: p.accent.ns, and: p.mid.ns)
    }

    /// Applies a preset: its colours, and its widget style.
    func choose(_ preset: MoodPreset) {
        let prefs = Prefs.shared
        prefs.moodEnabled = true
        prefs.moodPreset = preset.id
        prefs.moodSource = "fixed"
        prefs.widgetStyle = preset.widgetStyle
        refresh()
    }
}

// MARK: - Mood views

/// A live swatch of the mood: its colours as a soft gradient, with its name.
struct MoodSwatch: View {
    @ObservedObject var mood = MoodEngine.shared
    var height: CGFloat = 110

    var body: some View {
        let p: MoodPalette = mood.palette
        return ZStack(alignment: .bottomLeading) {
            Rectangle().fill(p.deep.color)
            ColorPool(color: p.mid.color, center: UnitPoint(x: 0.2, y: 0.3), endRadius: 260)
            ColorPool(color: p.accent.color.opacity(0.9), center: UnitPoint(x: 0.75, y: 0.6), endRadius: 200)
            ColorPool(color: p.light.color.opacity(0.5), center: UnitPoint(x: 0.95, y: 0.0), endRadius: 160)
            HStack(spacing: 10) {
                Image(systemName: mood.symbol)
                    .font(.system(size: 22, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(mood.name.isEmpty ? "Mood" : mood.name)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text(mood.detail)
                        .font(.system(size: 11, weight: .medium))
                        .opacity(0.8)
                        .lineLimit(2)
                }
            }
            .foregroundColor(p.light.color)
            .shadow(color: Color.black.opacity(0.35), radius: 4, x: 0, y: 1)
            .padding(14)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
    }
}

/// The day as a strip of colour, with a marker at the current time.
struct MoodTimeline: View {
    @ObservedObject var weather = WeatherService.shared

    var body: some View {
        let rise: Int = weather.sunrise ?? 390
        let set: Int = weather.sunset ?? 1110
        let now: Int = MoodEngine.minuteNow()
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(0..<48, id: \.self) { i in
                            Rectangle().fill(MoodEngine.sky(at: i * 30 + 15, sunrise: rise, sunset: set).palette.accent.color)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Capsule().fill(Color.white)
                        .frame(width: 3, height: 26)
                        .shadow(color: Color.black.opacity(0.4), radius: 2, x: 0, y: 0)
                        .offset(x: geo.size.width * CGFloat(now) / 1440 - 1.5)
                }
            }
            .frame(height: 26)
            HStack {
                Text("Midnight")
                Spacer()
                Text("Sunrise " + MoodEngine.clockText(rise))
                Spacer()
                Text("Sunset " + MoodEngine.clockText(set))
                Spacer()
                Text("Midnight")
            }
            .font(.system(size: 10))
            .foregroundColor(.secondary)
        }
    }
}

struct MoodPresetTile: View {
    let preset: MoodPreset
    @ObservedObject var prefs = Prefs.shared
    @State private var hover = false

    var body: some View {
        let on: Bool = prefs.moodSource == "fixed" && prefs.moodPreset == preset.id
        let p: MoodPalette = preset.palette
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                LinearGradient(gradient: Gradient(colors: [p.deep.color, p.mid.color, p.accent.color]),
                               startPoint: .bottomLeading, endPoint: .topTrailing)
                Text(preset.emoji).font(.system(size: 22))
            }
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(on ? Color.white : Color.white.opacity(0.15), lineWidth: on ? 2 : 1))
            Text(preset.name).font(.system(size: 12, weight: on ? .bold : .medium))
        }
        .scaleEffect(hover ? 1.03 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hover)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { MoodEngine.shared.choose(preset) }
    }
}

struct MoodPage: View {
    @ObservedObject var prefs = Prefs.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Hint("New in GlassMac 5: your Mac has a mood. It comes from your music, the sky outside or a preset, and the glass, island, Touch Bar and wallpaper all follow it.")
            SettingsCard("Mood") {
                Toggle("Let GlassMac follow a mood", isOn: $prefs.moodEnabled)
                MoodSwatch()
                Picker("Mood comes from", selection: $prefs.moodSource) {
                    Text("Automatic (music, otherwise the sky)").tag("auto")
                    Text("The album that's playing").tag("album")
                    Text("The time of day").tag("time")
                    Text("The weather and the sky").tag("weather")
                    Text("My wallpaper").tag("wallpaper")
                    Text("A preset").tag("fixed")
                }
                .frame(width: 380)
            }
            SettingsCard("Presets") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(MoodPreset.all) { preset in
                        MoodPresetTile(preset: preset)
                    }
                }
                Hint("A preset sets the mood's colours and the widget style in one click.")
            }
            SettingsCard("Your day") {
                MoodTimeline()
                Hint("When there's no music, the mood follows the sky: dawn, morning, midday, golden hour, dusk and night. With your city set under Widgets → Weather, it uses your real sunrise and sunset, and rain, snow or fog soften it.")
            }
            SettingsCard("What follows the mood") {
                Toggle("Glass colour", isOn: $prefs.moodGlass)
                Toggle("A soft glow around the Dynamic Island", isOn: $prefs.moodIsland)
                Toggle("Touch Bar glow", isOn: $prefs.moodTouchBar)
                Toggle("Wallpaper: a soft gradient in the mood's colours", isOn: $prefs.moodWallpaper)
                Hint("With Album wallpaper on too (Music & Siri page), the album cover wins while music plays, and the mood gradient takes over when it stops. Your own wallpaper is saved and comes back when you turn both off.")
            }
        }
    }
}

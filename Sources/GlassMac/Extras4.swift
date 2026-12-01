import SwiftUI
import AppKit
import IOKit.pwr_mgt

// MARK: - Hide menu bar icons (like Ice / Bartender)

/// Adds a ‹ button to the menu bar. Hold ⌘ and drag icons to the left of the thin divider:
/// clicking ‹ tucks them all away, clicking › brings them back.
final class MenuBarHider {
    static let shared = MenuBarHider()

    private var toggleItem: NSStatusItem?
    private var divider: NSStatusItem?
    private(set) var collapsed = false
    private var autoCollapse: DispatchWorkItem?

    func setEnabled(_ on: Bool) {
        if on && toggleItem == nil {
            // Created first = further right. The divider sits just left of the toggle.
            let t = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            t.autosaveName = "GlassMacHiderToggle"
            t.button?.target = self
            t.button?.action = #selector(toggle)
            toggleItem = t
            let d = NSStatusBar.system.statusItem(withLength: 10)
            d.autosaveName = "GlassMacHiderDivider"
            divider = d
            setCollapsed(true)
        } else if !on, let t = toggleItem {
            NSStatusBar.system.removeStatusItem(t)
            if let d = divider { NSStatusBar.system.removeStatusItem(d) }
            toggleItem = nil
            divider = nil
        }
    }

    @objc func toggle() { setCollapsed(!collapsed) }

    func setCollapsed(_ c: Bool) {
        collapsed = c
        toggleItem?.button?.image = NSImage(systemSymbolName: c ? "chevron.left" : "chevron.right",
                                            accessibilityDescription: c ? "Show hidden icons" : "Hide icons")
        if c {
            // A huge, empty divider pushes everything to its left off the screen.
            divider?.length = 10_000
            divider?.button?.image = nil
        } else {
            divider?.length = 10
            divider?.button?.image = NSImage(systemSymbolName: "poweron", accessibilityDescription: "Divider")
            divider?.button?.alphaValue = 0.4
            // Tuck them away again after a while.
            autoCollapse?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.setCollapsed(true) }
            autoCollapse = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
        }
    }
}

// MARK: - Keep Awake (like Amphetamine / caffeinate)

final class KeepAwake: ObservableObject {
    static let shared = KeepAwake()
    @Published private(set) var isOn = false
    private var assertion: IOPMAssertionID = 0

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard !isOn else { return }
        let ok = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                             IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                             "GlassMac Keep Awake" as CFString, &assertion)
        isOn = ok == kIOReturnSuccess
        if isOn { IslandCenter.shared.show(IslandActivity(symbol: "eye.fill", title: "Keep Awake on", subtitle: "Your Mac won't sleep", tint: .orange, kind: "awake")) }
    }

    func stop() {
        guard isOn else { return }
        IOPMAssertionRelease(assertion)
        isOn = false
        IslandCenter.shared.show(IslandActivity(symbol: "moon.zzz.fill", title: "Keep Awake off", subtitle: "Your Mac can sleep normally", tint: .purple, kind: "awake"))
    }
}

// MARK: - Network speed (like iStat / Stats)

final class NetworkSpeed: ObservableObject {
    static let shared = NetworkSpeed()
    @Published var down: Double = 0   // bytes per second
    @Published var downHistory: [Double] = []   // last minute, for the Network widget
    @Published var up: Double = 0
    private var last: (inB: UInt64, outB: UInt64, at: Date)?
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }
    }

    private func sample() {
        guard let now = NetworkSpeed.totals() else { return }
        if let l = last {
            let dt = Date().timeIntervalSince(l.at)
            if dt > 0, now.inB >= l.inB, now.outB >= l.outB {
                down = Double(now.inB - l.inB) / dt
                downHistory.append(down)
                if downHistory.count > 30 { downHistory.removeFirst() }
                up = Double(now.outB - l.outB) / dt
            }
        }
        last = (now.inB, now.outB, Date())
    }

    static func totals() -> (inB: UInt64, outB: UInt64)? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var inB: UInt64 = 0
        var outB: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
                let name = String(cString: ifa.ifa_name)
                if !name.hasPrefix("lo") {
                    let d = data.assumingMemoryBound(to: if_data.self).pointee
                    inB += UInt64(d.ifi_ibytes)
                    outB += UInt64(d.ifi_obytes)
                }
            }
            ptr = ifa.ifa_next
        }
        return (inB, outB)
    }

    static func format(_ bytesPerSecond: Double) -> String {
        let kb = bytesPerSecond / 1024
        if kb < 1 { return "0 KB/s" }
        if kb < 1000 { return String(format: "%.0f KB/s", kb) }
        return String(format: "%.1f MB/s", kb / 1024)
    }
}

// MARK: - Weather (free Open-Meteo service, no account needed)

final class WeatherService: ObservableObject {
    static let shared = WeatherService()

    @Published var temperature: Double?
    @Published var code: Int = 0
    @Published var high: Double?
    @Published var low: Double?
    @Published var place = ""
    @Published var isDay = true
    @Published var error: String?
    /// Today's sunrise and sunset, in minutes after midnight (local time where the city is).
    @Published var sunrise: Int?
    @Published var sunset: Int?

    private var timer: Timer?
    private var coords: (lat: Double, lon: Double, city: String)?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20 * 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    var unitSymbol: String { Prefs.shared.useCelsius ? "°C" : "°F" }

    func refresh() {
        let city = Prefs.shared.weatherCity.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty else { temperature = nil; error = nil; return }
        if let c = coords, c.city == city {
            fetch(lat: c.lat, lon: c.lon)
            return
        }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
        guard let url = comps.url else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (json["results"] as? [[String: Any]])?.first,
                  let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else {
                DispatchQueue.main.async { self.error = "Couldn't find \"\(city)\"" }
                return
            }
            let name = first["name"] as? String ?? city
            DispatchQueue.main.async {
                self.coords = (lat, lon, city)
                self.place = name
                self.fetch(lat: lat, lon: lon)
            }
        }.resume()
    }

    private func fetch(lat: Double, lon: Double) {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "temperature_unit", value: Prefs.shared.useCelsius ? "celsius" : "fahrenheit")
        ]
        guard let url = comps.url else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any] else {
                DispatchQueue.main.async { self.error = "Weather is unavailable right now" }
                return
            }
            let daily = json["daily"] as? [String: Any]
            DispatchQueue.main.async {
                self.error = nil
                self.temperature = (current["temperature_2m"] as? NSNumber)?.doubleValue
                self.code = (current["weather_code"] as? NSNumber)?.intValue ?? 0
                self.isDay = ((current["is_day"] as? NSNumber)?.intValue ?? 1) == 1
                self.high = ((daily?["temperature_2m_max"] as? [NSNumber])?.first)?.doubleValue
                self.low = ((daily?["temperature_2m_min"] as? [NSNumber])?.first)?.doubleValue
                self.sunrise = WeatherService.minutes((daily?["sunrise"] as? [String])?.first)
                self.sunset = WeatherService.minutes((daily?["sunset"] as? [String])?.first)
            }
        }.resume()
    }

    /// "2026-12-01T07:12" → 432 (minutes after midnight).
    static func minutes(_ iso: String?) -> Int? {
        guard let s = iso, let t = s.split(separator: "T").last else { return nil }
        let parts = t.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    /// SF Symbol and words for the WMO weather code Open-Meteo returns.
    var symbol: String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var summary: String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Foggy"
        case 51...57: return "Drizzle"
        case 61...67: return "Rain"
        case 71...77: return "Snow"
        case 80...82: return "Showers"
        case 85, 86: return "Snow showers"
        case 95...99: return "Thunderstorms"
        default: return ""
        }
    }

    /// Colours for the widget's glass, by weather.
    var colors: [Color] {
        if !isDay { return [Color(red: 0.15, green: 0.18, blue: 0.45), Color(red: 0.35, green: 0.25, blue: 0.6)] }
        switch code {
        case 0, 1: return [Color(red: 0.25, green: 0.6, blue: 1.0), Color(red: 1.0, green: 0.8, blue: 0.35)]
        case 61...67, 80...82, 95...99: return [Color(red: 0.3, green: 0.4, blue: 0.55), Color(red: 0.45, green: 0.55, blue: 0.7)]
        case 71...77, 85, 86: return [Color(red: 0.7, green: 0.8, blue: 0.95), Color.white]
        default: return [Color(red: 0.45, green: 0.6, blue: 0.8), Color(red: 0.7, green: 0.75, blue: 0.85)]
        }
    }

    func format(_ t: Double?) -> String {
        guard let t = t else { return "--" }
        return "\(Int(t.rounded()))°"
    }
}

struct WeatherWidget: View {
    @ObservedObject var weather = WeatherService.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Group {
            if prefs.weatherCity.trimmingCharacters(in: .whitespaces).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "cloud.sun.fill").renderingMode(.original).font(.system(size: 26))
                    Text("Set your city in Settings → Widgets to see the weather.")
                        .font(.system(size: 12)).opacity(0.75)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let err = weather.error {
                Text(err).font(.system(size: 12)).opacity(0.75)
            } else {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(weather.place.isEmpty ? prefs.weatherCity : weather.place)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(weather.format(weather.temperature))
                            .font(.system(size: 42, weight: .light, design: .rounded))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Image(systemName: weather.symbol)
                            .renderingMode(.original)
                            .font(.system(size: 30))
                        Text(weather.summary).font(.system(size: 11, weight: .medium))
                        Text("H:\(weather.format(weather.high))  L:\(weather.format(weather.low))")
                            .font(.system(size: 11)).opacity(0.75)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

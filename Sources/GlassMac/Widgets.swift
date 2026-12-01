import SwiftUI
import AppKit

enum WidgetKind: String, CaseIterable, Identifiable {
    case greeting, nowPlaying, weather, clock, calendar, battery, system, storage, note
    case news, mixer, vinyl, focus, countdown, worldClock, analogClock, quote, network

    var id: String { rawValue }

    var title: String {
        switch self {
        case .greeting: return "Greeting"
        case .nowPlaying: return "Now Playing"
        case .storage: return "Storage"
        case .clock: return "Clock"
        case .calendar: return "Calendar"
        case .battery: return "Battery"
        case .system: return "System"
        case .note: return "Sticky Note"
        case .weather: return "Weather"
        case .news: return "News"
        case .mixer: return "Audio Mixer"
        case .vinyl: return "Vinyl"
        case .focus: return "Focus Timer"
        case .countdown: return "Countdown"
        case .worldClock: return "World Clock"
        case .analogClock: return "Analog Clock"
        case .quote: return "Daily Quote"
        case .network: return "Network"
        }
    }

    var symbol: String {
        switch self {
        case .greeting: return "hand.wave"
        case .nowPlaying: return "music.note"
        case .storage: return "internaldrive"
        case .clock: return "clock"
        case .calendar: return "calendar"
        case .battery: return "battery.100"
        case .system: return "cpu"
        case .note: return "note.text"
        case .weather: return "cloud.sun"
        case .news: return "newspaper"
        case .mixer: return "slider.vertical.3"
        case .vinyl: return "opticaldisc"
        case .focus: return "timer"
        case .countdown: return "hourglass"
        case .worldClock: return "globe"
        case .analogClock: return "clock.fill"
        case .quote: return "quote.bubble"
        case .network: return "wifi"
        }
    }

    /// Size of the glass card itself.
    var size: CGSize {
        switch self {
        case .greeting: return CGSize(width: 230, height: 100)
        case .nowPlaying: return CGSize(width: 300, height: 196)
        case .storage: return CGSize(width: 230, height: 110)
        case .clock: return CGSize(width: 230, height: 120)
        case .calendar: return CGSize(width: 230, height: 215)
        case .battery: return CGSize(width: 230, height: 110)
        case .system: return CGSize(width: 230, height: 120)
        case .note: return CGSize(width: 230, height: 180)
        case .weather: return CGSize(width: 260, height: 120)
        case .news: return CGSize(width: 300, height: 190)
        case .mixer: return CGSize(width: 280, height: 190)
        case .vinyl: return CGSize(width: 330, height: 164)
        case .focus: return CGSize(width: 250, height: 120)
        case .countdown: return CGSize(width: 200, height: 130)
        case .worldClock: return CGSize(width: 250, height: 140)
        case .analogClock: return CGSize(width: 190, height: 190)
        case .quote: return CGSize(width: 260, height: 140)
        case .network: return CGSize(width: 230, height: 120)
        }
    }

    static let margin: CGFloat = 22   // room for the shadow around the card

    /// Small / Normal / Big, from Settings → Widgets.
    static var scale: CGFloat {
        switch Prefs.shared.widgetSize {
        case "small": return 0.85
        case "large": return 1.2
        default: return 1
        }
    }

    var windowSize: CGSize {
        let s: CGFloat = WidgetKind.scale
        return CGSize(width: size.width * s + WidgetKind.margin * 2, height: size.height * s + WidgetKind.margin * 2)
    }
}

/// Glass card wrapper shared by every widget. Drag anywhere on the glass to move it.
struct WidgetCard<Content: View>: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var media = MediaController.shared
    @ObservedObject var weather = WeatherService.shared
    let kind: WidgetKind
    let content: Content
    @State private var appeared = false

    init(kind: WidgetKind, @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.content = content()
    }

    private var glowColors: [Color] {
        switch kind {
        case .nowPlaying, .vinyl: return media.artworkColors
        case .weather: return weather.temperature == nil ? [] : weather.colors
        default: return prefs.widgetStyle == "tinted" ? prefs.tintColors : []
        }
    }

    /// "Dark" style: smoky glass with white text.
    private var dark: Bool { prefs.widgetStyle == "dark" }

    var body: some View {
        let s: CGFloat = WidgetKind.scale
        let w: CGFloat = kind.size.width
        let h: CGFloat = kind.size.height
        let radius: CGFloat = CGFloat(prefs.cornerRadius)
        let smoke: Double = dark ? 0.45 : 0
        let text: Color = dark ? .white : .primary
        return content
            .padding(16)
            .frame(width: w, height: h, alignment: .topLeading)
            .foregroundColor(text)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black.opacity(smoke)))
            .liquidGlass(radius: radius, draggable: true, shadow: 12, glow: glowColors)
            .scaleEffect(appeared ? s : s * 0.9)
            .frame(width: w * s, height: h * s)
            .opacity(appeared ? 1 : 0)
            .padding(WidgetKind.margin)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { appeared = true }
            }
    }
}

struct WidgetView: View {
    let kind: WidgetKind

    var body: some View {
        WidgetCard(kind: kind) {
            switch kind {
            case .greeting: GreetingWidget()
            case .nowPlaying: NowPlayingWidget()
            case .storage: StorageWidget()
            case .clock: ClockWidget()
            case .calendar: CalendarWidget()
            case .battery: BatteryWidget()
            case .system: SystemWidget()
            case .note: NoteWidget()
            case .weather: WeatherWidget()
            case .news: NewsWidget()
            case .mixer: MixerWidget()
            case .vinyl: VinylWidget()
            case .focus: FocusWidget()
            case .countdown: CountdownWidget()
            case .worldClock: WorldClockWidget()
            case .analogClock: AnalogClockWidget()
            case .quote: QuoteWidget()
            case .network: NetworkWidget()
            }
        }
    }
}

// MARK: - Clock

struct ClockWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(timeText)
                .font(.system(size: 46, weight: .light, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(dateText)
                .font(.system(size: 14, weight: .semibold))
                .opacity(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var timeText: String {
        let f = DateFormatter()
        f.dateFormat = prefs.use24Hour ? "HH:mm" : "h:mm"
        return f.string(from: stats.now)
    }

    private var dateText: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, d MMMM"
        return f.string(from: stats.now)
    }
}

// MARK: - Calendar

struct CalendarWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        let cal = Calendar.current
        let now = stats.now
        let first = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let offset = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let today = cal.component(.day, from: now)
        let cells: [Int] = Array(repeating: 0, count: offset) + Array(1...days)
        let symbols = rotatedWeekdaySymbols(cal)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

        return VStack(alignment: .leading, spacing: 6) {
            Text(monthTitle(now))
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(prefs.glassTint == .clear ? .primary : prefs.tintAccent)
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(0..<7, id: \.self) { i in
                    Text(symbols[i])
                        .font(.system(size: 10, weight: .semibold))
                        .opacity(0.6)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    ZStack {
                        if day == today {
                            Circle().fill(prefs.glassTint == .clear ? Color.red : prefs.tintAccent)
                        }
                        Text(day == 0 ? "" : "\(day)")
                            .font(.system(size: 11, weight: day == today ? .bold : .regular))
                            .foregroundColor(day == today ? .white : .primary)
                    }
                    .frame(width: 22, height: 20)
                }
            }
        }
    }

    private func monthTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f.string(from: date).uppercased()
    }

    private func rotatedWeekdaySymbols(_ cal: Calendar) -> [String] {
        let s = cal.veryShortWeekdaySymbols
        let start = cal.firstWeekday - 1
        return Array(s[start...] + s[..<start])
    }
}

// MARK: - Battery

struct BatteryWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        let pct = stats.batteryPercent ?? 100
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.15), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: CGFloat(pct) / 100)
                    .stroke(
                        LinearGradient(gradient: Gradient(colors: ringColors(pct)), startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: stats.charging ? "bolt.fill" : "laptopcomputer")
                    .font(.system(size: 16, weight: .semibold))
            }
            .frame(width: 66, height: 66)

            VStack(alignment: .leading, spacing: 2) {
                Text(stats.batteryPercent == nil ? "—" : "\(pct)%")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text(stats.batteryPercent == nil ? "No battery" : (stats.charging ? "Charging" : "On battery"))
                    .font(.system(size: 12, weight: .medium))
                    .opacity(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func ringColors(_ pct: Int) -> [Color] {
        if pct <= 15 { return [Color.red, Color.orange] }
        if prefs.glassTint == .clear { return [Color.green, Color.mint2] }
        return prefs.tintColors
    }
}

private extension Color {
    static let mint2 = Color(red: 0.55, green: 0.95, blue: 0.80)
}

// MARK: - System

struct SystemWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "cpu")
                Text("CPU").fontWeight(.bold)
                Spacer()
                Text("\(Int(stats.cpu * 100))%").font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(gradient: Gradient(colors: prefs.glassTint == .clear ? [Color.blue, Color.purple] : prefs.tintColors),
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * CGFloat(stats.cpu)))
                        .animation(.easeInOut(duration: 0.6), value: stats.cpu)
                }
            }
            .frame(height: 8)
            Text("Up \(uptime) · \(memory) RAM")
                .font(.system(size: 12))
                .opacity(0.75)
            Text(osVersion)
                .font(.system(size: 11))
                .opacity(0.6)
                .lineLimit(1)
        }
    }

    private var uptime: String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        return "\(h)h \(m)m"
    }

    private var memory: String {
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        return "\(Int(gb.rounded())) GB"
    }

    private var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}

// MARK: - Sticky note

struct NoteWidget: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "note.text")
                Text("Note").fontWeight(.bold)
            }
            ClearTextEditor(text: $prefs.noteText)
        }
    }
}

/// A text box with a see-through background so the glass shows behind it.
struct ClearTextEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        if let tv = scroll.documentView as? NSTextView {
            tv.drawsBackground = false
            tv.isRichText = false
            tv.font = NSFont.systemFont(ofSize: 14)
            tv.textColor = NSColor.labelColor
            tv.delegate = context.coordinator
            tv.string = text
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if let tv = scroll.documentView as? NSTextView, tv.string != text {
            tv.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ClearTextEditor
        init(_ parent: ClearTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
        }
    }
}

// MARK: - Greeting

struct GreetingWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        let hour = Calendar.current.component(.hour, from: stats.now)
        let (text, emoji): (String, String) = {
            switch hour {
            case 5..<12: return ("Good morning", "☀️")
            case 12..<17: return ("Good afternoon", "🌤️")
            case 17..<22: return ("Good evening", "🌆")
            default: return ("Good night", "🌙")
            }
        }()
        let first = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        return HStack(spacing: 12) {
            Text(emoji).font(.system(size: 36))
            VStack(alignment: .leading, spacing: 2) {
                Text(first.isEmpty ? text : "\(text),")
                    .font(.system(size: 15, weight: .medium))
                    .opacity(0.8)
                if !first.isEmpty {
                    Text(first)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Storage

struct StorageWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        let (free, total) = StorageWidget.diskSpace()
        let used = total > 0 ? 1 - free / total : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "internaldrive")
                Text("Macintosh HD").fontWeight(.bold).lineLimit(1)
                Spacer()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(gradient: Gradient(colors: used > 0.9 ? [Color.orange, Color.red]
                                                                : (prefs.glassTint == .clear ? [Color.blue, Color.purple] : prefs.tintColors)),
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * CGFloat(used)))
                }
            }
            .frame(height: 8)
            Text("\(StorageWidget.gb(free)) free of \(StorageWidget.gb(total))")
                .font(.system(size: 12))
                .opacity(0.75)
        }
    }

    static func diskSpace() -> (free: Double, total: Double) {
        let url = URL(fileURLWithPath: "/")
        if let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
           let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity {
            return (Double(free), Double(total))
        }
        return (0, 0)
    }

    static func gb(_ bytes: Double) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: Int64(bytes))
    }
}

// MARK: - Calendar dropdown under the top bar clock

struct CalendarDropdownView: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared
    static let windowSize = CGSize(width: 230 + 44, height: 300 + 44)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(stats.timeString(use24Hour: prefs.use24Hour))
                .font(.system(size: 32, weight: .light, design: .rounded))
            CalendarWidget()
        }
        .padding(16)
        .frame(width: 230, height: 300, alignment: .topLeading)
        .foregroundColor(.primary)
        .liquidGlass(radius: CGFloat(prefs.cornerRadius), shadow: 12)
        .padding(22)
    }
}

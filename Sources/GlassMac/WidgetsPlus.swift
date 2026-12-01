import SwiftUI
import AppKit
import CoreAudio

// MARK: - Presets ("Music Lover", "News Lover"…)

struct WidgetPreset: Identifiable {
    let name: String
    let emoji: String
    let blurb: String
    let kinds: [WidgetKind]
    var id: String { name }

    static let all: [WidgetPreset] = [
        WidgetPreset(name: "Music Lover", emoji: "🎧", blurb: "Vinyl, the player and a mixer. Try Vinyl Mode too (⌃⌥R)",
                     kinds: [.vinyl, .nowPlaying, .mixer, .clock]),
        WidgetPreset(name: "News Lover", emoji: "📰", blurb: "Headlines, weather and your day",
                     kinds: [.news, .weather, .clock, .calendar]),
        WidgetPreset(name: "Productivity", emoji: "✅", blurb: "Focus timer, calendar and notes",
                     kinds: [.focus, .calendar, .note, .system]),
        WidgetPreset(name: "Student", emoji: "🎓", blurb: "Exam countdown, focus timer and a daily quote",
                     kinds: [.countdown, .focus, .calendar, .note, .quote]),
        WidgetPreset(name: "Gamer", emoji: "🎮", blurb: "CPU, network, mixer and battery",
                     kinds: [.system, .network, .mixer, .battery]),
        WidgetPreset(name: "Traveller", emoji: "✈️", blurb: "World clocks, weather and battery",
                     kinds: [.worldClock, .weather, .calendar, .battery]),
        WidgetPreset(name: "Minimal", emoji: "🌿", blurb: "Just a beautiful clock and the weather",
                     kinds: [.analogClock, .weather]),
        WidgetPreset(name: "Clear desk", emoji: "🧼", blurb: "No widgets at all", kinds: [])
    ]

    func apply() {
        var names: [String] = []
        for k in kinds { names.append(k.rawValue) }
        Prefs.shared.enabledWidgets = names
        // Fresh starting spots so the new set lands neatly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .glassMacResetWidgets, object: nil)
        }
    }
}

// MARK: - News (free RSS feeds, no account)

struct NewsItem: Identifiable {
    let id = UUID()
    let title: String
    let link: String
}

final class NewsService: NSObject, ObservableObject, XMLParserDelegate {
    static let shared = NewsService()

    static let sources: [(id: String, name: String, url: String)] = [
        ("bbc", "BBC News", "https://feeds.bbci.co.uk/news/rss.xml"),
        ("bbctech", "BBC Technology", "https://feeds.bbci.co.uk/news/technology/rss.xml"),
        ("npr", "NPR", "https://feeds.npr.org/1001/rss.xml"),
        ("verge", "The Verge", "https://www.theverge.com/rss/index.xml"),
        ("hn", "Hacker News", "https://hnrss.org/frontpage"),
        ("9to5mac", "9to5Mac", "https://9to5mac.com/feed/")
    ]

    @Published var items: [NewsItem] = []
    @Published var loading = false
    private var timer: Timer?

    // Parser state
    private var parsed: [NewsItem] = []
    private var inItem = false
    private var element = ""
    private var title = ""
    private var link = ""

    override init() {
        super.init()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    static func source(_ id: String) -> (id: String, name: String, url: String) {
        for s in sources where s.id == id { return s }
        return sources[0]
    }

    var sourceName: String { NewsService.source(Prefs.shared.newsSource).name }

    func refresh() {
        guard Prefs.shared.isWidgetOn(.news), let url = URL(string: NewsService.source(Prefs.shared.newsSource).url) else { return }
        loading = true
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self else { return }
            var result: [NewsItem] = []
            if let data = data {
                let parser = XMLParser(data: data)
                self.parsed = []
                parser.delegate = self
                parser.parse()
                result = self.parsed
            }
            DispatchQueue.main.async {
                self.loading = false
                if !result.isEmpty { self.items = Array(result.prefix(12)) }
            }
        }.resume()
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        element = name
        if name == "item" || name == "entry" {
            inItem = true
            title = ""
            link = ""
        }
        // Atom feeds put the link in an attribute.
        if inItem && name == "link", let href = attributes["href"], link.isEmpty { link = href }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem else { return }
        if element == "title" { title += string }
        if element == "link" { link += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard inItem, element == "title", let s = String(data: CDATABlock, encoding: .utf8) else { return }
        title += s
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "item" || name == "entry" {
            inItem = false
            let t: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let l: String = link.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { parsed.append(NewsItem(title: t, link: l)) }
        }
        element = ""
    }
}

struct NewsWidget: View {
    @ObservedObject var news = NewsService.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "newspaper.fill")
                Text(news.sourceName).font(.system(size: 13, weight: .bold))
                Spacer()
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(news.loading ? 0.3 : 0.6)
                    .onTapGesture { news.refresh() }
            }
            if news.items.isEmpty {
                Text(news.loading ? "Loading headlines…" : "Headlines will appear here when you're online.")
                    .font(.system(size: 12)).opacity(0.7)
            } else {
                ForEach(Array(news.items.prefix(4))) { item in
                    NewsRow(item: item)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { if news.items.isEmpty { news.refresh() } }
    }
}

struct NewsRow: View {
    let item: NewsItem
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().frame(width: 4, height: 4).padding(.top, 6).opacity(0.6)
            Text(item.title)
                .font(.system(size: 12, weight: .medium))
                .underline(hovering)
                .lineLimit(2)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            if let url = URL(string: item.link) { NSWorkspace.shared.open(url) }
        }
    }
}

// MARK: - Audio mixer

/// Volume, mute, microphone and which speakers/mic to use. macOS doesn't let apps change each
/// other's volume without installing an audio driver, so per-app volume is limited to Music/Spotify.
final class AudioMixer: ObservableObject {
    static let shared = AudioMixer()

    struct Device: Identifiable {
        let id: AudioDeviceID
        let name: String
    }

    @Published var output: Double = 50      // 0...100
    @Published var input: Double = 50
    @Published var muted = false
    @Published var outputs: [Device] = []
    @Published var inputs: [Device] = []
    @Published var currentOutput: AudioDeviceID = 0
    @Published var currentInput: AudioDeviceID = 0
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard Prefs.shared.isWidgetOn(.mixer) else { return }
            self?.refresh()
        }
    }

    func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let out: Double = Double(AudioMixer.script("output volume of (get volume settings)")) ?? 50
            let inp: Double = Double(AudioMixer.script("input volume of (get volume settings)")) ?? 50
            let mute: Bool = AudioMixer.script("output muted of (get volume settings)") == "true"
            let outs: [Device] = AudioMixer.devices(output: true)
            let ins: [Device] = AudioMixer.devices(output: false)
            let curOut: AudioDeviceID = AudioMixer.defaultDevice(output: true)
            let curIn: AudioDeviceID = AudioMixer.defaultDevice(output: false)
            DispatchQueue.main.async {
                self.output = out
                self.input = inp
                self.muted = mute
                self.outputs = outs
                self.inputs = ins
                self.currentOutput = curOut
                self.currentInput = curIn
            }
        }
    }

    func setOutput(_ v: Double) {
        output = v
        let n: Int = Int(v.rounded())
        DispatchQueue.global(qos: .userInitiated).async { _ = AudioMixer.script("set volume output volume \(n)") }
    }

    func setInput(_ v: Double) {
        input = v
        let n: Int = Int(v.rounded())
        DispatchQueue.global(qos: .userInitiated).async { _ = AudioMixer.script("set volume input volume \(n)") }
    }

    func toggleMute() {
        muted.toggle()
        let flag: String = muted ? "true" : "false"
        DispatchQueue.global(qos: .userInitiated).async { _ = AudioMixer.script("set volume output muted \(flag)") }
    }

    func use(_ device: Device, output: Bool) {
        var id: AudioDeviceID = device.id
        var addr = AudioObjectPropertyAddress(
            mSelector: output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMaster)
        let size: UInt32 = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &id)
        if output { currentOutput = device.id } else { currentInput = device.id }
        IslandCenter.shared.show(IslandActivity(symbol: output ? "speaker.wave.2.fill" : "mic.fill",
                                                title: output ? "Sound out" : "Microphone", subtitle: device.name,
                                                tint: Color(red: 0.35, green: 0.85, blue: 1.0)))
        refresh()
    }

    var currentOutputName: String {
        for d in outputs where d.id == currentOutput { return d.name }
        return "Speakers"
    }

    var currentInputName: String {
        for d in inputs where d.id == currentInput { return d.name }
        return "Microphone"
    }

    // MARK: Helpers

    static func script(_ source: String) -> String {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return result?.stringValue ?? ""
    }

    static func defaultDevice(output: Bool) -> AudioDeviceID {
        var id: AudioDeviceID = 0
        var size: UInt32 = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMaster)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    static func devices(output: Bool) -> [Device] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMaster)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        let count: Int = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        var result: [Device] = []
        for id in ids where hasStreams(id, output: output) {
            result.append(Device(id: id, name: name(of: id)))
        }
        return result
    }

    static func hasStreams(_ id: AudioDeviceID, output: Bool) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                              mScope: output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput,
                                              mElement: kAudioObjectPropertyElementMaster)
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)
        return status == noErr && size > 0
    }

    static func name(of id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMaster)
        var name: Unmanaged<CFString>?
        var size: UInt32 = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let n = name else { return "Audio device" }
        return n.takeRetainedValue() as String
    }
}

struct MixerWidget: View {
    @ObservedObject var mixer = AudioMixer.shared
    @ObservedObject var media = MediaController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: "slider.vertical.3")
                Text("Mixer").font(.system(size: 13, weight: .bold))
                Spacer()
                Image(systemName: mixer.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundColor(mixer.muted ? .red : .primary)
                    .onTapGesture { mixer.toggleMute() }
                    .help(mixer.muted ? "Unmute" : "Mute")
            }
            MixerSlider(symbol: "speaker.wave.2", label: "Mac",
                        value: Binding(get: { mixer.output }, set: { mixer.setOutput($0) }))
            if media.hasTrack {
                MixerSlider(symbol: "music.note", label: media.player == .spotify ? "Spotify" : "Music",
                            value: Binding(get: { media.volume }, set: { media.setVolume($0) }))
            }
            MixerSlider(symbol: "mic", label: "Mic",
                        value: Binding(get: { mixer.input }, set: { mixer.setInput($0) }))
            HStack(spacing: 8) {
                MenuButton(mixer.currentOutputName) {
                    ForEach(mixer.outputs) { d in
                        Button(d.name) { mixer.use(d, output: true) }
                    }
                }
                .menuButtonStyle(BorderlessButtonMenuButtonStyle())
                MenuButton(mixer.currentInputName) {
                    ForEach(mixer.inputs) { d in
                        Button(d.name) { mixer.use(d, output: false) }
                    }
                }
                .menuButtonStyle(BorderlessButtonMenuButtonStyle())
            }
            .font(.system(size: 11))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { mixer.refresh() }
    }
}

struct MixerSlider: View {
    let symbol: String
    let label: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16)
            Text(label).font(.system(size: 11, weight: .medium)).frame(width: 48, alignment: .leading).lineLimit(1)
            Slider(value: $value, in: 0...100)
        }
    }
}

// MARK: - Vinyl (album art on a spinning record)

/// A small record button that starts (or leaves) Vinyl Mode right from a widget.
struct VinylModeButton: View {
    @ObservedObject var vinyl = VinylMode.shared
    @State private var hovering = false

    var body: some View {
        Image(systemName: "opticaldisc")
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 26, height: 26)
            .background(GlassBackground(radius: 13))
            .foregroundColor(vinyl.isOn ? Color(red: 0.95, green: 0.7, blue: 0.35) : .primary)
            .scaleEffect(hovering ? 1.1 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .onTapGesture { vinyl.toggle() }
            .help(vinyl.isOn ? "Leave Vinyl Mode" : "Vinyl Mode: turn your Mac into a record player (⌃⌥R)")
    }
}

struct VinylWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var media = MediaController.shared
    @State private var angle: Double = 0
    private let tick = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 14) {
            record
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(media.hasTrack ? media.title : "Nothing playing")
                        .font(.system(size: 14, weight: .bold)).lineLimit(2)
                    Spacer(minLength: 4)
                    VinylModeButton()
                }
                Text(media.hasTrack ? media.artist : "Play something in Music or Spotify")
                    .font(.system(size: 12)).opacity(0.7).lineLimit(2)
                Spacer(minLength: 0)
                if prefs.vinylWidgetControls {
                    MediaButtons()
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contextMenu {
            Button(prefs.vinylWidgetControls ? "Hide play controls (just for looks)" : "Show play controls") {
                withAnimation(.easeInOut(duration: 0.25)) { prefs.vinylWidgetControls.toggle() }
            }
            Button(VinylMode.shared.isOn ? "Leave Vinyl Mode" : "Start Vinyl Mode") { VinylMode.shared.toggle() }
        }
        .onReceive(tick) { _ in
            if media.isPlaying { angle = (angle + 2.0).truncatingRemainder(dividingBy: 360) }
        }
    }

    private var record: some View {
        let grooves: [CGFloat] = [118, 100, 84, 70]
        return ZStack {
            Circle().fill(Color.black.opacity(0.88))
            ForEach(grooves, id: \.self) { d in
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 1).frame(width: d, height: d)
            }
            artwork
                .frame(width: 52, height: 52)
                .clipShape(Circle())
            Circle().fill(Color.black).frame(width: 7, height: 7)
            // A soft shine that stays still while the record turns, like real vinyl.
            Circle()
                .fill(AngularGradient(gradient: Gradient(colors: [Color.clear, Color.white.opacity(0.18), Color.clear, Color.white.opacity(0.12), Color.clear]),
                                      center: .center))
                .rotationEffect(.degrees(-angle))
        }
        .frame(width: 132, height: 132)
        .rotationEffect(.degrees(angle))
        .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 4)
    }

    @ViewBuilder private var artwork: some View {
        if let art = media.artwork {
            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
        } else {
            LinearGradient(gradient: Gradient(colors: [Color.pink, Color.purple]), startPoint: .top, endPoint: .bottom)
        }
    }
}

// MARK: - Focus timer (Pomodoro)

final class FocusTimer: ObservableObject {
    static let shared = FocusTimer()

    @Published var remaining: Int = 25 * 60
    @Published var running = false
    @Published var onBreak = false
    @Published var sessionsDone = 0
    private var timer: Timer?

    init() {
        remaining = Prefs.shared.focusMinutes * 60
    }

    var total: Int { onBreak ? Prefs.shared.focusBreakMinutes * 60 : Prefs.shared.focusMinutes * 60 }
    var progress: Double { total == 0 ? 0 : 1 - Double(remaining) / Double(total) }

    var timeText: String {
        let m: Int = remaining / 60
        let s: Int = remaining % 60
        return String(format: "%d:%02d", m, s)
    }

    func toggle() { running ? pause() : start() }

    func start() {
        running = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func pause() {
        running = false
        timer?.invalidate()
    }

    func reset() {
        pause()
        onBreak = false
        remaining = Prefs.shared.focusMinutes * 60
    }

    private func tick() {
        guard remaining > 0 else { return }
        remaining -= 1
        guard remaining == 0 else { return }
        NSSound(named: "Glass")?.play()
        if onBreak {
            onBreak = false
            IslandCenter.shared.show(IslandActivity(symbol: "brain.head.profile", title: "Break's over",
                                                    subtitle: "Ready for another focus session?", tint: .orange, kind: "focus"))
        } else {
            sessionsDone += 1
            onBreak = true
            IslandCenter.shared.show(IslandActivity(symbol: "leaf.fill", title: "Nice work! Take a break",
                                                    subtitle: "\(Prefs.shared.focusBreakMinutes) minutes to stretch", tint: .green, kind: "focus"))
        }
        remaining = total
    }
}

struct FocusWidget: View {
    @ObservedObject var focus = FocusTimer.shared

    var body: some View {
        let tint: Color = focus.onBreak ? .green : .orange
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 7)
                Circle().trim(from: 0, to: CGFloat(focus.progress))
                    .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: focus.remaining)
                Text(focus.timeText).font(.system(size: 18, weight: .semibold, design: .rounded))
            }
            .frame(width: 86, height: 86)
            VStack(alignment: .leading, spacing: 6) {
                Text(focus.onBreak ? "Break" : "Focus").font(.system(size: 15, weight: .bold))
                Text("\(focus.sessionsDone) done today").font(.system(size: 11)).opacity(0.65)
                HStack(spacing: 12) {
                    Image(systemName: focus.running ? "pause.fill" : "play.fill")
                        .font(.system(size: 16))
                        .onTapGesture { focus.toggle() }
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14))
                        .onTapGesture { focus.reset() }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Countdown

struct CountdownWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        let target = Date(timeIntervalSince1970: prefs.countdownDate)
        let cal = Calendar.current
        let days: Int = cal.dateComponents([.day], from: cal.startOfDay(for: stats.now), to: cal.startOfDay(for: target)).day ?? 0
        let label: String = days == 1 ? "day to go" : (days == -1 ? "day ago" : (days < 0 ? "days ago" : "days to go"))
        return VStack(alignment: .leading, spacing: 2) {
            Text(prefs.countdownTitle.isEmpty ? "Countdown" : prefs.countdownTitle)
                .font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(days == 0 ? "Today!" : "\(abs(days))")
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .foregroundColor(Prefs.shared.tintAccent)
            if days != 0 {
                Text(label).font(.system(size: 12)).opacity(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - World clock

struct WorldClockWidget: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(prefs.worldClocks.prefix(4), id: \.self) { id in
                WorldClockRow(zoneID: id, now: stats.now, use24Hour: prefs.use24Hour)
            }
            if prefs.worldClocks.isEmpty {
                Text("Add cities in Settings → Widgets").font(.system(size: 12)).opacity(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct WorldClockRow: View {
    let zoneID: String
    let now: Date
    let use24Hour: Bool

    var body: some View {
        let zone: TimeZone = TimeZone(identifier: zoneID) ?? TimeZone.current
        let f = DateFormatter()
        f.timeZone = zone
        f.dateFormat = use24Hour ? "HH:mm" : "h:mm a"
        var cal = Calendar.current
        cal.timeZone = zone
        let hour: Int = cal.component(.hour, from: now)
        let day: Bool = hour >= 7 && hour < 19
        return HStack {
            Image(systemName: day ? "sun.max.fill" : "moon.fill")
                .renderingMode(.original)
                .frame(width: 18)
            Text(WorldClockRow.city(zoneID)).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer()
            Text(f.string(from: now)).font(.system(size: 15, weight: .semibold, design: .rounded))
        }
    }

    static func city(_ id: String) -> String {
        let last: String = id.split(separator: "/").last.map(String.init) ?? id
        return last.replacingOccurrences(of: "_", with: " ")
    }

    static let common: [String] = [
        "America/Los_Angeles", "America/Denver", "America/Chicago", "America/New_York", "America/Sao_Paulo",
        "Europe/London", "Europe/Paris", "Europe/Berlin", "Europe/Madrid", "Africa/Cairo", "Asia/Dubai",
        "Asia/Kolkata", "Asia/Singapore", "Asia/Shanghai", "Asia/Tokyo", "Asia/Seoul", "Australia/Sydney",
        "Pacific/Auckland", "Pacific/Honolulu"
    ]
}

// MARK: - Analog clock

struct AnalogClockWidget: View {
    @ObservedObject var stats = SystemStats.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        let cal = Calendar.current
        let h: Double = Double(cal.component(.hour, from: stats.now) % 12)
        let m: Double = Double(cal.component(.minute, from: stats.now))
        let s: Double = Double(cal.component(.second, from: stats.now))
        let hourAngle: Double = (h + m / 60) * 30
        let minuteAngle: Double = (m + s / 60) * 6
        let secondAngle: Double = s * 6
        return ZStack {
            ForEach(0..<12) { i in
                ClockTick(index: i)
            }
            ClockHand(length: 40, width: 5, angle: hourAngle, color: .primary)
            ClockHand(length: 58, width: 3.5, angle: minuteAngle, color: .primary)
            ClockHand(length: 62, width: 1.5, angle: secondAngle, color: prefs.glassTint == .clear ? .orange : prefs.tintAccent)
            Circle().fill(prefs.glassTint == .clear ? Color.orange : prefs.tintAccent).frame(width: 8, height: 8)
        }
        .frame(width: 150, height: 150)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ClockTick: View {
    let index: Int

    var body: some View {
        let major: Bool = index % 3 == 0
        let w: CGFloat = major ? 3 : 2
        let h: CGFloat = major ? 10 : 6
        let o: Double = major ? 0.8 : 0.35
        return Capsule()
            .fill(Color.primary.opacity(o))
            .frame(width: w, height: h)
            .offset(y: -66)
            .rotationEffect(.degrees(Double(index) * 30))
    }
}

struct ClockHand: View {
    let length: CGFloat
    let width: CGFloat
    let angle: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(angle))
            .shadow(color: Color.black.opacity(0.2), radius: 1.5, x: 0, y: 1)
    }
}

// MARK: - Quote of the day

struct QuoteWidget: View {
    @State private var index: Int = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0

    static let quotes: [(text: String, by: String)] = [
        ("Simplicity is the ultimate sophistication.", "Leonardo da Vinci"),
        ("Design is not just what it looks like. Design is how it works.", "Steve Jobs"),
        ("The best way to predict the future is to invent it.", "Alan Kay"),
        ("Stay hungry. Stay foolish.", "Stewart Brand"),
        ("Done is better than perfect.", "Sheryl Sandberg"),
        ("Make it simple, but significant.", "Don Draper"),
        ("It always seems impossible until it's done.", "Nelson Mandela"),
        ("Small steps every day.", "Unknown"),
        ("Whatever you are, be a good one.", "Abraham Lincoln"),
        ("Creativity is intelligence having fun.", "Albert Einstein"),
        ("The secret of getting ahead is getting started.", "Mark Twain"),
        ("Dream big. Start small. Act now.", "Robin Sharma"),
        ("You miss 100% of the shots you don't take.", "Wayne Gretzky"),
        ("Focus on being productive instead of busy.", "Tim Ferriss"),
        ("Be so good they can't ignore you.", "Steve Martin")
    ]

    var body: some View {
        let q = QuoteWidget.quotes[abs(index) % QuoteWidget.quotes.count]
        return VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "quote.bubble.fill").opacity(0.6)
            Text(q.text)
                .font(.system(size: 15, weight: .semibold, design: .serif))
                .fixedSize(horizontal: false, vertical: true)
            Text("— " + q.by).font(.system(size: 11)).opacity(0.65)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.25)) { index += 1 } }
        .help("Click for another quote")
    }
}

// MARK: - Network

struct NetworkWidget: View {
    @ObservedObject var net = NetworkSpeed.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "wifi")
                Text("Network").font(.system(size: 13, weight: .bold))
            }
            HStack(spacing: 18) {
                speed(symbol: "arrow.down.circle.fill", value: net.down, color: .blue)
                speed(symbol: "arrow.up.circle.fill", value: net.up, color: .pink)
            }
            Sparkline(values: net.downHistory)
                .stroke(Color.blue.opacity(0.8), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(height: 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func speed(symbol: String, value: Double, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundColor(color)
            Text(NetworkSpeed.format(value)).font(.system(size: 13, weight: .semibold, design: .rounded))
        }
    }
}

/// A tiny line chart.
struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let top: Double = max(values.max() ?? 1, 1)
        let stepX: CGFloat = rect.width / CGFloat(values.count - 1)
        for (i, v) in values.enumerated() {
            let x: CGFloat = CGFloat(i) * stepX
            let y: CGFloat = rect.maxY - CGFloat(v / top) * rect.height
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

// MARK: - Feedback (Help page)

struct FeedbackCard: View {
    @State private var kind = "bug"
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $kind) {
                Text("🐞 Something's broken").tag("bug")
                Text("💡 I have an idea").tag("idea")
            }
            .pickerStyle(SegmentedPickerStyle())
            .labelsHidden()
            .frame(width: 330)
            TextField(kind == "bug" ? "What went wrong?" : "What would make GlassMac better?", text: $text)
                .textFieldStyle(RoundedBorderTextFieldStyle())
            HStack {
                Button("Send feedback") { send() }
                    .buttonStyle(GlassButtonStyle(prominent: true))
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
            }
            Hint("Opens a pre-filled post on GlassMac's GitHub page in your browser, with your GlassMac and macOS version added. You can check it before you post it.")
        }
    }

    private func send() {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let osText: String = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        let prefix: String = kind == "bug" ? "Bug: " : "Idea: "
        let firstLine: String = String(text.split(separator: "\n").first ?? Substring(text))
        let title: String = prefix + String(firstLine.prefix(70))
        let body: String = text + "\n\n---\nGlassMac \(AppInfo.version) (build \(AppInfo.build)) · macOS \(osText)"
        var comps = URLComponents(string: "https://github.com/aidengt80-rgb/Glassmac/issues/new")!
        comps.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "body", value: body),
            URLQueryItem(name: "labels", value: kind == "bug" ? "bug" : "enhancement")
        ]
        if let url = comps.url { NSWorkspace.shared.open(url) }
        text = ""
    }
}

import SwiftUI
import AppKit

// MARK: - Vinyl Mode: your whole Mac becomes a record player

/// Turns the desktop into a turntable: a walnut plinth, a spinning record with your album art as the
/// label, a tonearm that drops when the music plays, warm room light, film grain and soft crackle.
final class VinylMode: ObservableObject {
    static let shared = VinylMode()

    @Published private(set) var isOn = false
    @Published private(set) var listening = false   // the full-screen "idle" view in front of everything

    private var scene: GlassPanel?
    private var room: GlassPanel?
    private var idleTimer: Timer?
    private var spinTimer: Timer?

    let spinner = RecordSpinner()

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard !isOn, let screen = NSScreen.screens.first else { return }
        isOn = true
        let prefs = Prefs.shared

        // Warm walnut and brass glass while the record plays.
        if prefs.vinylWalnutTheme && prefs.tint != GlassTint.walnut.rawValue {
            UserDefaults.standard.set(prefs.tint, forKey: "tintBeforeVinyl")
            prefs.tint = GlassTint.walnut.rawValue
        }

        // The turntable sits on the desktop, behind your windows and widgets.
        let s = GlassPanel(level: .desktopWidget)
        s.contentView = NSHostingView(rootView: TurntableScene(onExit: { VinylMode.shared.stop() }))
        s.setFrame(screen.frame, display: true)
        s.alphaValue = 0
        s.orderBack(nil)
        s.orderFrontRegardless()
        s.order(.below, relativeTo: 0)
        scene = s

        // A warm glow over the whole screen (clicks go straight through it).
        if prefs.vinylRoomGlow {
            let r = GlassPanel(level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1))
            r.ignoresMouseEvents = true
            r.contentView = NSHostingView(rootView: RoomGlowView())
            r.setFrame(screen.frame, display: true)
            r.alphaValue = 0
            r.orderFrontRegardless()
            room = r
        }

        fade([scene, room], to: 1, duration: 0.9)
        spinner.start()
        Crackle.shared.update()
        IslandCenter.shared.show(IslandActivity(symbol: "opticaldisc", title: "Vinyl Mode",
                                                subtitle: "Drop the needle. Press ⌃⌥R to leave",
                                                tint: Color(red: 0.95, green: 0.7, blue: 0.4)))
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkIdle() }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        idleTimer?.invalidate()
        setListening(false)
        let old: [GlassPanel?] = [scene, room]
        scene = nil
        room = nil
        fade(old, to: 0, duration: 0.6) {
            for p in old { p?.orderOut(nil) }
        }
        spinner.stop()
        Crackle.shared.update()
        if let previous = UserDefaults.standard.string(forKey: "tintBeforeVinyl") {
            Prefs.shared.tint = previous
            UserDefaults.standard.removeObject(forKey: "tintBeforeVinyl")
        }
    }

    /// After a few quiet minutes with music playing, the turntable floats up in front of everything,
    /// like a screensaver. Move the mouse and it sinks back behind your windows.
    private func checkIdle() {
        let prefs = Prefs.shared
        guard prefs.vinylIdleScreen else { if listening { setListening(false) }; return }
        let idle: Double = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if !listening && idle > prefs.vinylIdleMinutes * 60 && MediaController.shared.isPlaying {
            setListening(true)
        } else if listening && idle < 1 {
            setListening(false)
        }
    }

    func setListening(_ on: Bool) {
        guard let s = scene, on != listening else { return }
        listening = on
        if on {
            s.alphaValue = 0
            s.level = .statusBar
            s.orderFrontRegardless()
            fade([s], to: 1, duration: 1.2)
        } else {
            fade([s], to: 0, duration: 0.25) {
                s.level = .desktopWidget
                s.order(.below, relativeTo: 0)
                self.fade([s], to: 1, duration: 0.5)
            }
        }
    }

    private func fade(_ panels: [GlassPanel?], to alpha: CGFloat, duration: TimeInterval, done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for p in panels { p?.animator().alphaValue = alpha }
        }, completionHandler: { done?() })
    }
}

// MARK: - The spinning record (spins up and slows down like a real platter)

final class RecordSpinner: ObservableObject {
    @Published var angle: Double = 0
    private var speed: Double = 0          // degrees per second
    private var timer: Timer?
    private var last = Date()
    var dragging = false

    static let fullSpeed: Double = 200     // 33⅓ rpm

    func start() {
        last = Date()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func step() {
        let now = Date()
        let dt: Double = min(0.05, now.timeIntervalSince(last))
        last = now
        let target: Double = (MediaController.shared.isPlaying && !dragging) ? RecordSpinner.fullSpeed : 0
        // Ease towards the target speed: about a second to spin up, a little longer to wind down.
        let ease: Double = target > speed ? 2.6 : 1.6
        speed += (target - speed) * min(1, ease * dt)
        if speed < 0.5 && target == 0 { speed = 0 }
        if speed > 0 { angle = (angle + speed * dt).truncatingRemainder(dividingBy: 360) }
    }
}

// MARK: - The scene

struct TurntableScene: View {
    @ObservedObject var media = MediaController.shared
    @ObservedObject var vinyl = VinylMode.shared
    var onExit: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                WoodBackdrop(colors: media.artworkColors)
                TurntableView(size: TurntableScene.plinthSize(for: geo.size))
                    .position(x: geo.size.width * 0.58, y: geo.size.height * 0.52)
                SleeveCard()
                    .position(x: geo.size.width * 0.18, y: geo.size.height * 0.56)
                GrainView().opacity(0.08)
                exitButton
                    .position(x: geo.size.width - 60, y: geo.size.height - 120)
            }
        }
        .colorScheme(.dark)
    }

    static func plinthSize(for screen: CGSize) -> CGSize {
        let h: CGFloat = min(screen.height * 0.66, screen.width * 0.46)
        return CGSize(width: h * 1.32, height: h)
    }

    private var exitButton: some View {
        HStack(spacing: 6) {
            Image(systemName: "xmark")
            Text("Leave Vinyl Mode")
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .liquidGlass(radius: 16, shadow: 6)
        .opacity(0.8)
        .onTapGesture(perform: onExit)
        .help("Or press ⌃⌥R")
    }
}

/// A warm walnut room, lit by the album's colours.
struct WoodBackdrop: View {
    let colors: [Color]

    var body: some View {
        let glow: Color = colors.first ?? Color(red: 0.9, green: 0.55, blue: 0.3)
        let glow2: Color = colors.count > 1 ? colors[1] : Color(red: 0.6, green: 0.3, blue: 0.2)
        return ZStack {
            LinearGradient(gradient: Gradient(colors: [Color(red: 0.16, green: 0.09, blue: 0.05),
                                                      Color(red: 0.30, green: 0.17, blue: 0.09),
                                                      Color(red: 0.12, green: 0.07, blue: 0.04)]),
                           startPoint: .top, endPoint: .bottom)
            WoodGrain().opacity(0.16)
            RadialGradient(gradient: Gradient(colors: [glow.opacity(0.45), Color.clear]),
                           center: UnitPoint(x: 0.58, y: 0.45), startRadius: 10, endRadius: 700)
                .animation(.easeInOut(duration: 1.5), value: colors.count)
            RadialGradient(gradient: Gradient(colors: [glow2.opacity(0.25), Color.clear]),
                           center: UnitPoint(x: 0.15, y: 0.8), startRadius: 10, endRadius: 500)
            // Dark edges, like a lamp-lit room.
            RadialGradient(gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.65)]),
                           center: .center, startRadius: 300, endRadius: 1100)
        }
    }
}

/// Long, wavy lines that read as wood grain.
struct WoodGrain: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                let w: CGFloat = geo.size.width
                let h: CGFloat = geo.size.height
                var y: CGFloat = 0
                var i: Int = 0
                while y < h {
                    p.move(to: CGPoint(x: 0, y: y))
                    let bend: CGFloat = CGFloat((i * 37) % 23) - 11
                    p.addCurve(to: CGPoint(x: w, y: y + bend),
                               control1: CGPoint(x: w * 0.33, y: y + bend * 1.6),
                               control2: CGPoint(x: w * 0.66, y: y - bend))
                    y += CGFloat(6 + (i * 13) % 9)
                    i += 1
                }
            }
            .stroke(Color.black, lineWidth: 1)
        }
    }
}

/// The turntable: plinth, platter, record and tonearm.
struct TurntableView: View {
    let size: CGSize
    @ObservedObject var media = MediaController.shared

    var body: some View {
        let r: CGFloat = size.height * 0.42          // record radius
        let center = CGPoint(x: size.width * 0.42, y: size.height * 0.5)
        return ZStack(alignment: .topLeading) {
            plinth
            // Platter rim (brushed metal).
            Circle()
                .fill(LinearGradient(gradient: Gradient(colors: [Color(white: 0.75), Color(white: 0.35), Color(white: 0.7)]),
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: r * 2.08, height: r * 2.08)
                .shadow(color: Color.black.opacity(0.5), radius: 12, x: 0, y: 8)
                .position(center)
            RecordView(radius: r)
                .position(center)
            // The arm's frame hangs below its pivot, so place the frame's middle under the pivot point.
            Tonearm(radius: r, playing: media.isPlaying)
                .position(x: center.x + r * 1.18, y: center.y - r * 0.92 + r * 0.76)
            controls
                .position(x: size.width * 0.86, y: size.height * 0.82)
            Text("GLASSMAC · 33⅓")
                .font(.system(size: 10, weight: .bold, design: .serif))
                .kerning(3)
                .foregroundColor(Color(red: 0.92, green: 0.78, blue: 0.5).opacity(0.8))
                .position(x: size.width * 0.15, y: size.height * 0.92)
        }
        .frame(width: size.width, height: size.height)
    }

    private var plinth: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return ZStack {
            shape.fill(LinearGradient(gradient: Gradient(colors: [Color(red: 0.42, green: 0.25, blue: 0.13),
                                                                 Color(red: 0.30, green: 0.17, blue: 0.08)]),
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            WoodGrain().opacity(0.22).clipShape(shape)
            shape.strokeBorder(LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.35), Color.black.opacity(0.4)]),
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: Color.black.opacity(0.55), radius: 40, x: 0, y: 26)
    }

    /// Brass knobs: previous, play/pause, next.
    private var controls: some View {
        HStack(spacing: 18) {
            BrassKnob(symbol: "backward.fill") { media.previous() }
            BrassKnob(symbol: media.isPlaying ? "pause.fill" : "play.fill", big: true) { media.playPause() }
            BrassKnob(symbol: "forward.fill") { media.next() }
        }
    }
}

struct BrassKnob: View {
    let symbol: String
    var big: Bool = false
    let action: () -> Void
    @State private var pressed = false

    var body: some View {
        let d: CGFloat = big ? 54 : 40
        return ZStack {
            Circle()
                .fill(LinearGradient(gradient: Gradient(colors: [Color(red: 0.98, green: 0.85, blue: 0.55),
                                                                Color(red: 0.70, green: 0.50, blue: 0.22)]),
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: big ? 18 : 13, weight: .bold))
                .foregroundColor(Color(red: 0.25, green: 0.15, blue: 0.05))
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.45), radius: 6, x: 0, y: 4)
        .scaleEffect(pressed ? 0.9 : 1)
        .animation(.spring(response: 0.2, dampingFraction: 0.5), value: pressed)
        .onTapGesture {
            pressed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed = false }
            action()
        }
    }
}

/// The record. Drag it round to scrub through the song, like nudging a real record.
struct RecordView: View {
    let radius: CGFloat
    @ObservedObject var spinner = VinylMode.shared.spinner
    @ObservedObject var media = MediaController.shared
    @State private var lastDragAngle: Double?
    @State private var scrubbed: Double = 0

    var body: some View {
        disc
            .rotationEffect(.degrees(spinner.angle))
            .overlay(shine)
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .gesture(scrub)
    }

    private var disc: some View {
        let label: CGFloat = radius * 0.72
        let grooves: [CGFloat] = RecordView.grooveSizes(radius)
        return ZStack {
            Circle().fill(Color(white: 0.06))
            ForEach(grooves, id: \.self) { d in
                Circle().stroke(Color.white.opacity(0.05), lineWidth: 0.8).frame(width: d, height: d)
            }
            artwork
                .frame(width: label, height: label)
                .clipShape(Circle())
            Circle().fill(Color.black).frame(width: radius * 0.05, height: radius * 0.05)
        }
        .frame(width: radius * 2, height: radius * 2)
        .drawingGroup()
    }

    static func grooveSizes(_ radius: CGFloat) -> [CGFloat] {
        var list: [CGFloat] = []
        var d: CGFloat = radius * 1.96
        while d > radius * 0.8 {
            list.append(d)
            d -= radius * 0.035
        }
        return list
    }

    /// Light catching the grooves. It stays still while the record turns.
    private var shine: some View {
        Circle()
            .fill(AngularGradient(gradient: Gradient(colors: [Color.clear, Color.white.opacity(0.16), Color.clear,
                                                             Color.clear, Color.white.opacity(0.10), Color.clear]),
                                  center: .center))
            .allowsHitTesting(false)
    }

    @ViewBuilder private var artwork: some View {
        if let art = media.artwork {
            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color(red: 0.85, green: 0.25, blue: 0.2)
                Text("GlassMac").font(.system(size: radius * 0.08, weight: .bold, design: .serif)).foregroundColor(.white)
            }
        }
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                let dx: Double = Double(v.location.x - radius)
                let dy: Double = Double(v.location.y - radius)
                let a: Double = atan2(dy, dx) * 180 / Double.pi
                if let last = lastDragAngle {
                    var delta: Double = a - last
                    if delta > 180 { delta -= 360 }
                    if delta < -180 { delta += 360 }
                    spinner.dragging = true
                    spinner.angle += delta
                    scrubbed += delta
                }
                lastDragAngle = a
            }
            .onEnded { _ in
                // One turn of the record = 10 seconds of music.
                let seconds: Double = scrubbed / 36
                if abs(seconds) > 0.5 && media.hasTrack {
                    let target: Double = max(0, min(media.duration, media.position + seconds))
                    media.seek(to: target)
                }
                lastDragAngle = nil
                scrubbed = 0
                spinner.dragging = false
            }
    }
}

/// Swings onto the record when music plays and lifts back to its rest when it stops.
struct Tonearm: View {
    let radius: CGFloat
    let playing: Bool

    var body: some View {
        let length: CGFloat = radius * 1.32
        let brass = LinearGradient(gradient: Gradient(colors: [Color(red: 0.98, green: 0.86, blue: 0.58),
                                                              Color(red: 0.62, green: 0.45, blue: 0.2)]),
                                   startPoint: .leading, endPoint: .trailing)
        let angle: Double = playing ? 24 : 2
        return ZStack(alignment: .top) {
            // Arm, swinging from the pivot at the top.
            VStack(spacing: 0) {
                Capsule().fill(brass).frame(width: radius * 0.035, height: length)
                RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.15))
                    .frame(width: radius * 0.09, height: radius * 0.13)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(brass, lineWidth: 1))
            }
            .rotationEffect(.degrees(angle), anchor: .top)
            .shadow(color: Color.black.opacity(0.5), radius: playing ? 4 : 9, x: 0, y: playing ? 3 : 10)
            .animation(.spring(response: 1.1, dampingFraction: 0.82), value: playing)
            // Pivot.
            Circle().fill(brass).frame(width: radius * 0.16, height: radius * 0.16)
                .overlay(Circle().fill(Color(white: 0.2)).frame(width: radius * 0.06, height: radius * 0.06))
                .offset(y: -radius * 0.08)
                .shadow(color: Color.black.opacity(0.5), radius: 6, x: 0, y: 4)
        }
        .frame(width: radius * 0.2, height: length + radius * 0.2, alignment: .top)
    }
}

/// Track info, styled like a record sleeve.
struct SleeveCard: View {
    @ObservedObject var media = MediaController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sleeve
            VStack(alignment: .leading, spacing: 4) {
                Text(media.hasTrack ? media.title : "Put a record on")
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .lineLimit(2)
                Text(media.hasTrack ? media.artist : "Play something in Music or Spotify")
                    .font(.system(size: 14, weight: .medium)).opacity(0.75)
                if !media.album.isEmpty {
                    Text(media.album).font(.system(size: 12, design: .serif)).italic().opacity(0.55)
                }
            }
            if media.hasTrack { Scrubber().frame(width: 240) }
        }
        .foregroundColor(Color(red: 0.98, green: 0.93, blue: 0.84))
        .frame(width: 260, alignment: .leading)
    }

    private var sleeve: some View {
        ZStack {
            if let art = media.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(gradient: Gradient(colors: [Color(red: 0.8, green: 0.3, blue: 0.2), Color(red: 0.95, green: 0.7, blue: 0.3)]),
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            // Worn cardboard edge and a little shine.
            LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.18), Color.clear, Color.black.opacity(0.2)]),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: 240, height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .shadow(color: Color.black.opacity(0.6), radius: 22, x: 0, y: 16)
        .rotationEffect(.degrees(-2.5))
    }
}

/// Warm lamp light over the whole screen, tinted by the album.
struct RoomGlowView: View {
    @ObservedObject var media = MediaController.shared

    var body: some View {
        let tint: Color = media.artworkColors.first ?? Color(red: 1.0, green: 0.6, blue: 0.3)
        return ZStack {
            Color(red: 1.0, green: 0.62, blue: 0.3).opacity(0.06)
            RadialGradient(gradient: Gradient(colors: [Color.clear, tint.opacity(0.18)]),
                           center: .center, startRadius: 250, endRadius: 1000)
            RadialGradient(gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.28)]),
                           center: .center, startRadius: 450, endRadius: 1200)
            GrainView().opacity(0.035)
        }
        .animation(.easeInOut(duration: 1.5), value: media.title)
    }
}

/// Fine film grain, made once and tiled.
struct GrainView: View {
    static let image: NSImage = {
        let size = 128
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                   samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
                                   colorSpaceName: .deviceWhite, bytesPerRow: size, bitsPerPixel: 8)
        if let data = rep?.bitmapData {
            for i in 0..<(size * size) { data[i] = UInt8.random(in: 0...255) }
        }
        let img = NSImage(size: NSSize(width: size, height: size))
        if let r = rep { img.addRepresentation(r) }
        return img
    }()

    var body: some View {
        Image(nsImage: GrainView.image)
            .resizable(resizingMode: .tile)
            .blendMode(.overlay)
            .allowsHitTesting(false)
    }
}

// MARK: - Crackle (soft vinyl noise, made on the fly)

final class Crackle {
    static let shared = Crackle()
    private var sound: NSSound?
    private var watcher: Timer?

    init() {
        watcher = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
    }

    /// Plays while Vinyl Mode is on and music is playing.
    func update() {
        let prefs = Prefs.shared
        let want: Bool = VinylMode.shared.isOn && prefs.vinylCrackle && MediaController.shared.isPlaying
        if want {
            if sound == nil { sound = Crackle.make() }
            sound?.volume = Float(prefs.vinylCrackleVolume)
            if sound?.isPlaying == false { sound?.play() }
        } else if sound?.isPlaying == true {
            sound?.stop()
        }
    }

    /// Six seconds of quiet hiss with random pops, as a looping WAV.
    static func make() -> NSSound? {
        let rate: Int = 22050
        let count: Int = rate * 6
        var samples = [Int16](repeating: 0, count: count)
        var i: Int = 0
        while i < count {
            var v: Double = Double.random(in: -1...1) * 180          // hiss
            if Int.random(in: 0..<2600) == 0 {                       // a pop
                let pop: Double = Double.random(in: 2500...9000)
                let len: Int = Int.random(in: 8...40)
                var j: Int = 0
                while j < len && i + j < count {
                    let fall: Double = 1 - Double(j) / Double(len)
                    let sign: Double = j % 2 == 0 ? 1 : -1
                    let value: Double = pop * fall * sign
                    let clamped: Double = max(-32000, min(32000, value))
                    samples[i + j] = Int16(clamped)
                    j += 1
                }
                i += len
                continue
            }
            v = max(-32000, min(32000, v))
            samples[i] = Int16(v)
            i += 1
        }
        var data = Data()
        func put32(_ n: UInt32) { var x = n.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func put16(_ n: UInt16) { var x = n.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        let bytes: UInt32 = UInt32(count * 2)
        data.append("RIFF".data(using: .ascii)!)
        put32(36 + bytes)
        data.append("WAVEfmt ".data(using: .ascii)!)
        put32(16); put16(1); put16(1)
        put32(UInt32(rate)); put32(UInt32(rate * 2))
        put16(2); put16(16)
        data.append("data".data(using: .ascii)!)
        put32(bytes)
        samples.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress { data.append(UnsafeBufferPointer(start: base, count: count)) }
        }
        let s = NSSound(data: data)
        s?.loops = true
        return s
    }
}

// MARK: - Settings card

struct VinylSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var vinyl = VinylMode.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(vinyl.isOn ? "Leave Vinyl Mode" : "Start Vinyl Mode") { vinyl.toggle() }
                    .buttonStyle(GlassButtonStyle(prominent: true))
                Text("or press ⌃⌥R anywhere").font(.system(size: 11)).foregroundColor(.secondary)
            }
            Hint("Your desktop becomes a turntable. The record spins with the music, the tonearm drops when you press play, and you can drag the record to scrub.")
            Toggle("Crackle sound while music plays", isOn: $prefs.vinylCrackle)
            if prefs.vinylCrackle {
                LabeledSlider(label: "Crackle volume", left: "Faint", right: "Loud", value: $prefs.vinylCrackleVolume, range: 0.05...1)
            }
            Toggle("Warm lamp light over the whole screen", isOn: $prefs.vinylRoomGlow)
            Toggle("Switch the glass to walnut and brass", isOn: $prefs.vinylWalnutTheme)
            Toggle("Show the turntable full screen when I'm away", isOn: $prefs.vinylIdleScreen)
            if prefs.vinylIdleScreen {
                Stepper("After \(Int(prefs.vinylIdleMinutes)) minutes of no mouse or keys", value: $prefs.vinylIdleMinutes, in: 1...30)
            }
        }
    }
}

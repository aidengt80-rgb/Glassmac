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
        MusicLevel.shared.setRunning(true)
        if prefs.vinylTouchBar { TouchBarController.shared.presentLightShow() }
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
        MusicLevel.shared.setRunning(false)
        TouchBarController.shared.dismissLightShow()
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
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var media = MediaController.shared
    @ObservedObject var textures = VinylTextures.shared
    var onExit: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoomBackdrop(colors: media.artworkColors)
                TurntableView(size: TurntableScene.plinthSize(for: geo.size), onPowerOff: onExit)
                    .position(x: geo.size.width * 0.58, y: geo.size.height * 0.52)
                SleeveCard()
                    .position(x: geo.size.width * 0.18, y: geo.size.height * 0.56)
                if prefs.vinylAtmosphere {
                    AtmosphereView()
                }
                GrainView().opacity(0.06)
            }
        }
        .colorScheme(.dark)
        .onAppear { textures.prepare() }
    }

    static func plinthSize(for screen: CGSize) -> CGSize {
        let h: CGFloat = min(screen.height * 0.66, screen.width * 0.46)
        return CGSize(width: h * 1.32, height: h)
    }
}

/// A dim, lamp-lit room with dark walnut panelling, lit by the album's colours.
struct RoomBackdrop: View {
    let colors: [Color]
    @ObservedObject var textures = VinylTextures.shared

    var body: some View {
        let glow: Color = colors.first ?? Color(red: 0.9, green: 0.55, blue: 0.3)
        let glow2: Color = colors.count > 1 ? colors[1] : Color(red: 0.6, green: 0.3, blue: 0.2)
        return ZStack {
            Color(red: 0.08, green: 0.05, blue: 0.03)
            if let wood = textures.darkWood {
                Image(nsImage: wood).resizable().interpolation(.high)
                    .opacity(0.9)
                    .transition(.opacity)
            }
            RadialGradient(gradient: Gradient(colors: [glow.opacity(0.38), Color.clear]),
                           center: UnitPoint(x: 0.58, y: 0.45), startRadius: 10, endRadius: 760)
            RadialGradient(gradient: Gradient(colors: [glow2.opacity(0.22), Color.clear]),
                           center: UnitPoint(x: 0.15, y: 0.8), startRadius: 10, endRadius: 520)
            // Warm lamp from the top left.
            RadialGradient(gradient: Gradient(colors: [Color(red: 1, green: 0.78, blue: 0.5).opacity(0.14), Color.clear]),
                           center: UnitPoint(x: 0.2, y: 0.0), startRadius: 0, endRadius: 900)
            RadialGradient(gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.7)]),
                           center: .center, startRadius: 280, endRadius: 1100)
        }
        .animation(.easeInOut(duration: 1.5), value: colors.count)
    }
}

/// The turntable: walnut plinth, brushed platter, felt mat, record, tonearm and brass controls.
struct TurntableView: View {
    @ObservedObject var prefs = Prefs.shared
    let size: CGSize
    var onPowerOff: () -> Void
    @ObservedObject var media = MediaController.shared

    var body: some View {
        let r: CGFloat = size.height * 0.42
        let center = CGPoint(x: size.width * 0.42, y: size.height * 0.5)
        let pivot = CGPoint(x: center.x + r * 1.2, y: center.y - r * 0.9)
        return ZStack(alignment: .topLeading) {
            Plinth(size: size)
            PlatterView(radius: r)
                .position(center)
            RecordView(radius: r)
                .position(center)
            Spindle(radius: r)
                .position(center)
            ArmRest(radius: r)
                .position(x: pivot.x + r * 0.1, y: pivot.y + r * 0.9)
            Tonearm(radius: r, playing: media.isPlaying)
                .position(pivot)
            PowerKnob(onOff: onPowerOff)
                .position(x: size.width * 0.075, y: size.height * 0.84)
            SpeedButtons()
                .position(x: size.width * 0.1, y: size.height * 0.1)
            Text("GLASSMAC")
                .font(.system(size: 11, weight: .bold, design: .serif))
                .kerning(4)
                .foregroundColor(Color(red: 0.95, green: 0.82, blue: 0.55).opacity(0.85))
                .shadow(color: Color.black.opacity(0.6), radius: 0.5, x: 0, y: 1)
                .position(x: size.width * 0.1, y: size.height * 0.16)
            controls
                .position(x: size.width * 0.86, y: size.height * 0.84)
            if prefs.vinylMeters {
                VUMeters(width: size.height * 0.17)
                    .position(x: size.width * 0.925, y: size.height * 0.58)
            }
        }
        .frame(width: size.width, height: size.height)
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

/// Walnut plinth with a bevelled, oiled edge, a recessed top panel and little feet.
struct Plinth: View {
    let size: CGSize
    @ObservedObject var textures = VinylTextures.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let edgeLight = LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.05), Color.black.opacity(0.5)]),
                                       startPoint: .top, endPoint: .bottom)
        return ZStack {
            shape.fill(Color(red: 0.30, green: 0.17, blue: 0.08))
            if let wood = textures.wood {
                Image(nsImage: wood).resizable().interpolation(.high)
                    .clipShape(shape)
                    .transition(.opacity)
            }
            // Oiled finish: a soft highlight along the top and shade at the bottom.
            shape.fill(LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.25)]),
                                      startPoint: .top, endPoint: .bottom))
            // Bevelled edge.
            shape.strokeBorder(edgeLight, lineWidth: 2)
            shape.inset(by: 6).strokeBorder(Color.black.opacity(0.25), lineWidth: 1)
        }
        .frame(width: size.width, height: size.height)
        .background(feet)
        .shadow(color: Color.black.opacity(0.35), radius: 6, x: 0, y: 4)
        .shadow(color: Color.black.opacity(0.55), radius: 45, x: 0, y: 30)
    }

    private var feet: some View {
        ZStack {
            ForEach(0..<4) { i in
                PlinthFoot(index: i, size: size)
            }
        }
    }
}

struct PlinthFoot: View {
    let index: Int
    let size: CGSize

    var body: some View {
        let d: CGFloat = size.height * 0.09
        let sx: CGFloat = index % 2 == 0 ? -1 : 1
        let sy: CGFloat = index < 2 ? -1 : 1
        let x: CGFloat = sx * size.width * 0.4
        let y: CGFloat = sy * size.height * 0.5 + d * 0.2
        return Ellipse()
            .fill(Color.black.opacity(0.7))
            .frame(width: d * 1.3, height: d * 0.5)
            .offset(x: x, y: y)
    }
}

/// Brushed aluminium platter with strobe dots on its rim and a felt mat on top.
struct PlatterView: View {
    let radius: CGFloat
    @ObservedObject var spinner = VinylMode.shared.spinner
    @ObservedObject var textures = VinylTextures.shared

    var body: some View {
        let d: CGFloat = radius * 2.12
        let brushed = AngularGradient(gradient: Gradient(colors: [Color(white: 0.78), Color(white: 0.52), Color(white: 0.86), Color(white: 0.48),
                                                                 Color(white: 0.80), Color(white: 0.55), Color(white: 0.78)]),
                                      center: .center)
        return ZStack {
            Circle().fill(brushed)
            // Strobe dots, which seem to stand still at exactly the right speed.
            ForEach(0..<90) { i in
                StrobeDot(index: i, radius: radius)
            }
            Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
            Circle().inset(by: radius * 0.045).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
            // Felt mat peeking out around the record.
            felt
                .frame(width: radius * 2.04, height: radius * 2.04)
                .clipShape(Circle())
        }
        .frame(width: d, height: d)
        .drawingGroup()
        .rotationEffect(.degrees(spinner.angle))
        .shadow(color: Color.black.opacity(0.55), radius: 14, x: 0, y: 10)
    }

    @ViewBuilder private var felt: some View {
        if let f = textures.felt {
            Image(nsImage: f).resizable(resizingMode: .tile)
        } else {
            Color(white: 0.1)
        }
    }
}

struct StrobeDot: View {
    let index: Int
    let radius: CGFloat

    var body: some View {
        let size: CGFloat = radius * 0.016
        return Rectangle()
            .fill(Color.black.opacity(0.45))
            .frame(width: size, height: size * 1.8)
            .offset(y: -radius * 1.035)
            .rotationEffect(.degrees(Double(index) * 4))
    }
}

/// The record. Drag it round to scrub through the song, like nudging a real record.
struct RecordView: View {
    let radius: CGFloat
    @ObservedObject var spinner = VinylMode.shared.spinner
    @ObservedObject var media = MediaController.shared
    @ObservedObject var textures = VinylTextures.shared
    @State private var lastDragAngle: Double?
    @State private var scrubbed: Double = 0

    var body: some View {
        disc
            .rotationEffect(.degrees(spinner.angle))
            .overlay(sheen)
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .gesture(scrub)
    }

    private var disc: some View {
        let label: CGFloat = radius * 0.68
        return ZStack {
            Circle().fill(Color(white: 0.05))
            if let rec = textures.record {
                Image(nsImage: rec).resizable().interpolation(.high)
            }
            artwork
                .frame(width: label, height: label)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1.5))
                // Paper label with a slight gloss.
                .overlay(Circle().fill(LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.14), Color.clear, Color.black.opacity(0.12)]),
                                                      startPoint: .topLeading, endPoint: .bottomTrailing)))
            Circle().stroke(Color.white.opacity(0.06), lineWidth: 1).frame(width: label * 1.08, height: label * 1.08)
        }
        .frame(width: radius * 2, height: radius * 2)
        .drawingGroup()
    }

    /// The bow-tie shine light makes across grooves. It stays still while the record turns.
    private var sheen: some View {
        let ring = Circle().strokeBorder(Color.white, lineWidth: radius * 0.6)
        let bow = AngularGradient(gradient: Gradient(colors: [Color.clear, Color.white.opacity(0.20), Color.clear, Color.clear,
                                                             Color.clear, Color.white.opacity(0.13), Color.clear, Color.clear]),
                                  center: .center, angle: .degrees(-30))
        return Circle()
            .fill(bow)
            .mask(ring.blur(radius: 6))
            .blendMode(.screen)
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

/// Polished steel spindle in the middle of the record.
struct Spindle: View {
    let radius: CGFloat

    var body: some View {
        let d: CGFloat = radius * 0.06
        return ZStack {
            Circle().fill(RadialGradient(gradient: Gradient(colors: [Color.white, Color(white: 0.6), Color(white: 0.25)]),
                                         center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: d * 0.7))
            Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 0.6)
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.6), radius: 2, x: 1, y: 2)
        .allowsHitTesting(false)
    }
}

/// The little post with a clip that the tonearm rests on.
struct ArmRest: View {
    let radius: CGFloat

    var body: some View {
        let d: CGFloat = radius * 0.09
        return ZStack {
            Circle().fill(Color(white: 0.12))
            Circle().fill(RadialGradient(gradient: Gradient(colors: [Color(white: 0.7), Color(white: 0.3)]),
                                         center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: d * 0.5))
                .frame(width: d * 0.6, height: d * 0.6)
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.6), radius: 3, x: 1, y: 3)
    }
}

/// The tonearm: counterweight, gimbal pivot, a long polished tube, the angled headshell with a
/// finger lift, and the cartridge. Swings onto the record when music plays and lifts back when it stops.
struct Tonearm: View {
    let radius: CGFloat
    let playing: Bool

    var body: some View {
        let length: CGFloat = radius * 1.34
        let box: CGFloat = (length + radius * 0.5) * 2
        let angle: Double = playing ? 25 : 1
        return ZStack {
            arm(length: length)
                .rotationEffect(.degrees(angle))
                // Lifted arm casts a longer, softer shadow.
                .shadow(color: Color.black.opacity(0.55), radius: playing ? 3 : 10, x: playing ? 2 : 6, y: playing ? 3 : 12)
                .animation(.spring(response: 1.2, dampingFraction: 0.85), value: playing)
            pivotBase
        }
        .frame(width: box, height: box)
    }

    /// Everything that swings, drawn hanging straight down from the middle (the pivot).
    private func arm(length: CGFloat) -> some View {
        let steel = LinearGradient(gradient: Gradient(colors: [Color(white: 0.45), Color(white: 0.95), Color(white: 0.6), Color(white: 0.35)]),
                                   startPoint: .leading, endPoint: .trailing)
        let tube: CGFloat = radius * 0.032
        return ZStack {
            // Tube.
            Capsule().fill(steel)
                .frame(width: tube, height: length)
                .offset(y: length / 2)
            // Counterweight, behind the pivot.
            Counterweight(radius: radius)
                .offset(y: -radius * 0.22)
            // Headshell and cartridge, angled in towards the grooves.
            Headshell(radius: radius)
                .rotationEffect(.degrees(22), anchor: .top)
                .offset(y: length + radius * 0.1)
        }
    }

    private var pivotBase: some View {
        let d: CGFloat = radius * 0.2
        let brass = RadialGradient(gradient: Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.65), Color(red: 0.72, green: 0.52, blue: 0.24),
                                                              Color(red: 0.42, green: 0.28, blue: 0.1)]),
                                   center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6)
        return ZStack {
            Circle().fill(Color.black.opacity(0.5)).frame(width: d * 1.25, height: d * 1.25).blur(radius: 3)
            Circle().fill(brass)
            Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
            Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8).padding(d * 0.18)
            Circle().fill(Color(white: 0.15)).frame(width: d * 0.32, height: d * 0.32)
            Circle().fill(Color.white.opacity(0.5)).frame(width: d * 0.08, height: d * 0.08).offset(x: -d * 0.05, y: -d * 0.05)
        }
        .frame(width: d, height: d)
    }
}

struct Counterweight: View {
    let radius: CGFloat

    var body: some View {
        let w: CGFloat = radius * 0.15
        let h: CGFloat = radius * 0.17
        let metal = LinearGradient(gradient: Gradient(colors: [Color(white: 0.25), Color(white: 0.75), Color(white: 0.45), Color(white: 0.2)]),
                                   startPoint: .leading, endPoint: .trailing)
        return ZStack {
            RoundedRectangle(cornerRadius: w * 0.18).fill(metal)
            // Knurled rings.
            VStack(spacing: h * 0.12) {
                ForEach(0..<4) { _ in
                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 1)
                }
            }
            .padding(.vertical, h * 0.2)
        }
        .frame(width: w, height: h)
    }
}

struct Headshell: View {
    let radius: CGFloat

    var body: some View {
        let w: CGFloat = radius * 0.1
        let h: CGFloat = radius * 0.2
        let alu = LinearGradient(gradient: Gradient(colors: [Color(white: 0.55), Color(white: 0.92), Color(white: 0.6)]),
                                 startPoint: .leading, endPoint: .trailing)
        return ZStack(alignment: .top) {
            // Shell.
            RoundedRectangle(cornerRadius: w * 0.2).fill(alu)
                .frame(width: w, height: h)
                .overlay(RoundedRectangle(cornerRadius: w * 0.2).strokeBorder(Color.black.opacity(0.3), lineWidth: 0.6))
            // Finger lift sticking out to the side.
            Capsule().fill(alu)
                .frame(width: w * 0.9, height: w * 0.16)
                .offset(x: w * 0.75, y: h * 0.3)
            // Cartridge: black body with a red stripe and the stylus at the tip.
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.08))
                Rectangle().fill(Color(red: 0.8, green: 0.15, blue: 0.15)).frame(height: h * 0.06).offset(y: -h * 0.2)
            }
            .frame(width: w * 0.72, height: h * 0.52)
            .offset(y: h * 0.42)
            // Screws.
            HStack(spacing: w * 0.35) {
                Circle().fill(Color(white: 0.3)).frame(width: w * 0.12, height: w * 0.12)
                Circle().fill(Color(white: 0.3)).frame(width: w * 0.12, height: w * 0.12)
            }
            .offset(y: h * 0.18)
        }
        .frame(width: w, height: h, alignment: .top)
    }
}

/// A knurled brass power knob. Turn it off to leave Vinyl Mode.
struct PowerKnob: View {
    var onOff: () -> Void
    @ObservedObject var media = MediaController.shared
    @State private var turned = false

    var body: some View {
        let d: CGFloat = 46
        let brass = RadialGradient(gradient: Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.65), Color(red: 0.75, green: 0.55, blue: 0.26),
                                                              Color(red: 0.45, green: 0.3, blue: 0.12)]),
                                   center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 34)
        return VStack(spacing: 6) {
            ZStack {
                Circle().fill(brass)
                ForEach(0..<36) { i in
                    KnurlTick(index: i, diameter: d)
                }
                Circle().fill(brass).padding(7)
                Capsule().fill(Color(red: 0.25, green: 0.15, blue: 0.05)).frame(width: 3, height: 12).offset(y: -9)
            }
            .frame(width: d, height: d)
            .rotationEffect(.degrees(turned ? -100 : 0))
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: turned)
            .shadow(color: Color.black.opacity(0.5), radius: 5, x: 0, y: 4)
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(red: 1, green: 0.55, blue: 0.15))
                    .frame(width: 6, height: 6)
                    .shadow(color: Color.orange.opacity(media.isPlaying ? 0.9 : 0), radius: 4)
                    .opacity(turned ? 0.2 : 1)
                Text("POWER").font(.system(size: 9, weight: .bold, design: .serif)).kerning(2)
            }
            .foregroundColor(Color(red: 0.95, green: 0.82, blue: 0.55))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            turned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onOff() }
        }
        .help("Leave Vinyl Mode (⌃⌥R)")
    }
}

struct KnurlTick: View {
    let index: Int
    let diameter: CGFloat

    var body: some View {
        Rectangle().fill(Color.black.opacity(0.22))
            .frame(width: 1, height: 4)
            .offset(y: -diameter / 2 + 3)
            .rotationEffect(.degrees(Double(index) * 10))
    }
}

/// 33 / 45 speed buttons (just for the feel; your music plays at its own speed).
struct SpeedButtons: View {
    @State private var fast = false

    var body: some View {
        HStack(spacing: 8) {
            speed("33", on: !fast) { fast = false }
            speed("45", on: fast) { fast = true }
        }
    }

    private func speed(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        let fill: Color = on ? Color(red: 0.95, green: 0.8, blue: 0.5) : Color(red: 0.35, green: 0.22, blue: 0.1)
        let text: Color = on ? Color(red: 0.25, green: 0.15, blue: 0.05) : Color(red: 0.9, green: 0.75, blue: 0.5)
        return Text(label)
            .font(.system(size: 10, weight: .bold, design: .serif))
            .foregroundColor(text)
            .frame(width: 30, height: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.3), lineWidth: 0.8))
            .shadow(color: Color.black.opacity(on ? 0.2 : 0.5), radius: on ? 1 : 3, x: 0, y: on ? 1 : 2)
            .onTapGesture(perform: action)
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
    @ObservedObject var music = MusicLevel.shared

    var body: some View {
        let tint: Color = media.artworkColors.first ?? Color(red: 1.0, green: 0.6, blue: 0.3)
        return ZStack {
            Color(red: 1.0, green: 0.62, blue: 0.3).opacity(0.06)
            // The edges of the screen breathe with the music.
            RadialGradient(gradient: Gradient(colors: [Color.clear, tint.opacity(0.12 + 0.16 * music.level)]),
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
            AtmosphereSettings()
            Toggle("Switch the glass to walnut and brass", isOn: $prefs.vinylWalnutTheme)
            Toggle("Show the turntable full screen when I'm away", isOn: $prefs.vinylIdleScreen)
            if prefs.vinylIdleScreen {
                Stepper("After \(Int(prefs.vinylIdleMinutes)) minutes of no mouse or keys", value: $prefs.vinylIdleMinutes, in: 1...30)
            }
        }
    }
}

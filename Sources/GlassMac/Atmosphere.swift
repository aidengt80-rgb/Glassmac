import SwiftUI
import AppKit
import AVFoundation

// MARK: - How loud the music is

/// Drives Vinyl Mode's lighting. macOS doesn't let apps hear what the Mac is playing without an
/// extra audio driver, so there are two choices:
///  - "beat" (default): a simulated pulse at a tempo picked per song. No permission needed.
///  - "mic": the real loudness, heard through the microphone (the speakers need to be audible).
final class MusicLevel: ObservableObject {
    static let shared = MusicLevel()

    @Published var level: Double = 0          // 0...1, smoothed
    @Published var beat: Double = 0           // 0...1, spikes on each beat and decays
    @Published var time: Double = 0           // seconds, for drifting dust
    @Published var micDenied = false

    private var timer: Timer?
    private var engine: AVAudioEngine?
    private var micRMS: Double = 0
    private var lastMic: Double = 0
    private var start = Date()
    private var running = false

    func setRunning(_ on: Bool) {
        guard on != running else { return }
        running = on
        if on {
            start = Date()
            let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            if Prefs.shared.vinylLevelSource == "mic" { startMic() }
        } else {
            timer?.invalidate()
            timer = nil
            stopMic()
            level = 0
            beat = 0
        }
    }

    /// Switch between the simulated beat and the microphone while running.
    func sourceChanged() {
        guard running else { return }
        if Prefs.shared.vinylLevelSource == "mic" { startMic() } else { stopMic() }
    }

    /// A tempo between 84 and 132 bpm, picked from the song title so each song has its own feel.
    private var bpm: Double {
        let title: String = MediaController.shared.title
        var h: Int = 0
        for u in title.unicodeScalars { h = (h &* 31 &+ Int(u.value)) & 0xFFFF }
        return 84 + Double(h % 49)
    }

    private func tick() {
        let t: Double = Date().timeIntervalSince(start)
        time = t
        let playing: Bool = MediaController.shared.isPlaying
        var target: Double
        var hit: Double
        if Prefs.shared.vinylLevelSource == "mic" && engine != nil {
            // Loudness in decibels, mapped to 0...1 (about -50 dB to -5 dB).
            let db: Double = 20 * log10(max(micRMS, 0.000_01))
            target = max(0, min(1, (db + 50) / 45))
            hit = max(0, target - lastMic) * 4
            lastMic = target
        } else {
            let beatsPerSecond: Double = bpm / 60
            let phase: Double = (t * beatsPerSecond).truncatingRemainder(dividingBy: 1)
            let pulse: Double = exp(-phase * 5)
            // Every 4th beat a little stronger, plus a slow swell, so it feels like music.
            let bar: Double = Int(t * beatsPerSecond) % 4 == 0 ? 1.0 : 0.75
            let swell: Double = 0.5 + 0.5 * sin(t * 0.21)
            target = 0.32 + 0.45 * pulse * bar + 0.18 * swell
            hit = pulse * bar
        }
        if !playing {
            target = 0
            hit = 0
        }
        // Rise quickly, fall gently.
        let k: Double = target > level ? 0.45 : 0.12
        level += (target - level) * k
        beat = max(hit, beat * 0.86)
    }

    // MARK: Microphone

    private func startMic() {
        guard engine == nil else { return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            DispatchQueue.main.async {
                self.micDenied = !ok
                guard ok, self.running, Prefs.shared.vinylLevelSource == "mic" else { return }
                self.beginEngine()
            }
        }
    }

    private func beginEngine() {
        let e = AVAudioEngine()
        let input = e.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            let n: Int = Int(buffer.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            for i in 0..<n { sum += data[i] * data[i] }
            let rms: Double = Double((sum / Float(n)).squareRoot())
            DispatchQueue.main.async { self?.micRMS = rms }
        }
        do {
            try e.start()
            engine = e
        } catch {
            input.removeTap(onBus: 0)
        }
    }

    private func stopMic() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        micRMS = 0
    }
}

// MARK: - Lighting layers

/// Everything that glows: the lamp beam with floating dust, light pooling around the
/// record, a breathing room glow, and a colour wash whenever a new album cover arrives.
struct AtmosphereView: View {
    @ObservedObject var media = MediaController.shared
    @ObservedObject var music = MusicLevel.shared
    @ObservedObject var theme = AlbumTheme.shared
    @State private var wash: Double = 0
    @State private var washColor: Color = .clear

    var body: some View {
        let c1: Color = theme.accent
        let c2: Color = theme.light
        let lvl: Double = music.level
        return ZStack {
            // Light pooling around the turntable, pulsing with the music.
            RadialGradient(gradient: Gradient(colors: [c1.opacity(0.18 + 0.32 * lvl), Color.clear]),
                           center: UnitPoint(x: 0.56, y: 0.52), startRadius: 60, endRadius: 520 + CGFloat(lvl) * 160)
            // Second colour from the opposite side.
            RadialGradient(gradient: Gradient(colors: [c2.opacity(0.10 + 0.25 * music.beat), Color.clear]),
                           center: UnitPoint(x: 0.95, y: 0.95), startRadius: 0, endRadius: 650)
            LampBeam(color: c1, lamp: theme.light, level: lvl)
            DustMotes(time: music.time, level: lvl, color: c1)
            // Colour wash on track change.
            washColor.opacity(wash)
        }
        .allowsHitTesting(false)
        .onReceive(theme.$version) { _ in
            DispatchQueue.main.async {
                washColor = theme.accent
                wash = 0.22
                withAnimation(.easeOut(duration: 1.8)) { wash = 0 }
            }
        }
    }
}

/// A soft cone of lamp light from the top left.
struct LampBeam: View {
    let color: Color
    var lamp: Color = Color(red: 1, green: 0.88, blue: 0.65)
    let level: Double

    var body: some View {
        BeamShape()
            .fill(LinearGradient(gradient: Gradient(colors: [lamp.opacity(0.10 + 0.08 * level),
                                                            color.opacity(0.05), Color.clear]),
                                 startPoint: .top, endPoint: .bottom))
            .blur(radius: 40)
            .blendMode(.screen)
    }
}

struct BeamShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w: CGFloat = rect.width
        let h: CGFloat = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.08, y: -20))
        p.addLine(to: CGPoint(x: w * 0.22, y: -20))
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 1.05))
        p.addLine(to: CGPoint(x: w * 0.30, y: h * 1.05))
        p.closeSubpath()
        return p
    }
}

/// Specks of dust drifting through the lamp light, glinting brighter when the music swells.
struct DustMotes: View {
    let time: Double
    let level: Double
    let color: Color

    static let seeds: [(x: Double, y: Double, s: Double, sp: Double)] = {
        var list: [(x: Double, y: Double, s: Double, sp: Double)] = []
        for i in 0..<46 {
            let x: Double = VinylTextures.hash(i, 1, 99)
            let y: Double = VinylTextures.hash(i, 2, 99)
            let s: Double = 1 + VinylTextures.hash(i, 3, 99) * 2.6
            let sp: Double = 0.004 + VinylTextures.hash(i, 4, 99) * 0.012
            list.append((x: x, y: y, s: s, sp: sp))
        }
        return list
    }()

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<DustMotes.seeds.count, id: \.self) { i in
                Mote(seed: DustMotes.seeds[i], index: i, time: time, level: level, color: color, size: geo.size)
            }
        }
        .blendMode(.screen)
    }
}

struct Mote: View {
    let seed: (x: Double, y: Double, s: Double, sp: Double)
    let index: Int
    let time: Double
    let level: Double
    let color: Color
    let size: CGSize

    var body: some View {
        // Drift slowly upwards and sway; stay inside the lamp's beam.
        let rise: Double = (seed.y - time * seed.sp).truncatingRemainder(dividingBy: 1)
        let y: Double = rise < 0 ? rise + 1 : rise
        let sway: Double = sin(time * 0.4 + Double(index)) * 0.015
        let beamLeft: Double = 0.15 + y * 0.35
        let x: Double = beamLeft + seed.x * 0.22 + sway
        let glint: Double = 0.25 + 0.6 * level * (0.5 + 0.5 * sin(time * 2 + Double(index) * 1.7))
        let d: CGFloat = CGFloat(seed.s)
        return Circle()
            .fill(Color(red: 1, green: 0.93, blue: 0.8))
            .frame(width: d, height: d)
            .shadow(color: color.opacity(0.8), radius: 2)
            .opacity(glint)
            .position(x: CGFloat(x) * size.width, y: CGFloat(y) * size.height)
    }
}

// MARK: - VU meters

/// Two brass-faced VU meters with needles that swing with the music.
struct VUMeters: View {
    @ObservedObject var music = MusicLevel.shared
    let width: CGFloat

    var body: some View {
        let l: Double = music.level
        let r: Double = min(1, music.level * 0.92 + music.beat * 0.08)
        return VStack(spacing: width * 0.06) {
            VUMeter(value: l, label: "L", width: width)
            VUMeter(value: r, label: "R", width: width)
        }
    }
}

struct VUMeter: View {
    let value: Double
    let label: String
    let width: CGFloat
    @ObservedObject var theme = AlbumTheme.shared

    var body: some View {
        let h: CGFloat = width * 0.62
        let face = LinearGradient(gradient: Gradient(colors: [Color(white: 1), Color(white: 0.86)]),
                                  startPoint: .top, endPoint: .bottom)
        let angle: Double = -50 + value * 100
        return ZStack {
            RoundedRectangle(cornerRadius: 6).fill(theme.deep)
            RoundedRectangle(cornerRadius: 4).fill(face).colorMultiply(theme.light).padding(3)
                // Backlight in the album's accent, brightening with the music.
                .overlay(RoundedRectangle(cornerRadius: 4).fill(theme.accent.opacity(0.08 + 0.22 * value)).padding(3))
            // Scale.
            ForEach(0..<11) { i in
                VUTick(index: i, width: width)
            }
            Text("VU").font(.system(size: width * 0.09, weight: .bold, design: .serif))
                .foregroundColor(theme.ink)
                .offset(y: h * 0.12)
            Text(label).font(.system(size: width * 0.07, weight: .bold, design: .serif))
                .foregroundColor(theme.ink.opacity(0.6))
                .offset(x: -width * 0.38, y: h * 0.3)
            // Needle.
            Capsule().fill(Color(white: 0.1))
                .frame(width: 1.5, height: h * 0.72)
                .offset(y: -h * 0.36)
                .rotationEffect(.degrees(angle))
                .offset(y: h * 0.4)
                .animation(.interpolatingSpring(stiffness: 120, damping: 9), value: angle)
            Circle().fill(Color(white: 0.15)).frame(width: 6, height: 6).offset(y: h * 0.4)
        }
        .frame(width: width, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: Color.black.opacity(0.5), radius: 4, x: 0, y: 3)
    }
}

struct VUTick: View {
    let index: Int
    let width: CGFloat

    var body: some View {
        let h: CGFloat = width * 0.62
        let a: Double = -50 + Double(index) * 10
        let red: Bool = index >= 8
        let tick: Color = red ? Color(red: 0.8, green: 0.15, blue: 0.1) : Color(red: 0.3, green: 0.18, blue: 0.08)
        let len: CGFloat = index % 5 == 0 ? 7 : 4
        return Rectangle().fill(tick)
            .frame(width: 1.2, height: len)
            .offset(y: -h * 0.6)
            .rotationEffect(.degrees(a))
            .offset(y: h * 0.4)
    }
}

// MARK: - Touch Bar light show

/// A diffused glow across the whole Touch Bar, like an RGB light bar behind frosted acrylic:
/// soft colour gradients from the album that drift along and swell with the music.
/// Tap it to play or pause, swipe to skip, and hold for the GlassMac controls.
final class TouchBarLightView: NSView {
    private let base = CAGradientLayer()
    private var blobs: [CAGradientLayer] = []
    private let core = CAGradientLayer()
    private let depth = CAGradientLayer()
    private var timer: Timer?
    private var clock: Double = 0
    private var flow: Double = 0
    private var panStart: CGFloat = 0
    var onHold: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let root = layer else { return }
        root.backgroundColor = NSColor.black.cgColor
        root.cornerRadius = 6
        root.masksToBounds = true

        base.startPoint = CGPoint(x: 0, y: 0.5)
        base.endPoint = CGPoint(x: 1, y: 0.5)
        root.addSublayer(base)

        for _ in 0..<4 {
            let g = CAGradientLayer()
            g.type = .radial
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            root.addSublayer(g)
            blobs.append(g)
        }

        // Frosted acrylic: a soft bright core along the middle...
        core.startPoint = CGPoint(x: 0.5, y: 0)
        core.endPoint = CGPoint(x: 0.5, y: 1)
        core.colors = [NSColor.white.withAlphaComponent(0).cgColor, NSColor.white.withAlphaComponent(0.22).cgColor,
                       NSColor.white.withAlphaComponent(0).cgColor]
        core.locations = [0.15, 0.5, 0.85]
        root.addSublayer(core)
        // ...and light falling off towards the top and bottom edges.
        depth.startPoint = CGPoint(x: 0.5, y: 0)
        depth.endPoint = CGPoint(x: 0.5, y: 1)
        depth.colors = [NSColor.black.withAlphaComponent(0.45).cgColor, NSColor.black.withAlphaComponent(0).cgColor,
                        NSColor.black.withAlphaComponent(0).cgColor, NSColor.black.withAlphaComponent(0.45).cgColor]
        depth.locations = [0, 0.3, 0.7, 1]
        root.addSublayer(depth)

        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped))
        tap.allowedTouchTypes = .direct
        addGestureRecognizer(tap)
        let pan = NSPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.allowedTouchTypes = .direct
        addGestureRecognizer(pan)
        let hold = NSPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.allowedTouchTypes = .direct
        hold.minimumPressDuration = 0.6
        addGestureRecognizer(hold)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 30) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else {
            TouchBarController.log("Light view left the Touch Bar")
            return
        }
        let w: Int = Int(bounds.width)
        let h: Int = Int(bounds.height)
        let playing: String = MediaController.shared.isPlaying ? "yes" : "no"
        TouchBarController.log("Light view is on the Touch Bar, size \(w)x\(h), music playing: \(playing)")
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.draw() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func layout() {
        super.layout()
        let w: Int = Int(bounds.width)
        if w > 0 && w != lastLoggedWidth {
            lastLoggedWidth = w
            TouchBarController.log("Light view width is now \(w)")
        }
    }
    private var lastLoggedWidth: Int = 0

    @objc private func tapped() { MediaController.shared.playPause() }

    @objc private func panned(_ g: NSPanGestureRecognizer) {
        let dx: CGFloat = g.translation(in: self).x
        if g.state == .ended {
            if dx > 60 { MediaController.shared.next() }
            if dx < -60 { MediaController.shared.previous() }
        }
    }

    @objc private func held(_ g: NSPressGestureRecognizer) {
        if g.state == .began { onHold?() }
    }

    /// A colour from the palette at a point 0...1 along it, blending smoothly and wrapping round.
    static func sample(_ colors: [NSColor], _ t: Double) -> NSColor {
        guard !colors.isEmpty else { return .white }
        let n: Int = colors.count
        var f: Double = t.truncatingRemainder(dividingBy: 1)
        if f < 0 { f += 1 }
        let x: Double = f * Double(n)
        let i: Int = min(n - 1, Int(x))
        let j: Int = (i + 1) % n
        let frac: CGFloat = CGFloat(x - Double(i))
        let a: NSColor = colors[i].usingColorSpace(.deviceRGB) ?? colors[i]
        let b: NSColor = colors[j].usingColorSpace(.deviceRGB) ?? colors[j]
        return a.blended(withFraction: frac, of: b) ?? a
    }

    private func draw() {
        let music = MusicLevel.shared
        let colors: [NSColor] = MoodEngine.touchBarColors
        let bounds: CGRect = self.bounds
        guard bounds.width > 0 else { return }
        clock += 1.0 / 30.0
        let playing: Bool = MediaController.shared.isPlaying
        // The colours drift along faster when the music is loud; slowly breathe when paused.
        let energy: Double = MoodEngine.shared.energy
        let level: Double = playing ? music.level : 0.25 + 0.12 * sin(clock * (0.8 + energy))
        flow += (0.0025 + 0.01 * level) * (playing ? 1 : 0.4 + energy * 0.4)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = bounds
        var stops: [CGColor] = []
        for k in 0..<7 {
            stops.append(TouchBarLightView.sample(colors, flow + Double(k) / 6.0 * 0.85).cgColor)
        }
        base.colors = stops
        base.opacity = Float(0.45 + 0.4 * level)

        // Glowing hot spots that wander and swell on the beat.
        for (i, g) in blobs.enumerated() {
            let fi: Double = Double(i)
            let x: CGFloat = bounds.width * CGFloat(0.5 + 0.45 * sin(clock * (0.23 + 0.07 * fi) + fi * 1.7))
            let w: CGFloat = bounds.width * CGFloat(0.28 + 0.1 * music.beat)
            let h: CGFloat = bounds.height * 3.2
            g.frame = CGRect(x: x - w / 2, y: bounds.midY - h / 2, width: w, height: h)
            let c: NSColor = TouchBarLightView.sample(colors, flow * 1.3 + fi * 0.27)
            let strength: CGFloat = CGFloat(0.35 + 0.45 * level + 0.25 * music.beat)
            g.colors = [c.withAlphaComponent(min(1, strength)).cgColor, c.withAlphaComponent(0).cgColor]
        }
        core.frame = bounds
        core.opacity = Float(0.5 + 0.5 * level)
        depth.frame = bounds
        CATransaction.commit()
    }
}

// MARK: - Settings

struct AtmosphereSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var music = MusicLevel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Atmospheric lighting (lamp beam, dust, light pooling round the turntable)", isOn: $prefs.vinylAtmosphere)
            Picker("Lights follow", selection: $prefs.vinylLevelSource) {
                Text("A simulated beat").tag("beat")
                Text("Real loudness (mic)").tag("mic")
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(width: 330)
            Hint(prefs.vinylLevelSource == "mic"
                 ? "Listens through your microphone to how loud the music really is, so play it out loud. Nothing is recorded or saved."
                 : "macOS doesn't let apps hear what your Mac is playing without installing an extra sound driver, so the lights pulse to a beat picked for each song. Choose the mic option to react to the real volume.")
            if music.micDenied && prefs.vinylLevelSource == "mic" {
                Hint("Microphone access is off. Switch GlassMac on in System Preferences → Security & Privacy → Microphone.")
            }
            Toggle("VU meters on the turntable", isOn: $prefs.vinylMeters)
            Toggle("Touch Bar light show", isOn: $prefs.vinylTouchBar)
        }
    }
}

import AppKit
import SwiftUI

/// Spots Siri by colour: watches a small box where the Siri orb appears (top-right on macOS 11)
/// and recognises the orb's rainbow colours. GlassMac's own windows (like the glow) are left out
/// of the picture, so the glow can't trigger itself. Needs Screen Recording permission.
final class SiriColorDetector: ObservableObject {
    static let shared = SiriColorDetector()

    static let bins = 12

    @Published var teaching = false
    @Published var status = ""
    @Published var lastMatch: Double = 0      // live readout while teaching
    private var boxPanel: GlassPanel?
    private var hits = 0
    private var misses = 0
    private(set) var orbShowing = false

    // MARK: Box (in screen points, measured from the top-right corner of the main screen)

    var box: CGRect {
        let prefs = Prefs.shared
        let screen: CGRect = NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size: CGFloat = CGFloat(prefs.siriBoxSize)
        let x: CGFloat = screen.width - CGFloat(prefs.siriBoxRight) - size
        let y: CGFloat = CGFloat(prefs.siriBoxTop)
        return CGRect(x: x, y: y, width: size, height: size)   // top-left origin, like Core Graphics
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    static func askPermission() {
        if !CGRequestScreenCaptureAccess() {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    // MARK: Looking at the box

    struct Reading {
        let colourful: Double     // share of strongly coloured pixels
        let hues: [Double]        // how those pixels spread over the colour wheel
    }

    /// A small picture of the box, without any of GlassMac's own windows in it.
    func capture() -> CGImage? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let me: Int = Int(ProcessInfo.processInfo.processIdentifier)
        var ids: [CGWindowID] = []
        for info in list {
            let pid: Int = (info[kCGWindowOwnerPID as String] as? NSNumber)?.intValue ?? 0
            if pid == me { continue }
            if let n = info[kCGWindowNumber as String] as? NSNumber { ids.append(CGWindowID(n.uint32Value)) }
        }
        guard !ids.isEmpty else { return nil }
        var pointers: [UnsafeRawPointer?] = []
        for id in ids { pointers.append(UnsafeRawPointer(bitPattern: UInt(id))) }
        guard let cfArray = CFArrayCreate(kCFAllocatorDefault, &pointers, pointers.count, nil) else { return nil }
        return CGImage(windowListFromArrayScreenBounds: box, windowArray: cfArray, imageOption: [.nominalResolution])
    }

    func read() -> Reading? {
        guard let image = capture() else { return nil }
        let side: Int = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let drawn: Bool = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var hues = [Double](repeating: 0, count: SiriColorDetector.bins)
        var coloured: Double = 0
        for i in 0..<(side * side) {
            let r: Double = Double(pixels[i * 4]) / 255
            let g: Double = Double(pixels[i * 4 + 1]) / 255
            let b: Double = Double(pixels[i * 4 + 2]) / 255
            let mx: Double = max(r, max(g, b))
            let mn: Double = min(r, min(g, b))
            let sat: Double = mx == 0 ? 0 : (mx - mn) / mx
            guard sat > 0.35 && mx > 0.35 else { continue }
            coloured += 1
            let hue: Double = SiriColorDetector.hue(r, g, b, mx, mn)
            let bin: Int = min(SiriColorDetector.bins - 1, Int(hue * Double(SiriColorDetector.bins)))
            hues[bin] += 1
        }
        if coloured > 0 {
            for k in 0..<hues.count { hues[k] /= coloured }
        }
        return Reading(colourful: coloured / Double(side * side), hues: hues)
    }

    static func hue(_ r: Double, _ g: Double, _ b: Double, _ mx: Double, _ mn: Double) -> Double {
        let d: Double = mx - mn
        if d == 0 { return 0 }
        var h: Double
        if mx == r {
            h = (g - b) / d
        } else if mx == g {
            h = 2 + (b - r) / d
        } else {
            h = 4 + (r - g) / d
        }
        h /= 6
        if h < 0 { h += 1 }
        return h
    }

    static func similarity(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count else { return 0 }
        var dot: Double = 0
        var na: Double = 0
        var nb: Double = 0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        if na == 0 || nb == 0 { return 0 }
        return dot / (na.squareRoot() * nb.squareRoot())
    }

    /// How sure we are that the learned orb is in the box right now (0...1).
    func match(_ r: Reading) -> Double {
        let prefs = Prefs.shared
        guard prefs.siriColorLearned, prefs.siriColorProfile.count == SiriColorDetector.bins else { return 0 }
        guard r.colourful >= prefs.siriColorThreshold else { return 0 }
        return SiriColorDetector.similarity(r.hues, prefs.siriColorProfile)
    }

    /// Called about four times a second by the Siri glow. Needs two looks in a row to switch on,
    /// and a few to switch off, so the orb's animation doesn't make the glow flicker.
    func check() -> Bool {
        let prefs = Prefs.shared
        guard prefs.siriColorLearned, !teaching, SiriColorDetector.hasPermission, let r = read() else {
            orbShowing = false
            return false
        }
        if match(r) > 0.78 {
            hits += 1
            misses = 0
        } else {
            misses += 1
            hits = 0
        }
        if hits >= 2 { orbShowing = true }
        if misses >= 3 { orbShowing = false }
        return orbShowing
    }

    // MARK: Teaching

    /// Shows the box so you can drag it over the spot where the Siri orb appears.
    func showBox() {
        if boxPanel == nil {
            let p = GlassPanel(level: .statusBar)
            p.isMovableByWindowBackground = true
            p.contentView = NSHostingView(rootView: SiriBoxView())
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: p, queue: .main) { [weak self] _ in
                self?.boxMoved()
            }
            boxPanel = p
        }
        placeBox()
        boxPanel?.orderFrontRegardless()
    }

    func hideBox() {
        boxPanel?.orderOut(nil)
    }

    func placeBox() {
        guard let p = boxPanel, let screen = NSScreen.screens.first else { return }
        let b = box
        // Core Graphics counts from the top; AppKit from the bottom.
        let frame = NSRect(x: b.minX, y: screen.frame.maxY - b.maxY, width: b.width, height: b.height)
        if p.frame != frame { p.setFrame(frame, display: true) }
    }

    private func boxMoved() {
        guard let p = boxPanel, let screen = NSScreen.screens.first else { return }
        let prefs = Prefs.shared
        let right: Double = Double(screen.frame.maxX - p.frame.maxX)
        let top: Double = Double(screen.frame.maxY - p.frame.maxY)
        prefs.siriBoxRight = max(0, right)
        prefs.siriBoxTop = max(0, top)
    }

    /// Learns the orb: a moment of the empty corner first, then the brightest, most colourful
    /// look while you press Siri.
    func learn(done: @escaping (String) -> Void) {
        guard SiriColorDetector.hasPermission else {
            SiriColorDetector.askPermission()
            done("GlassMac needs Screen Recording permission to see the Siri orb. Switch GlassMac on in System Preferences → Security & Privacy → Screen Recording, then reopen GlassMac and try again.")
            return
        }
        teaching = true
        showBox()
        status = "Keep still for a second…"
        var empty: [Reading] = []
        var best: Reading?
        let started = Date()
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            let t: Double = Date().timeIntervalSince(started)
            guard let r = self.read() else { return }
            self.lastMatch = r.colourful
            if t < 1.2 {
                empty.append(r)
                return
            }
            if t < 1.4 { self.status = "Now press Siri on the Touch Bar…" }
            if best == nil || r.colourful > best!.colourful { best = r }
            guard t >= 11 else { return }
            timer.invalidate()
            self.teaching = false
            self.finish(empty: empty, orb: best, done: done)
        }
    }

    private func finish(empty: [Reading], orb: Reading?, done: (String) -> Void) {
        var base: Double = 0
        for r in empty { base = max(base, r.colourful) }
        guard let o = orb, o.colourful > base + 0.08 else {
            status = ""
            done("Didn't see the Siri orb in the box. Drag the box to exactly where the orb appears, then try again.")
            return
        }
        let prefs = Prefs.shared
        prefs.siriColorProfile = o.hues
        // Halfway between the empty corner and the orb.
        prefs.siriColorThreshold = base + (o.colourful - base) * 0.5
        prefs.siriColorLearned = true
        status = ""
        hideBox()
        let pct: Int = Int(o.colourful * 100)
        done("Learned the Siri orb (\(pct)% colourful). The glow will now follow Siri. ✨")
    }
}

/// The dashed box you drag over the Siri orb's spot.
struct SiriBoxView: View {
    @ObservedObject var detector = SiriColorDetector.shared
    @State private var pulse = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.06))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AngularGradient(gradient: Gradient(colors: SiriGlowView.colors), center: .center),
                              style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                .opacity(pulse ? 1 : 0.55)
            WindowDragArea()
        }
        .onAppear {
            withAnimation(Animation.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
        }
        .help("Drag me to where the Siri orb appears")
    }
}

/// Settings card for the colour method.
struct SiriColorSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var detector = SiriColorDetector.shared
    @State private var result = ""
    @State private var boxShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Spot Siri by colour (works with the Touch Bar Siri button)").font(.system(size: 12, weight: .semibold))
            Hint("1. Click Show box and drag the dashed box onto the spot where the Siri orb appears. 2. Click Learn, wait a second, then press Siri on the Touch Bar.")
            HStack(spacing: 8) {
                Button(boxShown ? "Hide box" : "Show box") {
                    boxShown.toggle()
                    if boxShown { detector.showBox() } else { detector.hideBox() }
                }
                Button(detector.teaching ? "Learning…" : "Learn the Siri orb") {
                    result = ""
                    detector.learn { text in
                        result = text
                        boxShown = false
                    }
                }
                .disabled(detector.teaching)
                if prefs.siriColorLearned {
                    Button("Forget") { prefs.siriColorLearned = false }
                }
            }
            LabeledSlider(label: "Box size", left: "Small", right: "Big",
                          value: Binding(get: { prefs.siriBoxSize }, set: { prefs.siriBoxSize = $0; detector.placeBox() }),
                          range: 30...160)
            if detector.teaching {
                Text(detector.status).font(.system(size: 12, weight: .semibold)).foregroundColor(.orange)
            }
            if !result.isEmpty { Hint(result) }
            if !SiriColorDetector.hasPermission {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    Text("Needs Screen Recording permission").font(.system(size: 12))
                    Button("Allow") { SiriColorDetector.askPermission() }
                }
                Hint("GlassMac only looks inside the little box, a few times a second, and never saves or sends the picture. After each GlassMac update macOS may ask again.")
            } else if prefs.siriColorLearned {
                Label("Siri orb learned", systemImage: "checkmark.seal.fill").font(.system(size: 12)).foregroundColor(.green)
            }
        }
    }
}

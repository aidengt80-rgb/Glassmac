import SwiftUI
import AppKit

/// The iPhone-style rainbow glow that flows around the edges of the screen while Siri is listening.
/// GlassMac notices Siri's window appear and fades the glow in; it melts away when Siri closes.
final class SiriGlowController {
    static let shared = SiriGlowController()

    private var panel: GlassPanel?
    private var timer: Timer?
    private var showing = false
    private var previewUntil: Date?

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.check() }
    }

    /// Shows the glow for a few seconds so you can see it (Settings → Siri Glow → Preview).
    func preview(seconds: TimeInterval = 4) {
        previewUntil = Date().addingTimeInterval(seconds)
        check()
    }

    private func check() {
        let previewing = (previewUntil ?? .distantPast) > Date()
        var siri: Bool = false
        if Prefs.shared.siriGlow {
            // Two ways to spot Siri: its window, or the orb's colours in the learned box.
            siri = SiriGlowController.siriIsShowing() || SiriColorDetector.shared.check()
        }
        let want = previewing || siri
        if want != showing {
            showing = want
            want ? show() : hide()
        }
    }

    /// Window owners that mean Siri is on screen. macOS 11 draws Siri from "SiriNCService"
    /// (often shown as just "Siri"); "Teach GlassMac" in Settings can add others it spots.
    static let knownOwners: [String] = ["siri", "sirincservice", "assistant", "assistantd", "siriactionsd", "corespeechd"]

    /// System windows that come and go but are never Siri.
    static let notSiri: Set<String> = ["Window Server", "Dock", "SystemUIServer", "Control Center", "Notification Center",
                                       "Spotlight", "TextInputMenuAgent", "Screenshot", "loginwindow", "Finder"]

    static func isSiriOwner(_ owner: String) -> Bool {
        let o: String = owner.lowercased()
        if o.contains("siri") { return true }
        if knownOwners.contains(o) { return true }
        return Prefs.shared.siriLearnedOwners.contains(owner)
    }

    struct WindowInfo {
        let owner: String
        let frame: CGRect
        let layer: Int

        /// Owner plus rough size, e.g. "Siri|60|60". Lets GlassMac learn Siri's orb even when a
        /// shared system process draws it.
        var signature: String {
            let w: Int = Int((frame.width / 10).rounded()) * 10
            let h: Int = Int((frame.height / 10).rounded()) * 10
            return "\(owner)|\(w)|\(h)"
        }

        var describe: String {
            return "\(owner)  size \(Int(frame.width))x\(Int(frame.height))  at \(Int(frame.minX)),\(Int(frame.minY))  layer \(layer)"
        }
    }

    /// Every visible window that isn't GlassMac's (no special permission needed).
    static func visibleWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me: Int = Int(ProcessInfo.processInfo.processIdentifier)
        var result: [WindowInfo] = []
        for info in list {
            guard let owner = info[kCGWindowOwnerName as String] as? String else { continue }
            let pid: Int = (info[kCGWindowOwnerPID as String] as? NSNumber)?.intValue ?? 0
            if pid == me { continue }
            let alpha: Double = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            if alpha < 0.05 { continue }
            let layer: Int = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            var frame = CGRect.zero
            if let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
               let b = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) {
                frame = b
            }
            result.append(WindowInfo(owner: owner, frame: frame, layer: layer))
        }
        return result
    }

    static func siriIsShowing() -> Bool {
        let learned: [String] = Prefs.shared.siriLearnedOwners
        for w in visibleWindows() {
            // The Siri orb can be small (about 55 points), so allow small windows.
            guard w.frame.width >= 30 && w.frame.height >= 30 else { continue }
            if learned.contains(w.signature) { return true }
            if isSiriOwner(w.owner) { return true }
        }
        return false
    }

    // MARK: Teach GlassMac what Siri looks like on this Mac

    /// Records which new windows appear in the next few seconds while you open Siri, remembers them
    /// so the glow knows them from now on, and writes a detailed log you can share.
    func learn(seconds: TimeInterval = 10, done: @escaping (String) -> Void) {
        let start: [WindowInfo] = SiriGlowController.visibleWindows()
        var baseline = Set<String>()
        for w in start { baseline.insert(w.signature) }
        var seen: [String: WindowInfo] = [:]
        let screen: CGSize = NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900)
        let started = Date()
        Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { timer in
            for w in SiriGlowController.visibleWindows() where !baseline.contains(w.signature) {
                let small: Bool = w.frame.width < 30 || w.frame.height < 30
                let huge: Bool = w.frame.width > screen.width * 0.9 && w.frame.height > screen.height * 0.9
                if small || huge { continue }
                seen[w.signature] = w
            }
            guard Date().timeIntervalSince(started) >= seconds else { return }
            timer.invalidate()
            var lines: [String] = ["GlassMac Siri check, \(Date())", "macOS " + ProcessInfo.processInfo.operatingSystemVersionString, "",
                                   "Windows before Siri:"]
            for w in start { lines.append("  " + w.describe) }
            lines.append("")
            lines.append("New windows while Siri was open:")
            let found: [String] = seen.keys.sorted()
            if found.isEmpty { lines.append("  none") }
            for key in found { if let w = seen[key] { lines.append("  " + w.describe) } }
            let log: String = lines.joined(separator: "\n")
            let path: String = NSHomeDirectory() + "/Library/Logs/GlassMac-siri.log"
            try? log.write(toFile: path, atomically: true, encoding: .utf8)
            let prefs = Prefs.shared
            for key in found where !prefs.siriLearnedOwners.contains(key) {
                prefs.siriLearnedOwners.append(key)
            }
            if found.isEmpty {
                done("No new window showed up. Try again and open Siri within 10 seconds.")
            } else {
                var names: [String] = []
                for key in found { if let w = seen[key], !names.contains(w.owner) { names.append(w.owner) } }
                done("Learned Siri's window (" + names.joined(separator: ", ") + "). The glow will now follow Siri.")
            }
        }
    }

    private func show() {
        guard let screen = NSScreen.screens.first else { return }
        let p = GlassPanel(level: .screenSaver)
        p.ignoresMouseEvents = true
        p.contentView = NSHostingView(rootView: SiriGlowView())
        p.setFrame(screen.frame, display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.45
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1
        }
        panel?.orderOut(nil)
        panel = p
    }

    private func hide() {
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.6
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            p.animator().alphaValue = 0
        }, completionHandler: {
            p.orderOut(nil)
        })
    }
}

struct SiriGlowView: View {
    @ObservedObject var prefs = Prefs.shared
    @State private var spin = false
    @State private var breathe = false
    @State private var appear = false

    static let colors: [Color] = [
        Color(red: 1.00, green: 0.55, blue: 0.20),   // orange
        Color(red: 1.00, green: 0.30, blue: 0.55),   // pink
        Color(red: 0.75, green: 0.35, blue: 1.00),   // purple
        Color(red: 0.30, green: 0.50, blue: 1.00),   // blue
        Color(red: 0.25, green: 0.85, blue: 1.00),   // cyan
        Color(red: 1.00, green: 0.45, blue: 0.75),   // pink again
        Color(red: 1.00, green: 0.55, blue: 0.20)    // back to orange so it loops seamlessly
    ]

    /// Colour sets you can pick in Settings → Music & Siri.
    static func palette(_ name: String) -> [Color] {
        switch name {
        case "ocean":
            return [Color(red: 0.10, green: 0.45, blue: 1.0), Color(red: 0.25, green: 0.85, blue: 1.0),
                    Color(red: 0.45, green: 1.0, blue: 0.85), Color(red: 0.30, green: 0.55, blue: 1.0),
                    Color(red: 0.10, green: 0.45, blue: 1.0)]
        case "sunset":
            return [Color(red: 1.0, green: 0.35, blue: 0.25), Color(red: 1.0, green: 0.65, blue: 0.20),
                    Color(red: 1.0, green: 0.30, blue: 0.55), Color(red: 0.70, green: 0.30, blue: 0.90),
                    Color(red: 1.0, green: 0.35, blue: 0.25)]
        case "aurora":
            return [Color(red: 0.30, green: 1.0, blue: 0.60), Color(red: 0.25, green: 0.75, blue: 1.0),
                    Color(red: 0.65, green: 0.35, blue: 1.0), Color(red: 0.30, green: 1.0, blue: 0.80),
                    Color(red: 0.30, green: 1.0, blue: 0.60)]
        case "theme":
            let t: [Color] = Prefs.shared.tintColors
            return [t[0], t[1], Color.white.opacity(0.9), t[1], t[0]]
        default:
            return colors
        }
    }

    var body: some View {
        let thick: CGFloat = CGFloat(max(0.3, prefs.siriThickness))
        let bright: Double = max(0.2, min(1, prefs.siriBrightness))
        let haze: CGFloat = (breathe ? 70 : 50) * thick
        let glow: CGFloat = (breathe ? 22 : 16) * thick
        let edge: CGFloat = 5 * thick
        return GeometryReader { geo in
            ZStack {
                // Wide soft haze, a medium glow and a crisp bright edge: three layers like iOS.
                glowLayer(size: geo.size, width: haze, blur: 45 * thick, opacity: 0.55 * bright, speed: 1.0)
                glowLayer(size: geo.size, width: glow, blur: 12 * thick, opacity: 0.85 * bright, speed: 1.25)
                glowLayer(size: geo.size, width: edge, blur: 1.5, opacity: bright, speed: 1.5)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // Sweeps in from slightly larger, settling onto the screen edge.
            .scaleEffect(appear ? 1 : 1.04)
            .opacity(appear ? 1 : 0)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { appear = true }
            let turn: Double = 4 / max(0.25, prefs.siriSpeed)
            withAnimation(Animation.linear(duration: turn).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(Animation.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { breathe = true }
        }
    }

    /// A slowly turning rainbow, shown only along the screen's border.
    private func glowLayer(size: CGSize, width: CGFloat, blur: CGFloat, opacity: Double, speed: Double) -> some View {
        let side = max(size.width, size.height) * 1.6
        return ZStack {
            AngularGradient(gradient: Gradient(colors: SiriGlowView.palette(prefs.siriPalette)), center: .center)
                .frame(width: side, height: side)
                .rotationEffect(.degrees(spin ? 360 * speed : 0))
        }
        .frame(width: size.width, height: size.height)   // the big turning gradient, centred on the screen
        .mask(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white, lineWidth: width)
                .blur(radius: blur)
                .frame(width: size.width, height: size.height)
        )
        .opacity(opacity)
    }
}

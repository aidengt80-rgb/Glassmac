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
        let want = previewing || (Prefs.shared.siriGlow && SiriGlowController.siriIsShowing())
        if want != showing {
            showing = want
            want ? show() : hide()
        }
    }

    /// Siri draws its window from a process named "Siri" (or a Siri helper). Window owner names
    /// are readable without any special permission.
    static func siriIsShowing() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        for info in list {
            guard let owner = info[kCGWindowOwnerName as String] as? String, owner.hasPrefix("Siri") else { continue }
            if let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
               let b = CGRect(dictionaryRepresentation: boundsDict as CFDictionary), b.width > 60, b.height > 60 {
                return true
            }
        }
        return false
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

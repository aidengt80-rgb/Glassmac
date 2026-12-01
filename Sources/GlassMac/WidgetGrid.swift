import AppKit
import SwiftUI

/// Widgets snap to a tidy grid when you let go of them. While you drag, faint dots show the grid.
final class WidgetGrid {
    static let shared = WidgetGrid()

    private var observers: [ObjectIdentifier: NSObjectProtocol] = [:]
    private var watched: [ObjectIdentifier: NSWindow] = [:]
    private var poll: Timer?
    private var dragging: NSWindow?
    private var snapping = false
    private var overlay: GlassPanel?

    func watch(_ w: NSWindow) {
        let id = ObjectIdentifier(w)
        guard observers[id] == nil else { return }
        watched[id] = w
        observers[id] = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: w, queue: .main) { [weak self, weak w] _ in
            guard let self = self, let w = w else { return }
            self.moved(w)
        }
    }

    func unwatch(_ w: NSWindow) {
        let id = ObjectIdentifier(w)
        if let o = observers[id] { NotificationCenter.default.removeObserver(o) }
        observers[id] = nil
        watched[id] = nil
        if dragging === w { finish() }
    }

    func isWatched(_ w: NSWindow?) -> Bool {
        guard let w = w else { return false }
        return watched[ObjectIdentifier(w)] != nil
    }

    /// A drag started on a widget (from its glass background).
    func dragBegan(_ w: NSWindow?) {
        guard let w = w, isWatched(w), Prefs.shared.widgetGrid else { return }
        track(w)
    }

    private func moved(_ w: NSWindow) {
        // Only real drags (mouse held); GlassMac moving a widget itself isn't snapped here.
        guard Prefs.shared.widgetGrid, !snapping, NSEvent.pressedMouseButtons & 1 != 0 else { return }
        track(w)
    }

    /// Follows the drag until the mouse button comes up, then snaps.
    private func track(_ w: NSWindow) {
        if dragging !== w {
            dragging = w
            showOverlay(on: w.screen ?? NSScreen.main)
        }
        guard poll == nil else { return }
        let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if NSEvent.pressedMouseButtons & 1 == 0 { self.finish() }
        }
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    private func finish() {
        poll?.invalidate()
        poll = nil
        hideOverlay()
        guard let w = dragging else { return }
        dragging = nil
        snap(w)
    }

    static func step() -> CGFloat { CGFloat(max(8, min(80, Prefs.shared.widgetGridSize))) }

    /// Puts the widget's card (not its shadow margin) on the nearest grid point, inside the screen.
    func snap(_ w: NSWindow) {
        guard Prefs.shared.widgetGrid, let screen = w.screen ?? NSScreen.main else { return }
        let area: NSRect = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        let m: CGFloat = WidgetKind.margin
        let g: CGFloat = WidgetGrid.step()
        let card: NSRect = w.frame.insetBy(dx: m, dy: m)
        // Grid counted from the top left of the usable screen.
        var x: CGFloat = area.minX + ((card.minX - area.minX) / g).rounded() * g
        var top: CGFloat = area.maxY - ((area.maxY - card.maxY) / g).rounded() * g
        x = min(max(x, area.minX), max(area.minX, area.maxX - card.width))
        top = max(min(top, area.maxY), min(area.maxY, area.minY + card.height))
        let target = NSRect(x: x - m, y: top - card.height - m, width: w.frame.width, height: w.frame.height)
        guard abs(target.minX - w.frame.minX) > 0.5 || abs(target.minY - w.frame.minY) > 0.5 else { return }
        snapping = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            w.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            w.setFrame(target, display: true)
            if !w.frameAutosaveName.isEmpty { w.saveFrame(usingName: w.frameAutosaveName) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.snapping = false }
        })
    }

    /// Snaps every widget at once (used when the grid is switched on or its size changes).
    func snapAll() {
        for (_, w) in watched { snap(w) }
    }

    // MARK: Dots

    private func showOverlay(on screen: NSScreen?) {
        guard overlay == nil, let screen = screen else { return }
        let p = GlassPanel(level: NSWindow.Level(rawValue: NSWindow.Level.desktopWidget.rawValue - 1))
        p.ignoresMouseEvents = true
        let area: NSRect = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        p.contentView = NSHostingView(rootView: GridDots(step: WidgetGrid.step(), area: area, screen: screen.frame))
        p.setFrame(screen.frame, display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        overlay = p
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            p.animator().alphaValue = 1
        }
    }

    private func hideOverlay() {
        guard let p = overlay else { return }
        overlay = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            p.animator().alphaValue = 0
        }, completionHandler: { p.orderOut(nil) })
    }
}

/// Faint dots on every grid point, drawn as one shape.
struct GridDots: View {
    let step: CGFloat
    let area: NSRect
    let screen: NSRect

    var body: some View {
        GridDotsShape(step: step, area: area, screen: screen)
            .fill(Color.white.opacity(0.35))
            .shadow(color: Color.black.opacity(0.3), radius: 1, x: 0, y: 0)
            .allowsHitTesting(false)
    }
}

struct GridDotsShape: Shape {
    let step: CGFloat
    let area: NSRect
    let screen: NSRect

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let d: CGFloat = 2.4
        // Screen coordinates start at the bottom, SwiftUI's at the top.
        let left: CGFloat = area.minX - screen.minX
        let top: CGFloat = screen.maxY - area.maxY
        var y: CGFloat = top
        let bottom: CGFloat = screen.maxY - area.minY
        var count: Int = 0
        while y <= bottom && count < 20000 {
            var x: CGFloat = left
            while x <= left + area.width && count < 20000 {
                p.addEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d))
                x += step
                count += 1
            }
            y += step
        }
        return p
    }
}

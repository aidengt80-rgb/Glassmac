import SwiftUI
import AppKit

/// The real macOS blur, wrapped for SwiftUI.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
    }
}

/// "Liquid Glass" style background: blur + colour tint + shiny top highlight + bright rim.
struct GlassBackground: View {
    @ObservedObject var prefs = Prefs.shared
    var radius: CGFloat
    var bordered: Bool = true
    var draggable: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tint = prefs.glassTint
        return ZStack {
            VisualEffect(material: .hudWindow)

            // Colour tint
            LinearGradient(gradient: Gradient(colors: tint.colors),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(prefs.glassStrength * 0.45)

            // Specular sheen across the top, like light hitting curved glass
            LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.06), Color.clear]),
                           startPoint: .top, endPoint: .center)

            // Soft glow from the bottom edge (light refracting through)
            LinearGradient(gradient: Gradient(colors: [Color.clear, Color.white.opacity(0.10)]),
                           startPoint: .center, endPoint: .bottom)

            if draggable { WindowDragArea() }
        }
        .clipShape(shape)
        .overlay(
            Group {
                if bordered {
                    shape.strokeBorder(
                        LinearGradient(gradient: Gradient(colors: [Color.white.opacity(0.85), Color.white.opacity(0.12), Color.white.opacity(0.45)]),
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1.2)
                }
            }
        )
    }
}

extension View {
    /// Wraps a view in a floating glass card with a soft shadow.
    func liquidGlass(radius: CGFloat, draggable: Bool = false, shadow: CGFloat = 12) -> some View {
        self
            .background(GlassBackground(radius: radius, draggable: draggable))
            .shadow(color: Color.black.opacity(0.28), radius: shadow, x: 0, y: shadow / 2)
    }
}

/// An invisible area that lets you drag the window it is in.
final class DragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView { DragNSView() }
    func updateNSView(_ nsView: DragNSView, context: Context) {}
}

/// A borderless, see-through floating window used for the bars and widgets.
final class GlassPanel: NSPanel {
    var allowsKey = false

    init(level: NSWindow.Level) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

extension NSWindow.Level {
    /// Just above the desktop icons, below every normal window.
    static let desktopWidget = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
}

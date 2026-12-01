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

/// iOS 26-style "Liquid Glass": a clear lens rather than frosted plastic.
///  - light blur you can see through (adjustable "Clarity")
///  - twin specular highlights on the rim (top-left and bottom-right), like light on a curved edge
///  - a soft inner glow and a faint dark inner edge, so the shape reads as thick glass
///  - a gentle top sheen and a wide, soft shadow
struct GlassBackground: View {
    @ObservedObject var prefs = Prefs.shared
    var radius: CGFloat
    var bordered: Bool = true
    var draggable: Bool = false
    /// Extra colours washed into the glass (e.g. album art), drawn under the rim so the edges stay crisp.
    var glow: [Color] = []

    /// Rim light: bright at top-left (225°) and bottom-right (45°), fading between.
    static let rimGradient = AngularGradient(
        gradient: Gradient(stops: [
            .init(color: Color.white.opacity(0.10), location: 0.00),   // right
            .init(color: Color.white.opacity(0.55), location: 0.125),  // bottom-right
            .init(color: Color.white.opacity(0.08), location: 0.375),  // bottom-left
            .init(color: Color.white.opacity(0.95), location: 0.625),  // top-left
            .init(color: Color.white.opacity(0.12), location: 0.875),  // top-right
            .init(color: Color.white.opacity(0.10), location: 1.00)
        ]),
        center: .center, angle: .degrees(0))

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Clarity 0 = frosted, 1 = almost perfectly clear.
        let blurOpacity = 1.0 - prefs.glassClarity * 0.65
        return ZStack {
            VisualEffect(material: .popover)
                .opacity(blurOpacity)

            // A whisper of white so clear glass still reads as a surface
            Color.white.opacity(0.04 + 0.06 * prefs.glassClarity)

            // Colour tint (subtle, like iOS tinted glass)
            LinearGradient(gradient: Gradient(colors: prefs.tintColors),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(prefs.glassStrength * 0.35)

            // Curved top sheen
            LinearGradient(gradient: Gradient(stops: [
                .init(color: Color.white.opacity(0.22), location: 0.0),
                .init(color: Color.white.opacity(0.05), location: 0.35),
                .init(color: Color.clear, location: 0.6)
            ]), startPoint: .top, endPoint: .bottom)

            if glow.count >= 2 {
                LinearGradient(gradient: Gradient(colors: glow), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(0.45)
            }

            if bordered {
                // Faint dark inner edge: the "thickness" of the glass
                shape.strokeBorder(Color.black.opacity(0.10), lineWidth: 5)
                    .blur(radius: 4)
                // Soft inner glow along the rim (light bending through the edge)
                shape.strokeBorder(GlassBackground.rimGradient, lineWidth: 4)
                    .blur(radius: 3)
                    .opacity(0.6)
            }

            if draggable { WindowDragArea() }
        }
        .clipShape(shape)
        .overlay(
            Group {
                if bordered {
                    // Crisp specular rim
                    shape.strokeBorder(GlassBackground.rimGradient, lineWidth: 1)
                }
            }
        )
    }
}

extension View {
    /// Wraps a view in a floating Liquid Glass card with a soft shadow.
    func liquidGlass(radius: CGFloat, draggable: Bool = false, shadow: CGFloat = 12, glow: [Color] = []) -> some View {
        self
            .background(GlassBackground(radius: radius, draggable: draggable, glow: glow))
            .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)               // contact shadow
            .shadow(color: Color.black.opacity(0.18), radius: shadow * 1.4, x: 0, y: shadow * 0.6) // ambient
    }
}

/// Small "pressable glass" bounce, like iOS buttons that squish when touched.
struct GlassPress: ViewModifier {
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering ? 1.03 : 1.0)
            .animation(.spring(response: 0.35, dampingFraction: 0.55), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// An invisible area that lets you drag the window it is in.
final class DragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        WidgetGrid.shared.dragBegan(window)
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
        // No .fullScreenAuxiliary: GlassMac stays out of full-screen apps so their own top edge (and the green button) still works.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

extension NSWindow.Level {
    /// Just above the desktop icons, below every normal window.
    static let desktopWidget = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
}

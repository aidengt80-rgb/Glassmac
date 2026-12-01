import SwiftUI
import AppKit

/// First-launch welcome: one button turns the whole Mac glass.
struct WelcomeView: View {
    @ObservedObject var prefs = Prefs.shared
    var onClose: () -> Void
    var onOpenSettings: () -> Void

    @State private var done = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            VisualEffect(material: .hudWindow)
            LinearGradient(gradient: Gradient(colors: [prefs.tintColors[0].opacity(0.35), prefs.tintColors[1].opacity(0.25), Color.clear]),
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            VStack(spacing: 18) {
                Image(systemName: done ? "checkmark.seal.fill" : "sparkles")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundColor(.white)
                    .shadow(color: prefs.tintAccent.opacity(0.8), radius: 18)
                    .scaleEffect(appeared ? 1 : 0.6)

                Text(done ? "You're all glass ✨" : "Welcome to GlassMac 2")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text(done
                     ? "Push the mouse to the bottom edge for your dock, and the top edge for Apple's menus. Press ⌥⌘G any time to hide or show everything."
                     : "Give your Mac a Liquid Glass top bar, dock and widgets. One click sets it all up, and you can undo it any time from the ✨ menu.")
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .opacity(0.85)
                    .frame(maxWidth: 380)
                    .fixedSize(horizontal: false, vertical: true)

                if !done {
                    VStack(alignment: .leading, spacing: 10) {
                        FeatureRow(symbol: "menubar.rectangle", title: "Glass top bar", detail: "Replaces Apple's menu bar. Menus still appear at the top edge.")
                        FeatureRow(symbol: "dock.rectangle", title: "Glass dock", detail: "Hides Apple's Dock and slides in from the bottom.")
                        FeatureRow(symbol: "square.grid.2x2", title: "Desktop widgets", detail: "Clock, calendar, greeting and more. Drag them anywhere.")
                    }
                    .padding(16)
                    .liquidGlass(radius: 20, shadow: 6)
                }

                HStack(spacing: 12) {
                    if done {
                        Button("Choose a theme…") { onOpenSettings(); onClose() }
                            .buttonStyle(GlassButtonStyle(prominent: false))
                        Button("Done") { onClose() }
                            .buttonStyle(GlassButtonStyle(prominent: true))
                    } else {
                        Button("I'll set it up myself") { onOpenSettings(); onClose() }
                            .buttonStyle(GlassButtonStyle(prominent: false))
                        Button("✨ Make it all glass") { makeItAllGlass() }
                            .buttonStyle(GlassButtonStyle(prominent: true))
                    }
                }
                .padding(.top, 4)
            }
            .padding(32)
            .foregroundColor(.white)
            .opacity(appeared ? 1 : 0)
        }
        .frame(width: 520, height: 560)
        .colorScheme(.dark)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true }
        }
    }

    private func makeItAllGlass() {
        prefs.showTopBar = true
        prefs.topBarStyle = "full"
        prefs.autoHideTopBar = false        // it now lives where Apple's menu bar was
        prefs.showDock = true
        prefs.autoHideDock = true
        MacTweaks.hideRealDock()
        MacTweaks.setMenuBarAutoHide(true)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { done = true }
    }
}

struct FeatureRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).opacity(0.75)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 360, alignment: .leading)
    }
}

/// Pill-shaped glass buttons, like iOS 26.
struct GlassButtonStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                ZStack {
                    if prominent {
                        Capsule().fill(Prefs.shared.glassTint == .clear ? Color.accentColor : Prefs.shared.tintAccent)
                    } else {
                        Capsule().fill(Color.white.opacity(0.12))
                    }
                    Capsule().strokeBorder(GlassBackground.rimGradient, lineWidth: 1)
                }
            )
            .foregroundColor(.white)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Makes a see-through, title-less window for SwiftUI content (used by Welcome and Settings).
enum GlassWindow {
    static func make<Content: View>(size: NSSize, title: String, content: Content) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isOpaque = false
        w.backgroundColor = .clear
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: content)
        w.setContentSize(size)
        w.center()
        return w
    }
}

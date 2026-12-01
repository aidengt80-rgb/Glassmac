import SwiftUI

/// The glass top bar. Two styles:
///  - "island": a floating glass pill under the menu bar (works straight away)
///  - "full":   a full-width glass bar in the menu bar's spot (turn on macOS
///              "Automatically hide and show the menu bar" so it can show through;
///              move the mouse to the top edge to get the real menus back)
struct TopBarView: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var stats = SystemStats.shared
    var openSettings: () -> Void
    var onClockTap: () -> Void = {}
    var onMediaTap: () -> Void = {}
    var onLayoutTap: () -> Void = {}
    var onWindowsTap: () -> Void = {}
    @ObservedObject var media = MediaController.shared
    @ObservedObject var weather = WeatherService.shared
    @ObservedObject var net = NetworkSpeed.shared
    @ObservedObject var awake = KeepAwake.shared

    static let islandHeight: CGFloat = 34
    static let fullHeight: CGFloat = 26
    static let shadowMargin: CGFloat = 12

    var isIsland: Bool { prefs.topBarStyle != "full" }

    var body: some View {
        Group {
            if isIsland {
                HStack(spacing: 14) {
                    leftItems
                    Spacer(minLength: 8)
                    rightItems
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: TopBarView.islandHeight)
                .liquidGlass(radius: TopBarView.islandHeight / 2, shadow: 8)
                .padding(TopBarView.shadowMargin)
            } else {
                HStack(spacing: 16) {
                    leftItems
                    Spacer()
                    rightItems
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GlassBackground(radius: 0, bordered: false))
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(.primary)
    }

    private var leftItems: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(prefs.glassTint == .clear ? .primary : prefs.tintAccent)
                .modifier(BarItem(action: openSettings))
                .help("GlassMac settings")

            Text(stats.frontAppName)
                .fontWeight(.bold)
                .lineLimit(1)

            if prefs.showWindowButtons {
                Image(systemName: "rectangle.split.2x1")
                    .modifier(BarItem(action: onLayoutTap))
                    .help("Arrange the front window")
                Image(systemName: "macwindow.on.rectangle")
                    .modifier(BarItem(action: onWindowsTap))
                    .help("All windows (⌃⌥W)")
            }
        }
    }

    private var rightItems: some View {
        HStack(spacing: 14) {
            if prefs.showTopBarMedia && media.hasTrack {
                TopBarMediaItem(onOpen: onMediaTap)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            if prefs.showTopBarWeather && weather.temperature != nil {
                HStack(spacing: 4) {
                    Image(systemName: weather.symbol).renderingMode(.original)
                    Text(weather.format(weather.temperature))
                }
                .help(weather.summary)
                .transition(.opacity)
            }
            if prefs.showNetSpeed {
                VStack(alignment: .trailing, spacing: -1) {
                    Text("↑ " + NetworkSpeed.format(net.up))
                    Text("↓ " + NetworkSpeed.format(net.down))
                }
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .frame(minWidth: 62, alignment: .trailing)
            }
            if prefs.showKeepAwake {
                Image(systemName: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .foregroundColor(awake.isOn ? .orange : .primary)
                    .modifier(BarItem(action: { KeepAwake.shared.toggle() }))
                    .help(awake.isOn ? "Keep Awake is on (click to turn off)" : "Keep your Mac awake")
            }
            if prefs.showCPU {
                HStack(spacing: 4) {
                    Image(systemName: "cpu")
                    Text("\(Int(stats.cpu * 100))%")
                        .frame(minWidth: 30, alignment: .leading)
                }
            }
            if prefs.showBattery, let pct = stats.batteryPercent {
                HStack(spacing: 4) {
                    Image(systemName: SystemStats.batterySymbol(percent: pct, charging: stats.charging))
                    Text("\(pct)%")
                }
            }
            // Click the date/time for a glass calendar.
            HStack(spacing: 8) {
                if prefs.showDate {
                    Text(stats.dateString())
                }
                Text(stats.timeString(use24Hour: prefs.use24Hour))
                    .fontWeight(.semibold)
            }
            .modifier(BarItem(action: onClockTap))
        }
        .lineLimit(1)
    }

    /// Width of the island so it fits its contents.
    static func islandWidth(prefs: Prefs) -> CGFloat {
        var w: CGFloat = 250        // sparkle + app name + padding
        if prefs.showCPU { w += 70 }
        if prefs.showTopBarWeather && WeatherService.shared.temperature != nil { w += 60 }
        if prefs.showNetSpeed { w += 76 }
        if prefs.showKeepAwake { w += 38 }
        if prefs.showWindowButtons { w += 70 }
        if prefs.showTopBarMedia && MediaController.shared.hasTrack { w += 230 }
        if prefs.showBattery && SystemStats.shared.batteryPercent != nil { w += 70 }
        if prefs.showDate { w += 95 }
        w += prefs.use24Hour ? 50 : 75
        return w + shadowMargin * 2
    }
}

/// A top-bar item that lights up with a small glass capsule on hover, and squishes when clicked.
struct BarItem: ViewModifier {
    var action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(Color.white.opacity(hovering ? 0.18 : 0))
                    .overlay(Capsule().strokeBorder(GlassBackground.rimGradient, lineWidth: 0.8).opacity(hovering ? 1 : 0))
            )
            .scaleEffect(pressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
            .animation(.spring(response: 0.2, dampingFraction: 0.5), value: pressed)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .onTapGesture {
                pressed = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { pressed = false }
                action()
            }
    }
}

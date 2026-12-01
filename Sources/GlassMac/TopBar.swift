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
    @ObservedObject var island = IslandCenter.shared

    static let islandHeight: CGFloat = 34
    static let fullHeight: CGFloat = 26
    static let shadowMargin: CGFloat = 12

    var isIsland: Bool { prefs.topBarStyle != "full" }

    var body: some View {
        Group {
            if isIsland && IslandView.moldsTopBar(prefs) {
                moldedBar
            } else if isIsland {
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

    /// Space left in the middle for the Dynamic Island (its width plus a little breathing room each side).
    static func islandGap(_ prefs: Prefs) -> CGFloat {
        IslandView.idleSize.width * IslandView.scale(prefs) + 20
    }

    /// Two glass wings that hug the Dynamic Island, like the iPhone status bar around the island.
    /// When the island opens wide, the wings melt away and come back after.
    private var moldedBar: some View {
        let open: Bool = island.current != nil
        let gap: CGFloat = TopBarView.islandGap(prefs)
        let h: CGFloat = TopBarView.islandHeight
        return HStack(spacing: 0) {
            HStack(spacing: 14) {
                leftItems
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: h)
            .liquidGlass(radius: h / 2, shadow: 8)
            .opacity(open ? 0 : 1)
            .offset(x: open ? -14 : 0)

            Color.clear.frame(width: gap, height: h)

            HStack(spacing: 14) {
                Spacer(minLength: 8)
                rightItems
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: h)
            .liquidGlass(radius: h / 2, shadow: 8)
            .opacity(open ? 0 : 1)
            .offset(x: open ? 14 : 0)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: open)
        .padding(TopBarView.shadowMargin)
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
                Image(systemName: awake.isOn ? "eye.fill" : "eye")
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
        var left: CGFloat = 170           // sparkle + app name + padding
        if prefs.showWindowButtons { left += 70 }
        var right: CGFloat = 40           // padding
        if prefs.showCPU { right += 70 }
        if prefs.showTopBarWeather && WeatherService.shared.temperature != nil { right += 60 }
        if prefs.showNetSpeed { right += 76 }
        if prefs.showKeepAwake { right += 38 }
        if prefs.showTopBarMedia && MediaController.shared.hasTrack { right += 230 }
        if prefs.showBattery && SystemStats.shared.batteryPercent != nil { right += 70 }
        if prefs.showDate { right += 95 }
        right += prefs.use24Hour ? 50 : 75
        if IslandView.moldsTopBar(prefs) {
            // Both wings the same width so the island sits exactly in the middle.
            let wing: CGFloat = max(left, right)
            return wing * 2 + islandGap(prefs) + shadowMargin * 2
        }
        return left + right + 40 + shadowMargin * 2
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

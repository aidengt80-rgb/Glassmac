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
            Button(action: openSettings) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(prefs.glassTint == .clear ? .primary : prefs.glassTint.accent)
            }
            .buttonStyle(PlainButtonStyle())
            .help("GlassMac settings")

            Text(stats.frontAppName)
                .fontWeight(.bold)
                .lineLimit(1)
        }
    }

    private var rightItems: some View {
        HStack(spacing: 14) {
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
            if prefs.showDate {
                Text(stats.dateString())
            }
            Text(stats.timeString(use24Hour: prefs.use24Hour))
                .fontWeight(.semibold)
        }
        .lineLimit(1)
    }

    /// Width of the island so it fits its contents.
    static func islandWidth(prefs: Prefs) -> CGFloat {
        var w: CGFloat = 230        // sparkle + app name + padding
        if prefs.showCPU { w += 70 }
        if prefs.showBattery && SystemStats.shared.batteryPercent != nil { w += 70 }
        if prefs.showDate { w += 95 }
        w += prefs.use24Hour ? 50 : 75
        return w + shadowMargin * 2
    }
}

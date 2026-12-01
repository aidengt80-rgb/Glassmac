import SwiftUI

enum AppInfo {
    /// Bump this (and Info.plist) with each release.
    static let fallbackVersion = "2.1"

    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? fallbackVersion
    }

    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "dev"
    }
}

/// The little glass tag that pops up when the mouse goes to the bottom-left corner.
struct VersionBadgeView: View {
    static let windowSize = CGSize(width: 200, height: 64)

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 10, weight: .semibold))
            Text("GlassMac")
                .font(.system(size: 11, weight: .semibold))
            Text("v\(AppInfo.version) (\(AppInfo.build))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .opacity(0.7)
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .liquidGlass(radius: 14, shadow: 6)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// A small glass message, e.g. "Updating GlassMac…".
struct ToastView: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(2)
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .liquidGlass(radius: 20, shadow: 8)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

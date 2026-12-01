import AppKit
import SwiftUI
import Combine
import CoreImage

/// Album wallpaper: sets your real desktop picture to a soft, colour-graded version of the album
/// cover that's playing, changing with each song. Your own wallpaper is saved first and put back
/// when you turn it off or quit GlassMac.
final class AlbumWallpaper {
    static let shared = AlbumWallpaper()

    private var watcher: AnyCancellable?
    private var enabled = false
    private var lastVersion = -1
    private let savedKey = "wallpaperBeforeAlbum"
    private let context = CIContext(options: nil)

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("GlassMac/Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func setEnabled(_ on: Bool) {
        if on == enabled { return }
        enabled = on
        if on {
            lastVersion = -1
            saveOriginal()
            AlbumTheme.shared.update()
            watcher = AlbumTheme.shared.$version.sink { [weak self] _ in
                // @Published sends before the change lands, so look on the next pass.
                DispatchQueue.main.async { self?.apply() }
            }
        } else {
            watcher = nil
            restore()
        }
    }

    /// Called at launch: if GlassMac quit without putting your wallpaper back, do it now.
    func restoreIfLeftOver() {
        if !Prefs.shared.albumWallpaper { restore() }
    }

    private func saveOriginal() {
        guard UserDefaults.standard.array(forKey: savedKey) == nil else { return }
        var paths: [String] = []
        for screen in NSScreen.screens {
            paths.append(NSWorkspace.shared.desktopImageURL(for: screen)?.path ?? "")
        }
        UserDefaults.standard.set(paths, forKey: savedKey)
    }

    func restore() {
        guard let paths = UserDefaults.standard.array(forKey: savedKey) as? [String] else { return }
        let screens = NSScreen.screens
        for (i, screen) in screens.enumerated() where i < paths.count && !paths[i].isEmpty {
            let url = URL(fileURLWithPath: paths[i])
            if FileManager.default.fileExists(atPath: url.path) {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
        }
        UserDefaults.standard.removeObject(forKey: savedKey)
        cleanUp(keeping: nil)
    }

    private func apply() {
        guard enabled else { return }
        let theme = AlbumTheme.shared
        guard theme.version != lastVersion else { return }
        guard let art = MediaController.shared.artwork,
              let cg = art.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        lastVersion = theme.version
        let screens = NSScreen.screens
        guard let main = screens.first else { return }
        let size: CGSize = main.frame.size
        let accent: NSColor = theme.nsColors.first ?? NSColor.orange
        let ctx = context
        let dir = folder
        DispatchQueue.global(qos: .utility).async {
            guard let image = AlbumWallpaper.render(cg, size: size, accent: accent, context: ctx) else { return }
            // A fresh file name each time, because macOS caches pictures by name.
            let url = dir.appendingPathComponent("album-\(Int(Date().timeIntervalSince1970 * 1000)).png")
            guard let data = image.representation(using: .png, properties: [:]), (try? data.write(to: url)) != nil else { return }
            DispatchQueue.main.async {
                guard self.enabled else { return }
                for screen in NSScreen.screens {
                    let opts: [NSWorkspace.DesktopImageOptionKey: Any] = [
                        .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                        .allowClipping: true
                    ]
                    try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: opts)
                }
                self.cleanUp(keeping: url)
            }
        }
    }

    /// Deletes old album wallpapers (keeps the one in use).
    private func cleanUp(keeping: URL?) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for f in files where f.lastPathComponent.hasPrefix("album-") && f.lastPathComponent != keeping?.lastPathComponent {
            try? fm.removeItem(at: f)
        }
    }

    /// The cover filling the screen, blurred into a soft wash, richer colour, a glow of the album's
    /// accent from below, a gentle vignette and a touch of grain so it doesn't band.
    static func render(_ cg: CGImage, size: CGSize, accent: NSColor, context: CIContext) -> NSBitmapImageRep? {
        // Render at half size: it's blurred anyway, and macOS scales it up smoothly.
        let w: Int = max(320, Int(size.width / 2))
        let h: Int = max(200, Int(size.height / 2))
        let target = CGRect(x: 0, y: 0, width: w, height: h)

        var img = CIImage(cgImage: cg)
        let fill: CGFloat = max(CGFloat(w) / img.extent.width, CGFloat(h) / img.extent.height) * 1.15
        img = img.transformed(by: CGAffineTransform(scaleX: fill, y: fill))
        let dx: CGFloat = (CGFloat(w) - img.extent.width) / 2 - img.extent.minX
        let dy: CGFloat = (CGFloat(h) - img.extent.height) / 2 - img.extent.minY
        img = img.transformed(by: CGAffineTransform(translationX: dx, y: dy)).clampedToExtent()

        if let blur = CIFilter(name: "CIGaussianBlur") {
            blur.setValue(img, forKey: kCIInputImageKey)
            blur.setValue(Double(w) / 22.0, forKey: kCIInputRadiusKey)
            if let o = blur.outputImage { img = o }
        }
        if let cc = CIFilter(name: "CIColorControls") {
            cc.setValue(img, forKey: kCIInputImageKey)
            cc.setValue(1.35, forKey: kCIInputSaturationKey)
            cc.setValue(-0.06, forKey: kCIInputBrightnessKey)
            cc.setValue(1.05, forKey: kCIInputContrastKey)
            if let o = cc.outputImage { img = o }
        }
        guard let base = context.createCGImage(img, from: target) else { return nil }

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let g = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let c: CGContext = g.cgContext
        c.draw(base, in: target)

        let space = CGColorSpaceCreateDeviceRGB()
        let glowColor: CGColor = (accent.usingColorSpace(.deviceRGB) ?? accent).withAlphaComponent(0.35).cgColor
        let clear: CGColor = (accent.usingColorSpace(.deviceRGB) ?? accent).withAlphaComponent(0).cgColor
        if let glow = CGGradient(colorsSpace: space, colors: [glowColor, clear] as CFArray, locations: [0, 1]) {
            c.drawRadialGradient(glow, startCenter: CGPoint(x: CGFloat(w) * 0.5, y: 0), startRadius: 0,
                                 endCenter: CGPoint(x: CGFloat(w) * 0.5, y: 0), endRadius: CGFloat(w) * 0.6, options: [])
        }
        let dark0: CGColor = NSColor.black.withAlphaComponent(0).cgColor
        let dark1: CGColor = NSColor.black.withAlphaComponent(0.5).cgColor
        if let vignette = CGGradient(colorsSpace: space, colors: [dark0, dark1] as CFArray, locations: [0.45, 1]) {
            let centre = CGPoint(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
            c.drawRadialGradient(vignette, startCenter: centre, startRadius: 0, endCenter: centre,
                                 endRadius: hypot(CGFloat(w), CGFloat(h)) / 2, options: [.drawsAfterEndLocation])
        }
        // Fine grain.
        var seed: UInt32 = 12345
        for _ in 0..<(w * h / 40) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let x: Int = Int(seed % UInt32(w))
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let y: Int = Int(seed % UInt32(h))
            let light: Bool = seed & 0x100 != 0
            c.setFillColor(light ? NSColor.white.withAlphaComponent(0.05).cgColor : NSColor.black.withAlphaComponent(0.06).cgColor)
            c.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
        c.flush()
        return rep
    }
}

import AppKit
import SwiftUI
import Combine
import CoreImage

/// Album wallpaper: sets your real desktop picture to a soft, colour-graded version of the album
/// cover that's playing, changing with each song. Your own wallpaper is saved first and put back
/// when you turn it off or quit GlassMac.
final class AlbumWallpaper {
    static let shared = AlbumWallpaper()

    private var watchers = Set<AnyCancellable>()
    private var enabled = false
    private var lastKey = ""
    private var lastMoodRender = Date.distantPast
    private var lastMoodName = ""
    private let savedKey = "wallpaperBeforeAlbum"
    private let context = CIContext(options: nil)

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("GlassMac/Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// On when Album wallpaper or the mood wallpaper is switched on.
    static var wanted: Bool {
        let p = Prefs.shared
        return p.albumWallpaper || (p.moodEnabled && p.moodWallpaper)
    }

    /// Turns the wallpaper on or off to match the settings.
    func sync() { setEnabled(AlbumWallpaper.wanted) }

    func setEnabled(_ on: Bool) {
        if on == enabled {
            if on { apply() }   // the mix of options changed: pick the right picture
            return
        }
        enabled = on
        if on {
            lastKey = ""
            lastMoodName = ""
            saveOriginal()
            AlbumTheme.shared.update()
            let kick: () -> Void = { [weak self] in
                // @Published sends before the change lands, so look on the next pass.
                DispatchQueue.main.async { self?.apply() }
            }
            AlbumTheme.shared.$version.sink { _ in kick() }.store(in: &watchers)
            MoodEngine.shared.$version.sink { _ in kick() }.store(in: &watchers)
            MediaController.shared.$isPlaying.removeDuplicates().sink { _ in kick() }.store(in: &watchers)
        } else {
            watchers.removeAll()
            restore()
        }
    }

    /// Called at launch: if GlassMac quit without putting your wallpaper back, do it now.
    func restoreIfLeftOver() {
        if !AlbumWallpaper.wanted { restore() }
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
        let prefs = Prefs.shared
        let media = MediaController.shared
        let theme = AlbumTheme.shared
        guard let main = NSScreen.screens.first else { return }
        let size: CGSize = main.frame.size
        let art: NSImage? = media.hasTrack ? media.artwork : nil
        let moodOn: Bool = prefs.moodEnabled && prefs.moodWallpaper
        // The album wins while music plays (or always, if the mood wallpaper is off).
        if prefs.albumWallpaper, let a = art, (media.isPlaying || !moodOn),
           let cg = a.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let key: String = "album-\(theme.version)"
            guard key != lastKey else { return }
            lastKey = key
            let accent: NSColor = theme.nsColors.first ?? NSColor.orange
            let ctx = context
            write { AlbumWallpaper.render(cg, size: size, accent: accent, context: ctx) }
            return
        }
        guard moodOn else { return }
        // The sky shifts a little every minute: only paint a new picture when the mood's name
        // changes, or every 15 minutes.
        let mood = MoodEngine.shared
        let fresh: Bool = mood.name != lastMoodName || Date().timeIntervalSince(lastMoodRender) > 15 * 60
        guard fresh || lastKey.hasPrefix("album") || lastKey.isEmpty else { return }
        lastKey = "mood"
        lastMoodName = mood.name
        lastMoodRender = Date()
        let palette: MoodPalette = mood.palette
        write { AlbumWallpaper.renderMood(palette, size: size) }
    }

    /// Paints the picture in the background, saves it and sets it on every screen.
    private func write(_ paint: @escaping () -> NSBitmapImageRep?) {
        let dir = folder
        DispatchQueue.global(qos: .utility).async {
            guard let image = paint() else { return }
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

    /// The mood as a wallpaper: soft overlapping glows of its colours, like light through frosted
    /// glass, with a vignette and a little grain.
    static func renderMood(_ p: MoodPalette, size: CGSize) -> NSBitmapImageRep? {
        let w: Int = max(320, Int(size.width / 2))
        let h: Int = max(200, Int(size.height / 2))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let g = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let c: CGContext = g.cgContext
        let fw: CGFloat = CGFloat(w)
        let fh: CGFloat = CGFloat(h)
        c.setFillColor(p.deep.ns.cgColor)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let space = CGColorSpaceCreateDeviceRGB()
        func glow(_ col: MoodRGB, _ alpha: CGFloat, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            let a: CGColor = col.ns.withAlphaComponent(alpha).cgColor
            let b: CGColor = col.ns.withAlphaComponent(0).cgColor
            guard let grad = CGGradient(colorsSpace: space, colors: [a, b] as CFArray, locations: [0, 1]) else { return }
            let centre = CGPoint(x: fw * x, y: fh * y)
            c.drawRadialGradient(grad, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: fw * r, options: [])
        }
        glow(p.mid, 0.95, 0.25, 0.75, 0.75)
        glow(p.accent, 0.75, 0.78, 0.30, 0.55)
        glow(p.mid.mix(p.accent, 0.5), 0.6, 0.55, 0.85, 0.45)
        glow(p.light, 0.35, 0.92, 0.95, 0.35)
        glow(p.accent, 0.35, 0.10, 0.10, 0.40)
        let dark0: CGColor = NSColor.black.withAlphaComponent(0).cgColor
        let dark1: CGColor = NSColor.black.withAlphaComponent(0.45).cgColor
        if let vignette = CGGradient(colorsSpace: space, colors: [dark0, dark1] as CFArray, locations: [0.5, 1]) {
            let centre = CGPoint(x: fw / 2, y: fh / 2)
            c.drawRadialGradient(vignette, startCenter: centre, startRadius: 0, endCenter: centre,
                                 endRadius: hypot(fw, fh) / 2, options: [.drawsAfterEndLocation])
        }
        grain(c, w, h)
        c.flush()
        return rep
    }

    /// Fine grain so big soft gradients don't show steps.
    static func grain(_ c: CGContext, _ w: Int, _ h: Int) {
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

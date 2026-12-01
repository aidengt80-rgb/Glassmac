import AppKit
import SwiftUI

/// High-detail textures for Vinyl Mode, painted pixel by pixel once (in the background) and reused.
/// Figured walnut, a grooved record with track gaps and dust, and felt for the slipmat.
final class VinylTextures: ObservableObject {
    static let shared = VinylTextures()

    @Published var wood: NSImage?
    @Published var darkWood: NSImage?
    @Published var record: NSImage?
    @Published var felt: NSImage?
    private var started = false

    func prepare() {
        guard !started else { return }
        started = true
        DispatchQueue.global(qos: .userInitiated).async {
            let w = VinylTextures.makeWood(width: 1600, height: 1200, seed: 7, dark: false)
            DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.6)) { self.wood = w } }
            let r = VinylTextures.makeRecord(size: 1400, seed: 3)
            DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.6)) { self.record = r } }
            let f = VinylTextures.makeFelt(size: 512, seed: 11)
            DispatchQueue.main.async { self.felt = f }
            let d = VinylTextures.makeWood(width: 1400, height: 900, seed: 21, dark: true)
            DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.8)) { self.darkWood = d } }
        }
    }

    // MARK: Noise

    /// Fast integer hash to 0...1.
    @inline(__always) static func hash(_ x: Int, _ y: Int, _ seed: Int) -> Double {
        var h: UInt32 = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 1_442_695_041)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h = h ^ (h >> 16)
        return Double(h & 0xFFFFFF) / Double(0xFFFFFF)
    }

    /// Smooth value noise.
    static func noise(_ x: Double, _ y: Double, _ seed: Int) -> Double {
        let xi: Int = Int(floor(x))
        let yi: Int = Int(floor(y))
        let xf: Double = x - Double(xi)
        let yf: Double = y - Double(yi)
        let u: Double = xf * xf * (3 - 2 * xf)
        let v: Double = yf * yf * (3 - 2 * yf)
        let a: Double = hash(xi, yi, seed)
        let b: Double = hash(xi + 1, yi, seed)
        let c: Double = hash(xi, yi + 1, seed)
        let d: Double = hash(xi + 1, yi + 1, seed)
        let top: Double = a + (b - a) * u
        let bottom: Double = c + (d - c) * u
        return top + (bottom - top) * v
    }

    /// Layered noise (fractal Brownian motion).
    static func fbm(_ x: Double, _ y: Double, _ seed: Int, octaves: Int) -> Double {
        var total: Double = 0
        var amp: Double = 0.5
        var fx: Double = x
        var fy: Double = y
        var norm: Double = 0
        for o in 0..<octaves {
            total += noise(fx, fy, seed + o * 31) * amp
            norm += amp
            amp *= 0.5
            fx *= 2.03
            fy *= 2.03
        }
        return total / norm
    }

    static func image(width: Int, height: Int, alpha: Bool, fill: (Int, Int, UnsafeMutablePointer<UInt8>) -> Void) -> NSImage? {
        let spp: Int = alpha ? 4 : 3
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: spp, hasAlpha: alpha, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: width * spp, bitsPerPixel: 8 * spp),
              let data = rep.bitmapData else { return nil }
        for y in 0..<height {
            for x in 0..<width {
                fill(x, y, data + (y * width + x) * spp)
            }
        }
        let img = NSImage(size: NSSize(width: width, height: height))
        img.addRepresentation(rep)
        return img
    }

    @inline(__always) static func byte(_ v: Double) -> UInt8 {
        UInt8(max(0, min(255, v * 255)))
    }

    // MARK: Walnut

    /// Figured walnut: long grain, wavy growth rings, fine fibres, pores and the odd darker streak.
    static func makeWood(width: Int, height: Int, seed: Int, dark: Bool) -> NSImage? {
        let w: Double = Double(width)
        let h: Double = Double(height)
        // Dark heartwood → warm brown → honey highlights.
        let c0: (Double, Double, Double) = dark ? (0.07, 0.04, 0.025) : (0.17, 0.09, 0.045)
        let c1: (Double, Double, Double) = dark ? (0.15, 0.085, 0.05) : (0.36, 0.20, 0.10)
        let c2: (Double, Double, Double) = dark ? (0.22, 0.13, 0.075) : (0.55, 0.35, 0.18)
        return image(width: width, height: height, alpha: false) { x, y, p in
            let u: Double = Double(x) / w * 4
            let v: Double = Double(y) / h * 3
            // Warp the coordinates so the rings flow and bend around "knots".
            let warp: Double = fbm(u * 0.6, v * 0.9, seed, octaves: 4) * 2.4
            let rings: Double = sin((v * 7.5 + warp * 2.2 + u * 0.15) * Double.pi * 2) * 0.5 + 0.5
            let figure: Double = pow(rings, 2.2)
            let grain: Double = fbm(u * 1.2, v * 38, seed + 5, octaves: 3)
            let fibre: Double = noise(u * 30, v * 420, seed + 9)
            let streak: Double = fbm(u * 0.3, v * 6, seed + 13, octaves: 2)
            var t: Double = 0.18 + figure * 0.48 + (grain - 0.5) * 0.45
            t += (fibre - 0.5) * 0.12
            if streak > 0.68 { t -= (streak - 0.68) * 1.4 }
            // Pores: tiny dark dashes along the grain.
            let pore: Double = hash(Int(u * 160), Int(v * 900), seed + 17)
            if pore > 0.985 { t -= 0.18 }
            t = max(0, min(1, t))
            var r: Double
            var g: Double
            var b: Double
            if t < 0.5 {
                let k: Double = t * 2
                r = c0.0 + (c1.0 - c0.0) * k
                g = c0.1 + (c1.1 - c0.1) * k
                b = c0.2 + (c1.2 - c0.2) * k
            } else {
                let k: Double = (t - 0.5) * 2
                r = c1.0 + (c2.0 - c1.0) * k
                g = c1.1 + (c2.1 - c1.1) * k
                b = c1.2 + (c2.2 - c1.2) * k
            }
            // A slight sheen across the figure, like an oiled finish.
            let sheen: Double = pow(rings, 8) * 0.06
            r += sheen
            g += sheen * 0.8
            b += sheen * 0.5
            p[0] = byte(r)
            p[1] = byte(g)
            p[2] = byte(b)
        }
    }

    // MARK: Record

    /// A record seen from above: hundreds of fine grooves, smooth gaps between tracks, a glossy lead-in,
    /// a bevelled edge, and a little dust. The middle is left clear for the label.
    static func makeRecord(size: Int, seed: Int) -> NSImage? {
        let half: Double = Double(size) / 2
        let gaps: [Double] = [0.52, 0.61, 0.70, 0.79, 0.88]
        // Dust specks, worked out once as a set of pixels.
        var dust = Set<Int>()
        for i in 0..<90 {
            let a: Double = hash(i, 1, seed) * Double.pi * 2
            let d: Double = 0.4 + hash(i, 2, seed) * 0.57
            let s: Double = 0.6 + hash(i, 3, seed) * 1.8
            let cx: Double = half + cos(a) * d * half
            let cy: Double = half + sin(a) * d * half
            let reach: Int = Int(ceil(s))
            for oy in -reach...reach {
                for ox in -reach...reach where Double(ox * ox + oy * oy) < s * s {
                    let px: Int = Int(cx) + ox
                    let py: Int = Int(cy) + oy
                    if px >= 0 && py >= 0 && px < size && py < size { dust.insert(py * size + px) }
                }
            }
        }
        return image(width: size, height: size, alpha: true) { x, y, p in
            let dx: Double = Double(x) + 0.5 - half
            let dy: Double = Double(y) + 0.5 - half
            let r: Double = sqrt(dx * dx + dy * dy) / half
            if r > 1 || r < 0.34 {
                p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 0
                return
            }
            var level: Double = 0.045
            // Grooves (with a tiny wobble so they don't look machine-perfect).
            let wobble: Double = noise(dx / half * 6, dy / half * 6, seed) * 0.002
            let groove: Double = sin((r + wobble) * Double.pi * 2 * 330) * 0.5 + 0.5
            level += groove * 0.022
            level += (noise(Double(x) * 0.7, Double(y) * 0.7, seed + 3) - 0.5) * 0.012
            // Smooth, shinier gaps between songs.
            for g in gaps where abs(r - g) < 0.006 {
                level = 0.07 + (0.006 - abs(r - g)) * 6
            }
            // Smooth run-out near the label and lead-in near the edge.
            if r < 0.40 { level = 0.05 + (0.40 - r) * 0.3 }
            if r > 0.965 { level = 0.06 }
            // Bevelled outer edge.
            if r > 0.99 { level = 0.12 - (r - 0.99) * 6 }
            var alpha: Double = 1
            if r > 0.997 { alpha = max(0, (1 - r) / 0.003) }
            // Dust specks.
            if dust.contains(y * size + x) { level = 0.55 }
            p[0] = byte(level)
            p[1] = byte(level)
            p[2] = byte(level * 1.04)
            p[3] = byte(alpha)
        }
    }

    // MARK: Felt

    static func makeFelt(size: Int, seed: Int) -> NSImage? {
        return image(width: size, height: size, alpha: false) { x, y, p in
            let n: Double = fbm(Double(x) * 0.08, Double(y) * 0.08, seed, octaves: 3)
            let fuzz: Double = hash(x, y, seed + 2)
            let v: Double = 0.10 + (n - 0.5) * 0.05 + (fuzz - 0.5) * 0.05
            p[0] = byte(v)
            p[1] = byte(v * 0.98)
            p[2] = byte(v * 1.02)
        }
    }
}

import Foundation
import Metal
import simd

/// Where to fly into a glyph (deep-matrix's js/glyphDepth.js).
///
/// For each of the rain's glyphs, the points of its strokes furthest from their
/// edges — and from its cell's, which are edges too, the cell next door being
/// another glyph. Worked out once, when the rain is made, from the atlas the
/// rain draws with, sampled the way `getSymbol` samples it, so the points are
/// where the screen shows the strokes.
///
/// Points are in the glyph's cell, 0–1 across and **down**, as the state
/// textures and the rain's `uv` count (row 0 at the top).
struct GlyphShape {
    /// How far the deepest point is from the nearest edge, in cells.
    let depth: Double
    /// The places at least `GlyphDepth.deep` times as deep as the deepest.
    let points: [SIMD2<Double>]

    /// The point nearest a point of the cell.
    func nearestPoint(to p: SIMD2<Double>) -> SIMD2<Double> {
        var best = points[0]
        var bestD = Double.infinity
        for q in points {
            let d = simd_distance(q, p)
            if d < bestD { bestD = d; best = q }
        }
        return best
    }
}

enum GlyphDepth {
    static let deep = 0.85
    /// No more points than this kept a glyph, evenly taken from them all.
    static let keep = 48
    /// Samples a side of a glyph's cell.
    static let tile = 32

    /// The squared distance of each sample to the nearest of the zero ones,
    /// along a line (Felzenszwalb and Huttenlocher's lower envelope).
    private static func line(_ f: [Double], _ n: Int, _ d: inout [Double],
                             _ v: inout [Int], _ z: inout [Double]) {
        var k = 0
        v[0] = 0
        z[0] = -.infinity
        z[1] = .infinity
        if n > 1 {
            for q in 1..<n {
                var s: Double
                while true {
                    let r = v[k]
                    s = (f[q] + Double(q * q) - (f[r] + Double(r * r))) / Double(2 * q - 2 * r)
                    if s > z[k] || k == 0 { break }
                    k -= 1
                }
                if s <= z[k] { s = z[k] }
                k += 1
                v[k] = q
                z[k] = s
                z[k + 1] = .infinity
            }
        }
        k = 0
        for q in 0..<n {
            while z[k + 1] < Double(q) { k += 1 }
            let r = v[k]
            d[q] = Double((q - r) * (q - r)) + f[r]
        }
    }

    /// How deep each sample of a tile's strokes is: its distance, in samples,
    /// to the nearest sample outside them, the tile ringed by outside.
    static func depths(_ inside: [Bool], size: Int) -> [Double] {
        let n = size + 2
        let big = 1e12
        var grid = [Double](repeating: 0, count: n * n)
        for y in 0..<n {
            for x in 0..<n {
                let ix = x - 1, iy = y - 1
                let isIn = ix >= 0 && iy >= 0 && ix < size && iy < size && inside[iy * size + ix]
                grid[y * n + x] = isIn ? big : 0
            }
        }
        var f = [Double](repeating: 0, count: n)
        var d = [Double](repeating: 0, count: n)
        var v = [Int](repeating: 0, count: n)
        var z = [Double](repeating: 0, count: n + 1)
        for x in 0..<n {
            for y in 0..<n { f[y] = grid[y * n + x] }
            line(f, n, &d, &v, &z)
            for y in 0..<n { grid[y * n + x] = d[y] }
        }
        for y in 0..<n {
            for x in 0..<n { f[x] = grid[y * n + x] }
            line(f, n, &d, &v, &z)
            for x in 0..<n { grid[y * n + x] = d[x] }
        }
        var out = [Double](repeating: 0, count: size * size)
        for y in 0..<size {
            for x in 0..<size { out[y * size + x] = grid[(y + 1) * n + x + 1].squareRoot() }
        }
        return out
    }

    /// One tile's entry, from its strokes; nil for one with none (a space).
    static func shape(_ inside: [Bool], size: Int) -> GlyphShape? {
        let deepest = depths(inside, size: size)
        let most = deepest.max() ?? 0
        guard most > 0 else { return nil }
        var found: [SIMD2<Double>] = []
        for (i, value) in deepest.enumerated() where value >= deep * most {
            found.append(SIMD2((Double(i % size) + 0.5) / Double(size),
                               (Double(i / size) + 0.5) / Double(size)))
        }
        let points = found.count <= keep
            ? found
            : (0..<keep).map { found[$0 * found.count / keep] }
        // (A sample's centre is half a sample in from where its strokes' edge
        // is reckoned to be.)
        return GlyphShape(depth: max(0.5, most - 0.5) / Double(size), points: points)
    }

    /// Every glyph's entry, read off the atlas as `getSymbol` reads it: the
    /// cell's point turned by the glyph transform and cropped, then looked up
    /// in its atlas cell, and in the strokes where the field's median is over
    /// a half. A texture the processor cannot read gives no table, and the
    /// dive then has nothing to aim at.
    static func table(atlas: MTLTexture, grid: SIMD2<Float>, count: Int,
                      transform: simd_float2x2, crop: Float) -> [GlyphShape?]? {
        guard atlas.storageMode == .shared,
              atlas.pixelFormat == .rgba8Unorm || atlas.pixelFormat == .rgba8Unorm_srgb
        else { return nil }
        let width = atlas.width, height = atlas.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            atlas.getBytes(raw.baseAddress!, bytesPerRow: width * 4,
                           from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let across = max(1, Int(grid.x))
        let crop = max(0.01, min(1, crop))
        var out: [GlyphShape?] = []
        var inside = [Bool](repeating: false, count: tile * tile)
        for index in 0..<count {
            let cell = SIMD2(Float(index % across), Float(index / across))
            for y in 0..<tile {
                for x in 0..<tile {
                    var uv = SIMD2((Float(x) + 0.5) / Float(tile), (Float(y) + 0.5) / Float(tile))
                    uv = transform * (uv - 0.5) * crop + 0.5
                    guard uv.x >= 0, uv.x <= 1, uv.y >= 0, uv.y <= 1 else {
                        inside[y * tile + x] = false
                        continue
                    }
                    let atlasUV = (uv + cell) / grid
                    let px = min(width - 1, max(0, Int(atlasUV.x * Float(width))))
                    let py = min(height - 1, max(0, Int(atlasUV.y * Float(height))))
                    let i = (py * width + px) * 4
                    let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                    let median = max(min(r, g), min(max(r, g), b))
                    inside[y * tile + x] = median > 127
                }
            }
            out.append(shape(inside, size: tile))
        }
        return out
    }
}

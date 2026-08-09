import CoreGraphics
import Foundation
import ImageIO
import Metal

/// Loads PNGs out of the bundle into Metal textures.
///
/// Two things matter here and are easy to get wrong:
///
/// **Colour space.** MSDF atlases are *distance data*, not pictures. Their RGB
/// channels encode signed distances to glyph edges. Loading them as sRGB would
/// apply gamma and corrupt the distances, so everything uses `.rgba8Unorm`.
///
/// **Orientation.** The original uploads images with WebGL's `flipY: true`,
/// which puts the PNG's first row at the *top* in texture space. Metal's
/// texture origin is already top-left, so loading rows in natural order gives
/// the same result — no flip needed. The consequence is that the row-flip in
/// the original's `getSymbolUV` must be dropped; see Rain.metal.
enum TextureLoader {

    enum LoadError: Error, CustomStringConvertible {
        case notFound(String)
        case undecodable(String)
        case allocationFailed(String)

        var description: String {
            switch self {
            case .notFound(let name): return "texture not found: \(name)"
            case .undecodable(let name): return "could not decode image: \(name)"
            case .allocationFailed(let name): return "could not allocate texture: \(name)"
            }
        }
    }

    /// Looks in the bundle's Resources/<subdirectory>, falling back to
    /// GLYPH_RESOURCES for the preview harness.
    static func url(named name: String, subdirectory: String) -> URL? {
        if let root = ProcessInfo.processInfo.environment["GLYPH_RESOURCES"] {
            let candidate = URL(fileURLWithPath: root)
                .appendingPathComponent(subdirectory)
                .appendingPathComponent(name)
                .appendingPathExtension("png")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return ResourceLocator.bundle.url(
            forResource: name, withExtension: "png", subdirectory: subdirectory)
    }

    /// Decoded atlases, keyed by path.
    ///
    /// With a live preview in the settings panel, dragging a slider rebuilds
    /// the renderer on every frame. Re-decoding a PNG each time would make
    /// that visibly stutter, and the atlases never change once loaded.
    private static var cache: [String: MTLTexture] = [:]
    private static let cacheLock = NSLock()

    /// `replacing` drops every other entry whose key starts with that prefix
    /// once the new one is made. Used where the same path can hold different
    /// pictures over time, so the cache holds one texture per picture rather
    /// than one per picture ever chosen.
    private static func cached(_ key: String,
                               replacing prefix: String? = nil,
                               _ make: () throws -> MTLTexture) rethrows -> MTLTexture {
        cacheLock.lock()
        if let hit = cache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let texture = try make()
        cacheLock.lock()
        if let prefix {
            for stale in cache.keys where stale != key && stale.hasPrefix(prefix) {
                cache.removeValue(forKey: stale)
            }
        }
        cache[key] = texture
        cacheLock.unlock()
        return texture
    }

    /// How many decoded pictures are held. For tests.
    static func cachedTextureCount(startingWith prefix: String) -> Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache.keys.filter { $0.hasPrefix(prefix) }.count
    }

    static func load(named name: String,
                     subdirectory: String,
                     device: MTLDevice,
                     mipmapped: Bool = false) throws -> MTLTexture {

        guard let url = url(named: name, subdirectory: subdirectory) else {
            throw LoadError.notFound("\(subdirectory)/\(name).png")
        }
        return try cached("\(subdirectory)/\(name)/\(mipmapped)") {
            try decode(url: url, name: name, device: device, mipmapped: mipmapped)
        }
    }

    private static func decode(url: URL, name: String,
                               device: MTLDevice, mipmapped: Bool) throws -> MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw LoadError.undecodable(name)
        }
        return try makeTexture(from: image, name: name, device: device, mipmapped: mipmapped)
    }

    private static func makeTexture(from image: CGImage,
                                    name: String,
                                    device: MTLDevice,
                                    mipmapped: Bool,
                                    srgb: Bool = false) throws -> MTLTexture {
        let width = image.width
        let height = image.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)

        // Draw into a known layout rather than trusting the PNG's own — this
        // normalises bit depth, channel order and any embedded profile.
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            throw LoadError.allocationFailed(name)
        }
        // No flip. A CGBitmapContext stores its rows top-down in memory even
        // though its drawing origin is bottom-left, so drawing the image
        // normally already puts the PNG's top row at pixels[] row 0 — which is
        // what Metal's top-left texture origin wants. Flipping here (an easy
        // mistake) inverts the atlas and renders every glyph upside down.
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            // Distance fields and surface textures are data, not pictures, and
            // must never be gamma-converted; only a real photograph asks for
            // sRGB. See the note at the top and on loadImage.
            pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm,
            width: width,
            height: height,
            mipmapped: mipmapped
        )
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared

        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw LoadError.allocationFailed(name)
        }
        pixels.withUnsafeBytes { raw in
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: bytesPerRow)
        }
        return texture
    }

    static func loadFont(_ name: String, device: MTLDevice) throws -> MTLTexture {
        try load(named: name, subdirectory: "fonts", device: device)
    }

    /// Loads an arbitrary image from an absolute path, for the `image` and
    /// `mirror` effects and the background picture. `~` is expanded so pasted
    /// paths behave as typed.
    ///
    /// `srgb` asks for an sRGB pixel format, which makes the hardware convert
    /// every read to linear light — including the reads inside bilinear
    /// filtering. That is what the background picture wants, because it gets
    /// averaged: sRGB values are roughly the square root of light, and
    /// averaging them darkens the result. The other users sample the picture
    /// without ever mixing two texels together, so they take it as it comes
    /// and keep the original's look.
    static func loadImage(atPath path: String, device: MTLDevice,
                          srgb: Bool = false) throws -> MTLTexture {
        let expanded = NSString(string: path).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LoadError.notFound(expanded)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw LoadError.undecodable(expanded)
        }
        // Keyed by what the file *contains*, not only by where it is. A chosen
        // picture is copied next to the settings under the one name
        // `background.<kind>`, so choosing a second picture of the same kind
        // leaves the path exactly as it was. Keyed by path alone, that second
        // choice handed back the first picture's texture and the setting looked
        // stuck on the first picture ever chosen — which is precisely what it
        // did. Size and modification date make a different picture a different
        // key; the prefix then drops the picture that is no longer there, so
        // this cannot hoard a texture per picture ever chosen.
        let stamp = (try? FileManager.default.attributesOfItem(atPath: expanded)) ?? [:]
        let modified = (stamp[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let bytes = (stamp[.size] as? NSNumber)?.intValue ?? 0
        let family = "file:\(expanded)/\(srgb)/"
        return try cached("\(family)\(bytes)/\(modified)", replacing: family) {
            try makeTexture(from: image, name: expanded, device: device,
                            mipmapped: false, srgb: srgb)
        }
    }

    static func loadSurface(_ name: String, device: MTLDevice) throws -> MTLTexture {
        try load(named: name, subdirectory: "textures", device: device, mipmapped: true)
    }

    /// The tile the tube's static is made of. Grown by `make blue-noise`.
    ///
    /// Unmipmapped and never gamma-converted: it is a table of ranks, not a
    /// picture, and it is sampled at one texel per grain so there is no smaller
    /// level that would mean anything.
    static func loadNoiseTile(device: MTLDevice) throws -> MTLTexture {
        try load(named: "bluenoise64", subdirectory: "textures", device: device)
    }

    /// A 1x1 white texture, used wherever an optional texture is absent so the
    /// shader can sample unconditionally instead of branching.
    static func makePlaceholder(device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var white: [UInt8] = [255, 255, 255, 255]
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
                        withBytes: &white, bytesPerRow: 4)
        return texture
    }

    /// Builds a 1D texture from a list of colours, one texel each.
    /// Port of `make1DTexture` in utils.js.
    static func make1DTexture(_ colors: [MatrixColor], device: MTLDevice) -> MTLTexture? {
        guard !colors.isEmpty else { return nil }
        let width = colors.count
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: 1, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * 4)
        for (i, c) in colors.enumerated() {
            // The original does Math.floor(f * 0xff), not a rounding conversion.
            pixels[i * 4 + 0] = UInt8(max(0, min(255, floor(c.r * 255))))
            pixels[i * 4 + 1] = UInt8(max(0, min(255, floor(c.g * 255))))
            pixels[i * 4 + 2] = UInt8(max(0, min(255, floor(c.b * 255))))
            pixels[i * 4 + 3] = 255
        }
        pixels.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0,
                            withBytes: raw.baseAddress!, bytesPerRow: width * 4)
        }
        return texture
    }

    /// Builds the colour ramp that glyph brightness is mapped through.
    ///
    /// Port of `makePalette` in palettePass.js, including its size (2048) and
    /// its interpolation, which walks *array indices* rather than the `at`
    /// values. Stops are duplicated at both ends so the ramp holds its first
    /// and last colour beyond the outermost stops.
    static func makePaletteTexture(_ entries: [PaletteEntry],
                                   device: MTLDevice) -> MTLTexture? {
        let size = 2048
        guard !entries.isEmpty else { return nil }

        struct Stop {
            var color: MatrixColor
            var index: Int
        }

        var stops = entries
            .sorted { $0.at < $1.at }
            .map { entry in
                Stop(color: entry.color,
                     index: Int(floor(max(0, min(1, entry.at)) * Double(size - 1))))
            }
        stops.insert(Stop(color: stops[0].color, index: 0), at: 0)
        stops.append(Stop(color: stops[stops.count - 1].color, index: size - 1))

        var colors = [MatrixColor](repeating: .rgb(0, 0, 0), count: size)
        for (i, stop) in stops.enumerated() {
            colors[stop.index] = stop.color
            guard i + 1 < stops.count else { continue }
            let next = stops[i + 1]
            let span = next.index - stop.index
            guard span > 0 else { continue }
            for step in 0..<span {
                let ratio = Double(step) / Double(span)
                colors[stop.index + step] = MatrixColor(
                    r: stop.color.r * (1 - ratio) + next.color.r * ratio,
                    g: stop.color.g * (1 - ratio) + next.color.g * ratio,
                    b: stop.color.b * (1 - ratio) + next.color.b * ratio)
            }
        }

        return make1DTexture(colors, device: device)
    }

    /// A 1-D table mapping "n-th usable glyph" to an atlas cell index.
    ///
    /// Values are stored as index/255 in an r8 texture, which is exact for the
    /// index range every bundled font uses (the largest is resurrections at
    /// 134). With blanks included this is just the identity, so the shader
    /// behaves exactly as the original does.
    static func makeGlyphIndexTexture(_ indices: [Int], device: MTLDevice) -> MTLTexture? {
        guard !indices.isEmpty, indices.allSatisfy({ $0 >= 0 && $0 <= 255 }) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: indices.count, height: 1, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var bytes = indices.map { UInt8($0) }
        texture.replace(region: MTLRegionMake2D(0, 0, indices.count, 1), mipmapLevel: 0,
                        withBytes: &bytes, bytesPerRow: indices.count)
        return texture
    }

    /// Stripe colours for the `stripes` / `pride` / `trans` effects.
    /// Port of the tables in stripePass.js — each colour is repeated so the
    /// bands come out even.
    static func stripeColors(for config: MatrixConfig) -> [MatrixColor] {
        if !config.stripeColors.isEmpty { return config.stripeColors }

        if config.effect == "pride" {
            let pride: [MatrixColor] = [
                .rgb(0.89, 0.01, 0.01), .rgb(1.0, 0.55, 0.0), .rgb(1.0, 0.93, 0.0),
                .rgb(0.0, 0.5, 0.15), .rgb(0.0, 0.3, 1.0), .rgb(0.46, 0.03, 0.53),
            ]
            return pride.flatMap { [$0, $0] }
        }

        let transPride: [MatrixColor] = [
            .rgb(0.36, 0.81, 0.98), .rgb(0.96, 0.66, 0.72), .rgb(1.0, 1.0, 1.0),
            .rgb(0.96, 0.66, 0.72), .rgb(0.36, 0.81, 0.98),
        ]
        return transPride.flatMap { [$0, $0, $0] }
    }
}

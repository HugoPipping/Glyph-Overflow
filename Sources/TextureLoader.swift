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
    /// MATRIX_RESOURCES for the preview harness.
    static func url(named name: String, subdirectory: String) -> URL? {
        if let root = ProcessInfo.processInfo.environment["MATRIX_RESOURCES"] {
            let candidate = URL(fileURLWithPath: root)
                .appendingPathComponent(subdirectory)
                .appendingPathComponent(name)
                .appendingPathExtension("png")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return ResourceLocator.bundle.url(
            forResource: name, withExtension: "png", subdirectory: subdirectory)
    }

    static func load(named name: String,
                     subdirectory: String,
                     device: MTLDevice,
                     mipmapped: Bool = false) throws -> MTLTexture {

        guard let url = url(named: name, subdirectory: subdirectory) else {
            throw LoadError.notFound("\(subdirectory)/\(name).png")
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw LoadError.undecodable(name)
        }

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
            pixelFormat: .rgba8Unorm,     // NOT sRGB — see note above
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

    static func loadSurface(_ name: String, device: MTLDevice) throws -> MTLTexture {
        try load(named: name, subdirectory: "textures", device: device, mipmapped: true)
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

    /// Builds the 1D colour ramp the palette pass samples.
    /// Port of `make1DTexture` plus the ramp construction in palettePass.js.
    static func makePaletteTexture(_ entries: [PaletteEntry],
                                   device: MTLDevice,
                                   width: Int = 512) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: 1, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        let sorted = entries.sorted { $0.at < $1.at }
        var pixels = [UInt8](repeating: 0, count: width * 4)

        for i in 0..<width {
            let t = Double(i) / Double(width - 1)
            let color = sample(sorted, at: t)
            pixels[i * 4 + 0] = UInt8(max(0, min(255, color.r * 255)))
            pixels[i * 4 + 1] = UInt8(max(0, min(255, color.g * 255)))
            pixels[i * 4 + 2] = UInt8(max(0, min(255, color.b * 255)))
            pixels[i * 4 + 3] = 255
        }
        pixels.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0,
                            withBytes: raw.baseAddress!, bytesPerRow: width * 4)
        }
        return texture
    }

    /// Linear interpolation between ramp stops, clamped at both ends.
    private static func sample(_ stops: [PaletteEntry], at t: Double) -> MatrixColor {
        guard let first = stops.first else { return .rgb(0, 0, 0) }
        if t <= first.at { return first.color }
        guard let last = stops.last else { return first.color }
        if t >= last.at { return last.color }

        for i in 0..<(stops.count - 1) {
            let a = stops[i], b = stops[i + 1]
            if t >= a.at && t <= b.at {
                let span = b.at - a.at
                let f = span <= 0 ? 0 : (t - a.at) / span
                return MatrixColor(
                    r: a.color.r + (b.color.r - a.color.r) * f,
                    g: a.color.g + (b.color.g - a.color.g) * f,
                    b: a.color.b + (b.color.b - a.color.b) * f)
            }
        }
        return last.color
    }
}

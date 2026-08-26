import Foundation

/// Finds bundled resources.
///
/// The same code runs in two very different places: inside the `.saver`
/// bundle, and inside the standalone preview app. In the preview there is no
/// bundle to read from, so `make preview` sets GLYPH_METALLIB and we use that.
enum ResourceLocator {

    static var bundle: Bundle {
        Bundle(for: GlyphOverflowView.self)
    }

    /// Any bundled file, with the same fallback the atlases use: GLYPH_RESOURCES
    /// points at the source tree when this is running from the preview harness
    /// rather than from inside a bundle.
    static func url(forResource name: String, withExtension ext: String) -> URL? {
        if let root = ProcessInfo.processInfo.environment["GLYPH_RESOURCES"] {
            let url = URL(fileURLWithPath: root).appendingPathComponent("\(name).\(ext)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return bundle.url(forResource: name, withExtension: ext)
    }

    static func metallibURL() -> URL? {
        if let override = ProcessInfo.processInfo.environment["GLYPH_METALLIB"] {
            let url = URL(fileURLWithPath: override)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return bundle.url(forResource: "default", withExtension: "metallib")
    }
}

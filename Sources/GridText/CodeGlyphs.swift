import AppKit
import CoreGraphics
import Foundation

/// The clock's own alphabet, read on the processor rather than the card.
///
/// Shape style draws text *large* and asks, of each cell of the grid, whether
/// it falls inside a letterform. Until now the only way it could answer was
/// from a typeface's outlines, so a shape clock had to borrow a face from the
/// system even when the clock was otherwise set in the rain's own code.
///
/// It does not need outlines. The question is about coverage, and coverage is
/// what a distance field is for: sample it at the destination's own resolution
/// and the edge is exact at any size — which is the whole reason the atlas is a
/// field rather than a picture. Tracing it back into outlines to build a
/// typeface would go through three lossy steps to arrive somewhere worse.
struct CodeGlyphs {

    private let pixels: [UInt8]
    private let width: Int
    private let height: Int
    let columns: Int
    let rows: Int
    private let order: [Character: Int]

    /// Loaded once. Nil when the atlas is not where it should be, in which case
    /// the caller falls back to a typeface rather than drawing nothing.
    static let clock: CodeGlyphs? = CodeGlyphs(
        named: MatrixConfig.clockCodeFont,
        characters: MatrixConfig.clockCodeCharacters,
        columns: MatrixConfig.clockCodeGrid.columns,
        rows: MatrixConfig.clockCodeGrid.rows)

    init?(named name: String, characters: String, columns: Int, rows: Int) {
        guard let url = CodeGlyphs.url(named: name),
              let image = NSImage(contentsOf: url),
              let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }
        width = source.width
        height = source.height
        var bytes = [UInt8](repeating: 0, count: source.width * source.height * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let context = CGContext(
                data: raw.baseAddress, width: source.width, height: source.height,
                bitsPerComponent: 8, bytesPerRow: source.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0,
                                            width: source.width, height: source.height))
            return true
        }
        guard drawn else { return nil }
        pixels = bytes
        self.columns = columns
        self.rows = rows
        var map: [Character: Int] = [:]
        for (index, character) in characters.enumerated() { map[character] = index }
        order = map
    }

    /// The same search the texture loader does, kept here because the text
    /// module is built on its own and cannot see it.
    private static func url(named name: String) -> URL? {
        if let root = ProcessInfo.processInfo.environment["GLYPH_RESOURCES"] {
            let candidate = URL(fileURLWithPath: root)
                .appendingPathComponent("fonts")
                .appendingPathComponent(name)
                .appendingPathExtension("png")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return Bundle(for: BundleAnchor.self).url(
            forResource: name, withExtension: "png", subdirectory: "fonts")
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "fonts")
    }
    private final class BundleAnchor {}

    func has(_ character: Character) -> Bool { order[character] != nil }

    /// True when this point of the glyph is inside the letterform.
    ///
    /// `u` and `v` run 0…1 across the glyph's own cell, v downwards. Sampled
    /// bilinearly and then reduced by the median of the three channels, which
    /// is how the shader reads the same field — so a shape and a written cell
    /// draw the same shape.
    func isInside(_ character: Character, u: Double, v: Double) -> Bool {
        guard let index = order[character], u >= 0, u <= 1, v >= 0, v <= 1 else { return false }
        let cellWidth = Double(width) / Double(columns)
        let cellHeight = Double(height) / Double(rows)
        let x = (Double(index % columns) + u) * cellWidth - 0.5
        let y = (Double(index / columns) + v) * cellHeight - 0.5
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = x - Double(x0), fy = y - Double(y0)

        func median(_ px: Int, _ py: Int) -> Double {
            let cx = max(0, min(width - 1, px)), cy = max(0, min(height - 1, py))
            let offset = (cy * width + cx) * 4
            let r = Int(pixels[offset]), g = Int(pixels[offset + 1]), b = Int(pixels[offset + 2])
            return Double(max(min(r, g), min(max(r, g), b))) / 255
        }
        let top = median(x0, y0) * (1 - fx) + median(x0 + 1, y0) * fx
        let bottom = median(x0, y0 + 1) * (1 - fx) + median(x0 + 1, y0 + 1) * fx
        return top * (1 - fy) + bottom * fy > 0.5
    }
}

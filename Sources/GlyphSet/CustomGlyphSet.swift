import CoreGraphics
import Foundation

/// Glyph sets built from an installed font, cached on disk.
///
/// Generating an atlas takes a fraction of a second, which is nothing once but
/// far too much every time the settings panel rebuilds its live preview — that
/// happens on every frame while a slider is being dragged. So the result is
/// written next to the settings file, in the directory the app and the
/// sandboxed screensaver both reach, and reused until its inputs change.
enum CustomGlyphSet {

    /// The font name that turns this on. Not a real entry in the font table:
    /// `Fonts.all` holds the atlases that ship in the bundle, and this one is
    /// made on the spot.
    static let fontKey = "custom"

    /// Sensible starting set: capitals, digits, and a spread of marks.
    ///
    /// No lowercase. The rain is one glyph per cell at one size, and lowercase
    /// letters sit at half the height of the capitals beside them — in a column
    /// of falling code they read as gaps rather than as characters. Dropping
    /// them also buys room for the marks, which are what make a generated set
    /// look like code rather than like the alphabet falling over.
    ///
    /// The marks are deliberately ASCII. Anything rarer is a coin toss on
    /// whether a given family has a glyph for it, and a character the font
    /// cannot draw is quietly left out — a default that silently shrinks
    /// depending on the typeface is not a default.
    static let defaultCharacters =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        + ":;<>=+-*/\\|_?!#%&@$^~()[]{}.,\"'"

    /// Bumped whenever the generator's output changes, so that old cached
    /// atlases are regenerated instead of quietly outliving the code that made
    /// them.
    private static let generation = 4

    struct Resolved {
        var atlasURL: URL
        var definition: FontDefinition
        var characters: [Character]
        /// True when this came off disk rather than being generated now.
        var wasCached: Bool
    }

    static var cacheDirectory: URL {
        Settings.supportDirectory.appendingPathComponent("glyphsets", isDirectory: true)
    }

    /// A stable name for one set of inputs. Same font and characters, same
    /// file; change either and it is a different atlas.
    static func cacheName(fontNamed name: String, characters: String,
                          multiChannel: Bool,
                          fill: Double = GlyphAtlasBuilder.defaultFill) -> String {
        // Written out rather than using Swift's Hasher, which is seeded
        // randomly per process: the same inputs would hash differently every
        // launch and the cache would never hit.
        let ingredients = [name, characters, multiChannel ? "msdf" : "sdf",
                           String(generation), String(GlyphAtlasBuilder.cellSize),
                           String(GlyphAtlasBuilder.pxRange),
                           // The size is baked into the atlas rather than
                           // applied when drawing, so two sizes are two
                           // atlases — and the cache has to know that.
                           String(format: "%.3f", fill)].joined(separator: "\u{1}")
        let digest = fnv1a(ingredients)

        // The font name is kept readable in the file name so the cache
        // directory can be understood at a glance.
        let readable = name.filter { $0.isLetter || $0.isNumber }.prefix(24)
        return "\(readable.isEmpty ? "font" : String(readable))-\(String(digest, radix: 36))"
    }

    /// Builds the glyph set, or returns the one already on disk.
    static func resolve(fontNamed name: String,
                        characters: String,
                        multiChannel: Bool = true,
                        fill: Double = GlyphAtlasBuilder.defaultFill) throws -> Resolved {

        let requested = characters.isEmpty ? defaultCharacters : characters
        let key = cacheName(fontNamed: name, characters: requested,
                            multiChannel: multiChannel, fill: fill)
        let atlasURL = cacheDirectory.appendingPathComponent(key + ".png")
        let sidecarURL = cacheDirectory.appendingPathComponent(key + ".json")

        if let cached = readSidecar(sidecarURL),
           FileManager.default.fileExists(atPath: atlasURL.path) {
            return Resolved(atlasURL: atlasURL, definition: cached.definition,
                            characters: Array(cached.characters), wasCached: true)
        }

        let result = try GlyphAtlasBuilder.build(fontNamed: name,
                                                 characters: requested,
                                                 multiChannel: multiChannel,
                                                 fill: fill)
        try GlyphAtlasBuilder.writePNG(result, to: atlasURL)

        let definition = FontDefinition(
            glyphMSDF: key,
            glintMSDF: nil,
            glyphSequenceLength: result.characters.count,
            glyphTextureGridSize: (result.columns, result.rows),
            blankGlyphIndices: result.blankIndices)

        writeSidecar(sidecarURL, characters: String(result.characters), definition: definition)

        return Resolved(atlasURL: atlasURL, definition: definition,
                        characters: result.characters, wasCached: false)
    }

    /// FNV-1a: small, dependency-free, and — the point here — identical from
    /// one run to the next.
    static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// Throws away every generated atlas. The next use rebuilds what it needs.
    static func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    // MARK: - Sidecar
    //
    // The PNG holds the distance fields; this holds what the renderer needs to
    // read them — how many glyphs, the grid, and which cells are blank. Cheap
    // to write and it keeps a cache hit from having to re-inspect the artwork.

    private struct Sidecar: Codable {
        var characters: String
        var glyphCount: Int
        var columns: Int
        var rows: Int
        var blankIndices: [Int]
        var generation: Int
    }

    private static func writeSidecar(_ url: URL, characters: String,
                                     definition: FontDefinition) {
        let sidecar = Sidecar(characters: characters,
                              glyphCount: definition.glyphSequenceLength,
                              columns: definition.glyphTextureGridSize.0,
                              rows: definition.glyphTextureGridSize.1,
                              blankIndices: definition.blankGlyphIndices,
                              generation: generation)
        guard let data = try? JSONEncoder().encode(sidecar) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func readSidecar(_ url: URL) -> (characters: String,
                                                    definition: FontDefinition)? {
        guard let data = try? Data(contentsOf: url),
              let sidecar = try? JSONDecoder().decode(Sidecar.self, from: data),
              sidecar.generation == generation,
              sidecar.glyphCount > 0 else {
            return nil
        }
        let name = url.deletingPathExtension().lastPathComponent
        let definition = FontDefinition(
            glyphMSDF: name,
            glintMSDF: nil,
            glyphSequenceLength: sidecar.glyphCount,
            glyphTextureGridSize: (sidecar.columns, sidecar.rows),
            blankGlyphIndices: sidecar.blankIndices)
        return (sidecar.characters, definition)
    }
}

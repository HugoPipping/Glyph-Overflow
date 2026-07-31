import Foundation

/// A glyph set: one MSDF atlas plus how to read glyphs out of it.
///
/// Port of the `fonts` table in `js/config.js`.
struct FontDefinition: Equatable {
    /// Atlas file name (without extension) inside Resources/fonts.
    var glyphMSDF: String
    /// Optional second atlas holding per-glyph highlights, used by the
    /// "resurrections" family (trinity / morpheus / bugs).
    var glintMSDF: String?
    /// How many glyphs in the atlas are actually used.
    var glyphSequenceLength: Int
    /// Atlas layout, in glyph cells: (columns, rows).
    var glyphTextureGridSize: (Int, Int)

    /// Cells inside the used range that contain no ink — space characters in
    /// the source artwork. The original picks these like any other glyph, so
    /// its rain occasionally shows a gap. `skipBlankGlyphs` drops them.
    ///
    /// Measured from the atlases themselves; `make test-atlas` re-derives
    /// these and fails if this list stops matching the artwork.
    var blankGlyphIndices: [Int] = []

    static func == (lhs: FontDefinition, rhs: FontDefinition) -> Bool {
        lhs.glyphMSDF == rhs.glyphMSDF
            && lhs.glintMSDF == rhs.glintMSDF
            && lhs.glyphSequenceLength == rhs.glyphSequenceLength
            && lhs.glyphTextureGridSize == rhs.glyphTextureGridSize
            && lhs.blankGlyphIndices == rhs.blankGlyphIndices
    }

    /// Glyph indices that actually draw something, in order.
    func usableGlyphIndices(skippingBlanks: Bool) -> [Int] {
        let all = Array(0..<glyphSequenceLength)
        guard skippingBlanks, !blankGlyphIndices.isEmpty else { return all }
        let blanks = Set(blankGlyphIndices)
        return all.filter { !blanks.contains($0) }
    }
}

enum Fonts {

    /// The font name meaning "build an atlas from an installed typeface".
    ///
    /// Deliberately not an entry in `all`: there is no artwork to ship for it.
    /// Its atlas is generated on demand from `fontFamily` and `glyphs`, and
    /// the real definition — glyph count, grid, blank cells — only exists once
    /// that has happened.
    static let customName = "custom"

    static let all: [String: FontDefinition] = [
        // The script the Gnostic codices were written in
        "coptic": FontDefinition(
            glyphMSDF: "coptic_msdf", glintMSDF: nil,
            glyphSequenceLength: 32, glyphTextureGridSize: (8, 8)),

        // The script the Codex Argenteus was written in
        "gothic": FontDefinition(
            glyphMSDF: "gothic_msdf", glintMSDF: nil,
            glyphSequenceLength: 27, glyphTextureGridSize: (8, 8)),

        // The glyphs seen in the film trilogy
        "matrixcode": FontDefinition(
            glyphMSDF: "matrixcode_msdf", glintMSDF: nil,
            glyphSequenceLength: 57, glyphTextureGridSize: (8, 8),
            blankGlyphIndices: [4]),

        "megacity": FontDefinition(
            glyphMSDF: "megacity_msdf", glintMSDF: nil,
            glyphSequenceLength: 64, glyphTextureGridSize: (8, 8),
            blankGlyphIndices: [4]),

        "resurrections": FontDefinition(
            glyphMSDF: "resurrections_msdf", glintMSDF: "resurrections_glint_msdf",
            glyphSequenceLength: 135, glyphTextureGridSize: (13, 12)),

        "huberfishA": FontDefinition(
            glyphMSDF: "huberfish_a_msdf", glintMSDF: nil,
            glyphSequenceLength: 34, glyphTextureGridSize: (6, 6)),

        "huberfishD": FontDefinition(
            glyphMSDF: "huberfish_d_msdf", glintMSDF: nil,
            glyphSequenceLength: 34, glyphTextureGridSize: (6, 6)),

        "gtarg_tenretniolleh": FontDefinition(
            glyphMSDF: "gtarg_tenretniolleh_msdf", glintMSDF: nil,
            glyphSequenceLength: 36, glyphTextureGridSize: (6, 6)),

        "gtarg_alientext": FontDefinition(
            glyphMSDF: "gtarg_alientext_msdf", glintMSDF: nil,
            glyphSequenceLength: 38, glyphTextureGridSize: (8, 5)),

        "neomatrixology": FontDefinition(
            glyphMSDF: "neomatrixology_msdf", glintMSDF: nil,
            glyphSequenceLength: 12, glyphTextureGridSize: (4, 4)),
    ]

    /// Surface textures the "resurrections" family layers over glyphs.
    static let textures: [String: String] = [
        "sand": "sand",
        "pixels": "pixel_grid",
        "mesh": "mesh",
        "metal": "metal",
    ]
}

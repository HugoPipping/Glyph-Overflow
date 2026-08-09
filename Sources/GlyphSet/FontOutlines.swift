import CoreGraphics
import CoreText
import Foundation

/// Glyph outlines, straight from the system's own font machinery.
///
/// The distance-field generator needs curves, not pixels. CoreText hands them
/// over directly — `CTFontCreatePathForGlyph` gives a `CGPath` in text space —
/// which is why this port needs no font parser of its own. It also means every
/// font the Mac can see works: TrueType, OpenType, variable, system faces and
/// loose files alike.
enum FontOutlines {

    // MARK: - Curves

    /// One piece of a contour, kept in its original curved form.
    ///
    /// Curves are only flattened later, and *per edge*, so that corner
    /// detection can run on the real shape. Flattening first would turn every
    /// subdivision point into a corner candidate and wreck the edge colouring
    /// the multi-channel field depends on.
    enum Edge {
        case line(CGPoint, CGPoint)
        case quad(CGPoint, CGPoint, CGPoint)
        case cubic(CGPoint, CGPoint, CGPoint, CGPoint)

        var start: CGPoint {
            switch self {
            case .line(let a, _), .quad(let a, _, _), .cubic(let a, _, _, _): return a
            }
        }

        var end: CGPoint {
            switch self {
            case .line(_, let b): return b
            case .quad(_, _, let b): return b
            case .cubic(_, _, _, let b): return b
            }
        }

        func point(at t: CGFloat) -> CGPoint {
            switch self {
            case .line(let a, let b):
                return lerp(a, b, t)
            case .quad(let a, let c, let b):
                return lerp(lerp(a, c, t), lerp(c, b, t), t)
            case .cubic(let a, let c1, let c2, let b):
                let p0 = lerp(lerp(a, c1, t), lerp(c1, c2, t), t)
                let p1 = lerp(lerp(c1, c2, t), lerp(c2, b, t), t)
                return lerp(p0, p1, t)
            }
        }

        /// Tangent direction, used to find corners. Not normalised.
        func direction(at t: CGFloat) -> CGPoint {
            switch self {
            case .line(let a, let b):
                return CGPoint(x: b.x - a.x, y: b.y - a.y)
            case .quad(let a, let c, let b):
                let d = lerp(CGPoint(x: c.x - a.x, y: c.y - a.y),
                             CGPoint(x: b.x - c.x, y: b.y - c.y), t)
                // A degenerate control point can flatten the tangent to
                // nothing; fall back to the chord so corner detection still
                // has a direction to work with.
                return isNearlyZero(d) ? CGPoint(x: b.x - a.x, y: b.y - a.y) : d
            case .cubic(let a, let c1, let c2, let b):
                let d0 = CGPoint(x: c1.x - a.x, y: c1.y - a.y)
                let d1 = CGPoint(x: c2.x - c1.x, y: c2.y - c1.y)
                let d2 = CGPoint(x: b.x - c2.x, y: b.y - c2.y)
                let d = lerp(lerp(d0, d1, t), lerp(d1, d2, t), t)
                return isNearlyZero(d) ? CGPoint(x: b.x - a.x, y: b.y - a.y) : d
            }
        }

        /// Straight-line pieces approximating this edge.
        ///
        /// The field only carries distance within a couple of texels of the
        /// outline and is then filtered, so a tolerance far below a pixel is
        /// indistinguishable from exact curves — and turns every distance
        /// query into point-to-segment, which has no numerical pitfalls.
        func flattened(tolerance: CGFloat) -> [(CGPoint, CGPoint)] {
            if case .line(let a, let b) = self { return [(a, b)] }

            let steps = max(2, subdivisions(tolerance: tolerance))
            var pieces: [(CGPoint, CGPoint)] = []
            pieces.reserveCapacity(steps)
            var previous = start
            for step in 1...steps {
                let next = point(at: CGFloat(step) / CGFloat(steps))
                pieces.append((previous, next))
                previous = next
            }
            return pieces
        }

        /// How finely to cut this curve, from how far it bends away from its
        /// own chord — flat curves get few pieces, tight ones get many.
        private func subdivisions(tolerance: CGFloat) -> Int {
            let deviation: CGFloat
            switch self {
            case .line:
                return 1
            case .quad(let a, let c, let b):
                deviation = distance(c, midpoint(a, b))
            case .cubic(let a, let c1, let c2, let b):
                deviation = max(distance(c1, midpoint(a, b)), distance(c2, midpoint(a, b)))
            }
            guard deviation > tolerance else { return 2 }
            return min(64, Int((deviation / tolerance).squareRoot().rounded(.up)) * 2)
        }
    }

    /// A closed loop of edges. Outer contours and counters (the hole in an
    /// "o") differ only in winding direction.
    struct Contour {
        var edges: [Edge]
    }

    struct Outline {
        var contours: [Contour]
        /// Bounds of the drawn shape, in the same space as the contours.
        var bounds: CGRect
        var isEmpty: Bool { contours.isEmpty }
    }

    // MARK: - Fonts

    enum FontError: Error, CustomStringConvertible {
        case noSuchFont(String)
        case unreadableFile(String)

        var description: String {
            switch self {
            case .noSuchFont(let name):
                return "no font named '\(name)' is installed"
            case .unreadableFile(let path):
                return "no font could be read from \(path)"
            }
        }
    }

    /// Resolves a family name (`"Menlo"`) or a font file path.
    ///
    /// `CTFontCreateWithName` never fails — it quietly substitutes Helvetica
    /// for a name it does not know, which would give the user a perfectly
    /// rendered atlas of the wrong typeface. The name is checked afterwards so
    /// a typo is reported instead.
    static func font(named name: String, size: CGFloat = 256) throws -> CTFont {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FontError.noSuchFont(name) }

        let expanded = NSString(string: trimmed).expandingTildeInPath
        if trimmed.contains("/"), FileManager.default.fileExists(atPath: expanded) {
            let url = URL(fileURLWithPath: expanded) as CFURL
            guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url)
                    as? [CTFontDescriptor], let first = descriptors.first else {
                throw FontError.unreadableFile(expanded)
            }
            return CTFontCreateWithFontDescriptor(first, size, nil)
        }

        let font = CTFontCreateWithName(trimmed as CFString, size, nil)
        let family = CTFontCopyFamilyName(font) as String
        let postScript = (CTFontCopyPostScriptName(font) as String?) ?? ""
        let asked = trimmed.lowercased()
        guard family.lowercased() == asked || postScript.lowercased() == asked else {
            throw FontError.noSuchFont(trimmed)
        }
        return font
    }

    /// The bold face of a family, or the family itself when it has none.
    ///
    /// Names the concrete face rather than asking for a synthesised bold: the
    /// atlas is built from real outlines, and there is nothing to embolden a
    /// path with here. A family with no bold quietly stays as it is, which
    /// beats failing to build an atlas over a checkbox.
    static func boldFace(of name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else { return name }

        let base = CTFontCreateWithName(trimmed as CFString, 16, nil)
        guard let bold = CTFontCreateCopyWithSymbolicTraits(
                base, 16, nil, .traitBold, .traitBold) else { return name }

        let postScript = (CTFontCopyPostScriptName(bold) as String?) ?? ""
        return postScript.isEmpty ? name : postScript
    }

    /// Which of these characters the font has no glyph for.
    ///
    /// Worth asking out loud, because the atlas builder drops them silently.
    /// The system's own character palette offers all of Unicode and knows
    /// nothing about the font in hand, so picking from it is picking blind.
    static func charactersMissing(from name: String, in characters: [Character])
        -> [Character] {
        let font = CTFontCreateWithName(name as CFString, 16, nil)
        return characters.filter { character in
            var units = Array(String(character).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            let drawable = CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count)
            return !drawable || glyphs.allSatisfy { $0 == 0 }
        }
    }

    /// Every character the font can draw, in code-point order.
    ///
    /// Control characters, separators and the private-use areas are left out:
    /// none of them is a glyph anyone would choose, and the private-use blocks
    /// alone would bury a real alphabet in thousands of squares.
    static func charactersDrawable(by name: String, limit: Int) -> [Character] {
        let font = CTFontCreateWithName(name as CFString, 16, nil)
        let covered = CTFontCopyCharacterSet(font) as CharacterSet
        var found: [Character] = []
        // Up to the end of the supplementary multilingual plane. Past that is
        // CJK extensions and emoji, which the atlas builder cannot use anyway:
        // one cell of a 16x16 grid is 256 glyphs and no more.
        for value in UInt32(0x20)...UInt32(0x2FFF) {
            guard let scalar = Unicode.Scalar(value), covered.contains(scalar) else { continue }
            let properties = scalar.properties
            guard !properties.isWhitespace,
                  scalar.value != 0x7F,
                  !(0x80...0x9F).contains(scalar.value)
            else { continue }
            found.append(Character(scalar))
            if found.count >= limit { break }
        }
        return found
    }

    /// Family names of every installed font, for the settings panel.
    static func installedFamilies() -> [String] {
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        let descriptors = (CTFontCollectionCreateMatchingFontDescriptors(collection)
                           as? [CTFontDescriptor]) ?? []
        var names: Set<String> = []
        for descriptor in descriptors {
            if let family = CTFontDescriptorCopyAttribute(
                descriptor, kCTFontFamilyNameAttribute) as? String,
               // Skip the dot-prefixed system internals; they are not pickable.
               !family.hasPrefix(".") {
                names.insert(family)
            }
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    // MARK: - Outlines

    /// The outline of one character, in the font's own text space.
    ///
    /// Returns nil when the font has no glyph for the character — the caller
    /// needs to know that, rather than silently getting a blank cell.
    static func outline(of character: Character, in font: CTFont) -> Outline? {
        let text = String(character)
        var utf16 = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
        guard CTFontGetGlyphsForCharacters(font, &utf16, &glyphs, utf16.count),
              let glyph = glyphs.first, glyph != 0 else {
            return nil
        }
        return outline(of: glyph, in: font)
    }

    static func outline(of glyph: CGGlyph, in font: CTFont) -> Outline {
        guard let path = CTFontCreatePathForGlyph(font, glyph, nil) else {
            // A space has a glyph and an advance but no path. That is a real
            // answer, not a failure.
            return Outline(contours: [], bounds: .zero)
        }
        return outline(of: path)
    }

    /// Walks a `CGPath` into closed contours of curved edges.
    static func outline(of path: CGPath) -> Outline {
        var contours: [Contour] = []
        var edges: [Edge] = []
        var start = CGPoint.zero
        var current = CGPoint.zero

        func closeContour() {
            guard !edges.isEmpty else { return }
            // A contour has to be a closed loop for the winding test to mean
            // anything. Paths often leave the last edge implicit.
            if distance(current, start) > 1e-9 {
                edges.append(.line(current, start))
            }
            contours.append(Contour(edges: edges))
            edges = []
        }

        path.applyWithBlock { elementPointer in
            let element = elementPointer.pointee
            let points = element.points
            switch element.type {
            case .moveToPoint:
                closeContour()
                start = points[0]
                current = points[0]
            case .addLineToPoint:
                edges.append(.line(current, points[0]))
                current = points[0]
            case .addQuadCurveToPoint:
                edges.append(.quad(current, points[0], points[1]))
                current = points[1]
            case .addCurveToPoint:
                edges.append(.cubic(current, points[0], points[1], points[2]))
                current = points[2]
            case .closeSubpath:
                closeContour()
                current = start
            @unknown default:
                break
            }
        }
        closeContour()

        // Drop degenerate contours: a stray moveTo/closeSubpath pair carries no
        // area but would still contribute distances.
        contours = contours.filter { contour in
            contour.edges.contains { distance($0.start, $0.end) > 1e-9 }
        }

        return Outline(contours: contours, bounds: path.boundingBoxOfPath)
    }
}

// MARK: - Small vector helpers

@inline(__always) func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}

@inline(__always) func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
    CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
}

@inline(__always) func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
}

@inline(__always) func isNearlyZero(_ p: CGPoint) -> Bool {
    abs(p.x) < 1e-9 && abs(p.y) < 1e-9
}

extension MatrixConfig {
    /// The face the message atlas is actually built from.
    ///
    /// Everything that rasterises text goes through here — the atlas builder
    /// and both `GridText` callers — so the shapes measured on the CPU are the
    /// shapes drawn on the GPU. Lives here rather than on the config itself
    /// because the config layer is compiled alone for the parity test, with no
    /// CoreText in scope.
    /// True when the clock is set in the rain's own code rather than a
    /// typeface — which is what an empty `clockFont` now means.
    var clockUsesCode: Bool { clockFont.isEmpty }

    /// The face a generated glyph set is actually built from.
    ///
    /// Here rather than in `MatrixConfig` because it needs Core Text, and the
    /// config half of the project is compiled on its own by the parity test —
    /// the same reason the two below live here.
    var resolvedGlyphFont: String? {
        guard let name = customFontName, !name.isEmpty else { return nil }
        return glyphBold ? FontOutlines.boldFace(of: name) : name
    }

    var resolvedClockFont: String { Self.face(clockFont, bold: clockBold) }
    var resolvedMessageFont: String { Self.face(messageFont, bold: messageBold) }

    private static func face(_ family: String, bold: Bool) -> String {
        let named = family.isEmpty ? MatrixConfig.defaultTextFont : family
        return bold ? FontOutlines.boldFace(of: named) : named
    }
}

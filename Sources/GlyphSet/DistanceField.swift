import CoreGraphics
import Foundation

/// Turns a flattened outline into a signed distance field.
///
/// ## What the shader expects
///
/// The rain shader resolves a glyph with `median3(rgb)` and treats **0.5 as
/// the edge**, reading the distance in units of `msdfPxRange` texels:
///
///     value = 0.5 + signedDistancePixels / pxRange     (positive inside)
///
/// clamped to [0, 1]. With the pxRange of 4 the bundled atlases use, that
/// means the field only carries real information within ±2 texels of the
/// outline — everything further in or out is flat 1 or flat 0. That is why a
/// glyph cannot be blurred by widening its field, and why the cell needs a
/// couple of pixels of padding around the ink.
///
/// ## Why a single channel is a valid multi-channel field
///
/// `median3` of three equal channels is that same value, so writing one
/// distance into R, G and B produces a field the existing shader reads
/// correctly — with rounded corners, the one thing true MSDF buys. The
/// generator therefore has a working, honest fallback at every stage.
enum DistanceField {

    /// A straight piece of outline, in cell pixel space.
    ///
    /// `channels` is a bitmask of which colour channels this piece writes to.
    /// For a plain distance field every piece writes to all three.
    struct Segment {
        var ax: Double
        var ay: Double
        var bx: Double
        var by: Double
        var channels: UInt8
        /// Whether this piece is the first or last of its coloured run — the
        /// run being everything between two corners. Only at a run's ends does
        /// the pseudo-distance extension apply.
        var startsRun: Bool
        var endsRun: Bool

        init(_ a: CGPoint, _ b: CGPoint, channels: UInt8 = 0b111,
             startsRun: Bool = false, endsRun: Bool = false) {
            ax = Double(a.x); ay = Double(a.y)
            bx = Double(b.x); by = Double(b.y)
            self.channels = channels
            self.startsRun = startsRun
            self.endsRun = endsRun
        }
    }

    static let red: UInt8 = 0b001
    static let green: UInt8 = 0b010
    static let blue: UInt8 = 0b100

    /// Distance from a point to a segment, clamped to its ends.
    @inline(__always)
    private static func distance(_ s: Segment, _ px: Double, _ py: Double) -> Double {
        let dx = s.bx - s.ax
        let dy = s.by - s.ay
        let lengthSquared = dx * dx + dy * dy
        var t = 0.0
        if lengthSquared > 0 {
            t = ((px - s.ax) * dx + (py - s.ay) * dy) / lengthSquared
            t = t < 0 ? 0 : (t > 1 ? 1 : t)
        }
        let qx = s.ax + dx * t - px
        let qy = s.ay + dy * t - py
        return (qx * qx + qy * qy).squareRoot()
    }

    /// Where the point projects onto the segment's infinite line, unclamped.
    @inline(__always)
    private static func projection(_ s: Segment, _ px: Double, _ py: Double) -> Double {
        let dx = s.bx - s.ax
        let dy = s.by - s.ay
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return 0 }
        return ((px - s.ax) * dx + (py - s.ay) * dy) / lengthSquared
    }

    /// Distance to the segment's *line*, ignoring its ends.
    ///
    /// This is what makes a corner sharp. Past the end of a run, a channel
    /// keeps measuring against that edge extended straight on, so its zero
    /// crossing carries on as a half-plane boundary. Two channels doing that
    /// from either side of a corner cross at the corner, and `median3`
    /// reconstructs exactly that crossing. Clamped distance instead bends
    /// around the end point, which is precisely the rounding to be avoided.
    @inline(__always)
    private static func lineDistance(_ s: Segment, _ px: Double, _ py: Double) -> Double {
        let dx = s.bx - s.ax
        let dy = s.by - s.ay
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return distance(s, px, py) }
        return abs((px - s.ax) * dy - (py - s.ay) * dx) / length
    }

    /// Whether a point is inside the outline, by the nonzero winding rule.
    ///
    /// Winding rather than even-odd because that is what fonts are drawn with:
    /// the counter of an "o" is a contour wound the other way, and overlapping
    /// strokes in a single glyph must stay filled where they cross.
    @inline(__always)
    private static func isInside(_ segments: [Segment], _ px: Double, _ py: Double) -> Bool {
        var winding = 0
        // Every segment counts, whatever it is coloured. Which channels an
        // edge writes to decides where its *distance* lands, never whether it
        // bounds the shape — filtering here by channel would make a glyph's
        // inside depend on its colouring, and cyan edges carry no red at all.
        for s in segments {
            if s.ay <= py {
                if s.by > py {
                    let cross = (s.bx - s.ax) * (py - s.ay) - (s.by - s.ay) * (px - s.ax)
                    if cross > 0 { winding += 1 }
                }
            } else if s.by <= py {
                let cross = (s.bx - s.ax) * (py - s.ay) - (s.by - s.ay) * (px - s.ax)
                if cross < 0 { winding -= 1 }
            }
        }
        return winding != 0
    }

    /// Signed distance in pixels at a point: positive inside, negative out.
    static func signedDistance(_ segments: [Segment], x: Double, y: Double) -> Double {
        guard !segments.isEmpty else { return -.greatestFiniteMagnitude }
        var closest = Double.greatestFiniteMagnitude
        for s in segments {
            let d = distance(s, x, y)
            if d < closest { closest = d }
        }
        return isInside(segments, x, y) ? closest : -closest
    }

    /// Renders one glyph cell.
    ///
    /// `pixels` is RGBA8 for the whole atlas; the cell is written at
    /// (originX, originY) with `rowStride` bytes per atlas row.
    static func render(segments: [Segment],
                       size: Int,
                       pxRange: Double,
                       into pixels: inout [UInt8],
                       originX: Int,
                       originY: Int,
                       rowStride: Int,
                       multiChannel: Bool) {

        // An empty cell is "infinitely outside", not mid-grey: a space has to
        // read as no ink at all.
        guard !segments.isEmpty else {
            for row in 0..<size {
                let base = (originY + row) * rowStride + originX * 4
                for column in 0..<size {
                    let offset = base + column * 4
                    pixels[offset] = 0
                    pixels[offset + 1] = 0
                    pixels[offset + 2] = 0
                    pixels[offset + 3] = 255
                }
            }
            return
        }

        for row in 0..<size {
            let y = Double(row) + 0.5
            let base = (originY + row) * rowStride + originX * 4
            for column in 0..<size {
                let x = Double(column) + 0.5

                let inside = isInside(segments, x, y)
                let sign = inside ? 1.0 : -1.0
                let offset = base + column * 4

                guard multiChannel else {
                    var closest = Double.greatestFiniteMagnitude
                    for s in segments {
                        let d = distance(s, x, y)
                        if d < closest { closest = d }
                    }
                    let value = encode(sign * closest, pxRange)
                    pixels[offset] = value
                    pixels[offset + 1] = value
                    pixels[offset + 2] = value
                    pixels[offset + 3] = 255
                    continue
                }

                // Nearest piece per channel first, then the extension — and in
                // that order. Applying the extension to every piece and taking
                // the minimum would let a distant edge's imaginary
                // continuation win over the real nearest one, which is the
                // artefact this ordering exists to avoid.
                var best = (r: Double.greatestFiniteMagnitude,
                            g: Double.greatestFiniteMagnitude,
                            b: Double.greatestFiniteMagnitude)
                var winner = (r: -1, g: -1, b: -1)
                for (index, s) in segments.enumerated() {
                    let d = distance(s, x, y)
                    if s.channels & red != 0, d < best.r { best.r = d; winner.r = index }
                    if s.channels & green != 0, d < best.g { best.g = d; winner.g = index }
                    if s.channels & blue != 0, d < best.b { best.b = d; winner.b = index }
                }

                pixels[offset] = encode(
                    sign * pseudoDistance(segments, winner.r, best.r, x, y, pxRange), pxRange)
                pixels[offset + 1] = encode(
                    sign * pseudoDistance(segments, winner.g, best.g, x, y, pxRange), pxRange)
                pixels[offset + 2] = encode(
                    sign * pseudoDistance(segments, winner.b, best.b, x, y, pxRange), pxRange)
                pixels[offset + 3] = 255
            }
        }
    }

    /// The nearest piece's distance, extended past a run's ends.
    ///
    /// Only beyond the *run* — a piece's own end inside a run has its
    /// neighbour carrying on from it, and that neighbour is already the nearer
    /// one there.
    ///
    /// ## Why the extension has to stop
    ///
    /// An edge's line is infinite and its distance to it is not the shape's
    /// distance. Far out along the continuation of some stroke's edge, that
    /// line runs close by while the glyph itself is nowhere near — so the
    /// channel reports a small number where the truth is a large one, and where
    /// two channels do it the median lands near the threshold. On screen that
    /// is a **thin spike** shooting off the letter along the line of one of its
    /// edges: horizontally from the bar of an "f" or "t", diagonally from the
    /// leg of a "k". Letters with no straight edges at all — "O", "o" — never
    /// showed one, which is what gave it away.
    ///
    /// It never crossed the threshold, so a test asking "is this texel inside
    /// or outside" saw nothing wrong. It did not have to cross: both the
    /// shader's coverage and the atlas debug view amplify hard around the
    /// threshold, so a ridge that merely *approaches* it is visible ink.
    ///
    /// The cure is that the extension is only ever needed near a corner, and a
    /// corner is by definition close to the outline. Past the field's range the
    /// value saturates and carries no information anyway, so refusing to extend
    /// there costs exactly nothing and there is nowhere left for a ridge to
    /// form.
    @inline(__always)
    private static func pseudoDistance(_ segments: [Segment], _ index: Int,
                                       _ clamped: Double,
                                       _ x: Double, _ y: Double,
                                       _ pxRange: Double) -> Double {
        guard index >= 0, clamped <= pxRange else { return clamped }
        let s = segments[index]
        let t = projection(s, x, y)
        if t < 0, s.startsRun { return lineDistance(s, x, y) }
        if t > 1, s.endsRun { return lineDistance(s, x, y) }
        return clamped
    }

    /// Distance in pixels → the byte the shader reads back.
    @inline(__always)
    static func encode(_ signedDistance: Double, _ pxRange: Double) -> UInt8 {
        let value = 0.5 + signedDistance / pxRange
        if value <= 0 { return 0 }
        if value >= 1 { return 255 }
        return UInt8((value * 255).rounded())
    }

    /// The shader's own reconstruction, for tests: coverage at a sample.
    static func coverage(ofEncoded value: Double) -> Double {
        value >= 0.5 ? 1 : 0
    }
}

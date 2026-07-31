import CoreGraphics
import Foundation

/// Decides which colour channels each piece of outline writes to.
///
/// This is the whole idea behind a *multi-channel* distance field. A single
/// channel stores "how far to the nearest edge", and near a sharp corner the
/// nearest edge swaps from one side to the other, so the field bends smoothly
/// where the shape does not — corners come back rounded. Give the two edges
/// meeting at a corner *different channels* and each keeps its own distance;
/// the shader's `median3` then reconstructs the crossing of the two, and the
/// corner stays sharp.
///
/// Following msdfgen's `edgeColoringSimple`: colours are the three pairs of
/// channels, and the colour changes at every corner, so no two edges meeting
/// at one are ever the same.
enum EdgeColouring {

    static let magenta: UInt8 = 0b101   // red + blue
    static let yellow: UInt8 = 0b011    // red + green
    static let cyan: UInt8 = 0b110      // green + blue
    static let white: UInt8 = 0b111

    private static let palette: [UInt8] = [magenta, yellow, cyan]

    /// How sharp a turn counts as a corner. Three degrees, as msdfgen uses —
    /// low enough to catch the shallow joins in a rounded typeface, high
    /// enough to ignore the tiny kinks between curve pieces.
    static let cornerAngle = 3.0 * Double.pi / 180.0

    /// One colour per edge, in the order given. The edges must form a closed
    /// contour: the last one's end is the first one's start.
    static func colours(for edges: [FontOutlines.Edge]) -> [UInt8] {
        guard edges.count > 1 else {
            // A single closed edge — a circle, an "o" counter — has no corner
            // anywhere. White gives it a plain distance field, which is
            // exactly right for a smooth shape.
            return [UInt8](repeating: white, count: edges.count)
        }

        var cornerIndices: [Int] = []
        for index in edges.indices {
            let incoming = edges[(index + edges.count - 1) % edges.count].direction(at: 1)
            let outgoing = edges[index].direction(at: 0)
            if isCorner(incoming, outgoing) { cornerIndices.append(index) }
        }

        if cornerIndices.isEmpty {
            return [UInt8](repeating: white, count: edges.count)
        }

        // One corner is a teardrop: a single point where the outline turns,
        // with a smooth sweep back to it. Two colours would meet themselves
        // coming round, so the smooth part is split in three.
        if cornerIndices.count == 1 {
            return teardropColours(count: edges.count, corner: cornerIndices[0])
        }

        var result = [UInt8](repeating: white, count: edges.count)
        let corners = Set(cornerIndices)
        // Start from a corner so the first and last edge do not both end up
        // with the starting colour.
        let first = cornerIndices[0]
        var colourIndex = 0
        for step in 0..<edges.count {
            let index = (first + step) % edges.count
            if step > 0, corners.contains(index) {
                colourIndex = (colourIndex + 1) % palette.count
            }
            result[index] = palette[colourIndex]
        }

        // Walking a loop can leave the same colour on both sides of the
        // starting corner when the number of corners is not a multiple of
        // three. Nudge the last run along so the loop closes on a change.
        if edges.count > 2, result[first] == result[(first + edges.count - 1) % edges.count] {
            var index = (first + edges.count - 1) % edges.count
            let stale = result[index]
            let replacement = palette.first { $0 != stale && $0 != result[first] } ?? stale
            while result[index] == stale {
                result[index] = replacement
                index = (index + edges.count - 1) % edges.count
                if index == first { break }
            }
        }

        return result
    }

    private static func teardropColours(count: Int, corner: Int) -> [UInt8] {
        var result = [UInt8](repeating: white, count: count)
        guard count >= 3 else {
            for index in result.indices { result[index] = palette[index % palette.count] }
            return result
        }
        for step in 0..<count {
            let index = (corner + step) % count
            let third = step * 3 / count
            result[index] = palette[third % palette.count]
        }
        return result
    }

    /// A corner is a turn sharper than `cornerAngle`, or a reversal.
    static func isCorner(_ incoming: CGPoint, _ outgoing: CGPoint) -> Bool {
        let a = normalised(incoming)
        let b = normalised(outgoing)
        guard let a, let b else { return false }
        let dot = a.x * b.x + a.y * b.y
        if dot <= 0 { return true }   // a right angle or sharper
        let cross = abs(a.x * b.y - a.y * b.x)
        return cross > sin(cornerAngle)
    }

    private static func normalised(_ p: CGPoint) -> CGPoint? {
        let length = (p.x * p.x + p.y * p.y).squareRoot()
        guard length > 1e-12 else { return nil }
        return CGPoint(x: p.x / length, y: p.y / length)
    }
}

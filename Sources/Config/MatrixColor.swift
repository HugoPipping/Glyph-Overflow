import Foundation

/// A colour in the config, stored as linear RGB components.
///
/// The original declares colours in either HSL or RGB and converts on demand
/// (`js/colorToRGB.js`). We convert once, at construction, because nothing
/// downstream needs the original space.
///
/// Note the hue convention: **turns, not degrees**. `hsl(0.3, 0.9, 0.5)` is
/// the Matrix green. This matches the original and the URL parameters.
struct MatrixColor: Equatable {
    var r: Double
    var g: Double
    var b: Double

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> MatrixColor {
        MatrixColor(r: r, g: g, b: b)
    }

    /// Port of `js/colorToRGB.js`. Hue is in turns (0...1).
    static func hsl(_ hue: Double, _ saturation: Double, _ lightness: Double) -> MatrixColor {
        let a = saturation * min(lightness, 1 - lightness)
        func f(_ n: Double) -> Double {
            let k = (n + hue * 12).truncatingRemainder(dividingBy: 12)
            return lightness - a * max(-1, min(min(k - 3, 9 - k), 1))
        }
        return MatrixColor(r: f(0), g: f(8), b: f(4))
    }

    var simd: SIMD3<Float> { SIMD3(Float(r), Float(g), Float(b)) }
}

/// One stop in the colour ramp that glyph brightness is mapped through.
struct PaletteEntry: Equatable {
    var color: MatrixColor
    /// Position along the ramp, 0...1.
    var at: Double
}

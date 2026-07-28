import Foundation

/// The named presets, ported from the `versions` table in `js/config.js`.
///
/// Each preset is a closure that mutates a config already populated with
/// defaults — the direct equivalent of JavaScript's `{...defaults, ...version}`.
///
/// Note: several presets in the original set the same key twice (a JS object
/// literal keeps the last one). Those are collapsed here to the winning value,
/// with a comment where it happens, so this file and the original agree.
enum Versions {

    typealias Preset = (inout MatrixConfig) -> Void

    static let all: [String: Preset] = [

        "classic": { _ in },

        "megacity": { c in
            c.font = "megacity"
            c.animationSpeed = 0.5
            c.numColumns = 40
        },

        "neomatrixology": { c in
            c.font = "neomatrixology"
            c.animationSpeed = 0.8
            c.numColumns = 40
            c.palette = [
                PaletteEntry(color: .hsl(0.15, 0.9, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.15, 0.9, 0.2), at: 0.2),
                PaletteEntry(color: .hsl(0.15, 0.9, 0.7), at: 0.7),
                PaletteEntry(color: .hsl(0.15, 0.9, 0.8), at: 0.8),
            ]
            c.cursorColor = .hsl(0.167, 1, 0.75)
            c.cursorIntensity = 2
        },

        // The first film's opening titles and operators' screens:
        // flatter, crowded, no gradient, occasional square ripples.
        "operator": { c in
            c.cursorColor = .hsl(0.375, 1, 0.66)
            c.cursorIntensity = 3
            c.bloomSize = 0.6
            c.bloomStrength = 0.75
            c.highPassThreshold = 0.0
            c.cycleSpeed = 0.01
            c.cycleFrameSkip = 8
            c.brightnessOverride = 0.22
            c.brightnessThreshold = 0
            c.fallSpeed = 0.6
            c.glyphEdgeCrop = 0.15
            c.glyphHeightToWidth = 1.35
            c.rippleTypeName = "box"
            c.numColumns = 108
            c.palette = [
                PaletteEntry(color: .hsl(0.4, 0.8, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.4, 0.8, 0.5), at: 0.5),
                PaletteEntry(color: .hsl(0.4, 0.8, 1.0), at: 1.0),
            ]
            c.raindropLength = 1.5
        },

        // The Merovingian's heyday: flashy, foreboding, relentless.
        "nightmare": { c in
            c.font = "gothic"
            c.isolateCursor = false
            c.highPassThreshold = 0.7
            c.baseBrightness = -0.8
            c.brightnessDecay = 0.75
            c.fallSpeed = 1.2
            c.hasThunder = true
            c.numColumns = 60
            c.cycleSpeed = 0.35
            c.palette = [
                PaletteEntry(color: .hsl(0.0, 1.0, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.0, 1.0, 0.2), at: 0.2),
                PaletteEntry(color: .hsl(0.0, 1.0, 0.4), at: 0.4),
                PaletteEntry(color: .hsl(0.1, 1.0, 0.7), at: 0.7),
                PaletteEntry(color: .hsl(0.2, 1.0, 1.0), at: 1.0),
            ]
            c.raindropLength = 0.5
            c.slant = 22.5 * .pi / 180
        },

        // The Matrix's idyllic predecessor: warm, simple, encompassing.
        "paradise": { c in
            c.font = "coptic"
            c.isolateCursor = false
            c.bloomStrength = 1
            c.highPassThreshold = 0
            c.cycleSpeed = 0.005
            c.baseBrightness = -1.3
            c.baseContrast = 2
            c.brightnessDecay = 0.05
            c.fallSpeed = 0.02
            c.isPolar = true
            c.rippleTypeName = "circle"
            c.rippleSpeed = 0.1
            c.numColumns = 40
            c.palette = [
                PaletteEntry(color: .hsl(0.0, 0.0, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.0, 0.8, 0.3), at: 0.3),
                PaletteEntry(color: .hsl(0.1, 0.8, 0.5), at: 0.5),
                PaletteEntry(color: .hsl(0.1, 1.0, 0.6), at: 0.6),
                PaletteEntry(color: .hsl(0.1, 1.0, 0.9), at: 0.9),
            ]
            c.raindropLength = 0.4
        },

        "resurrections": { c in
            c.font = "resurrections"
            c.glyphEdgeCrop = 0.1
            c.cursorColor = .hsl(0.292, 1, 0.8)
            c.cursorIntensity = 2
            c.baseBrightness = -0.7
            c.baseContrast = 1.17
            c.highPassThreshold = 0
            c.numColumns = 70
            c.cycleSpeed = 0.03
            c.bloomStrength = 0.7
            c.fallSpeed = 0.3
            c.palette = [
                PaletteEntry(color: .hsl(0.375, 0.9, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.375, 1.0, 0.6), at: 0.92),
                PaletteEntry(color: .hsl(0.375, 1.0, 1.0), at: 1.0),
            ]
        },

        "trinity": { c in
            c.font = "resurrections"
            c.glintTexture = "metal"
            c.baseTexture = "pixels"
            c.glyphEdgeCrop = 0.1
            c.cursorColor = .hsl(0.292, 1, 0.8)
            c.cursorIntensity = 2
            c.isolateGlint = true
            c.glintColor = .hsl(0.131, 1, 0.6)
            c.glintIntensity = 3
            c.glintBrightness = -0.5
            c.glintContrast = 1.5
            c.baseBrightness = -0.4
            c.baseContrast = 1.5
            c.highPassThreshold = 0
            c.numColumns = 60
            c.bloomStrength = 0.7
            c.fallSpeed = 0.3
            c.palette = [
                PaletteEntry(color: .hsl(0.37, 0.6, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.37, 0.6, 0.5), at: 1.0),
            ]
            c.cycleSpeed = 0.01   // original sets 0.03 then 0.01; last wins
            c.volumetric = true
            c.forwardSpeed = 0.2
            c.raindropLength = 0.3
            c.density = 0.75
        },

        "morpheus": { c in
            c.font = "resurrections"
            c.glintTexture = "mesh"
            c.baseTexture = "metal"
            c.glyphEdgeCrop = 0.1
            c.cursorColor = .hsl(0.333, 1, 0.85)
            c.cursorIntensity = 2
            c.isolateGlint = true
            c.glintColor = .hsl(0.4, 1, 0.5)
            c.glintIntensity = 2
            c.glintBrightness = -1.5
            c.glintContrast = 3
            c.baseBrightness = -0.3
            c.baseContrast = 1.5
            c.highPassThreshold = 0
            c.numColumns = 60
            c.bloomStrength = 0.7
            c.fallSpeed = 0.3
            c.palette = [
                PaletteEntry(color: .hsl(0.97, 0.6, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.97, 0.6, 0.5), at: 1.0),
            ]
            c.cycleSpeed = 0.015  // original sets 0.03 then 0.015; last wins
            c.volumetric = true
            c.forwardSpeed = 0.1
            c.raindropLength = 0.4
            c.density = 0.75
        },

        "bugs": { c in
            c.font = "resurrections"
            c.glintTexture = "sand"
            c.baseTexture = "metal"
            c.glyphEdgeCrop = 0.1
            c.cursorColor = .hsl(0.619, 1, 0.65)
            c.cursorIntensity = 2
            c.isolateGlint = true
            c.glintColor = .hsl(0.625, 1, 0.6)
            c.glintIntensity = 3
            c.glintBrightness = -1
            c.glintContrast = 3
            c.baseBrightness = -0.3
            c.baseContrast = 1.5
            c.highPassThreshold = 0
            c.numColumns = 60
            c.bloomStrength = 0.7
            c.fallSpeed = 0.3
            c.palette = [
                PaletteEntry(color: .hsl(0.12, 0.6, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.14, 0.6, 0.5), at: 1.0),
            ]
            c.cycleSpeed = 0.01   // original sets 0.03 then 0.01; last wins
            c.volumetric = true
            c.forwardSpeed = 0.4
            c.raindropLength = 0.3
            c.density = 0.75
        },

        // Inspired by Rob Dougan's "Furious Angels".
        "palimpsest": { c in
            c.font = "huberfishA"
            c.isolateCursor = false
            c.bloomStrength = 0.2
            c.numColumns = 40
            c.raindropLength = 1.2
            c.cycleFrameSkip = 3
            c.fallSpeed = 0.5
            c.slant = .pi * -0.0625
            c.palette = [
                PaletteEntry(color: .hsl(0.15, 0.25, 0.9), at: 0.0),
                PaletteEntry(color: .hsl(0.6, 0.8, 0.1), at: 0.4),
            ]
        },

        "twilight": { c in
            c.font = "huberfishD"
            c.cursorColor = .hsl(0.167, 1, 0.8)
            c.cursorIntensity = 1.5
            c.bloomStrength = 0.1
            c.numColumns = 50
            c.raindropLength = 0.9
            c.fallSpeed = 0.1
            c.highPassThreshold = 0.0
            c.palette = [
                PaletteEntry(color: .hsl(0.6, 1.0, 0.05), at: 0.0),
                PaletteEntry(color: .hsl(0.6, 0.8, 0.1), at: 0.1),
                PaletteEntry(color: .hsl(0.88, 0.8, 0.5), at: 0.5),
                PaletteEntry(color: .hsl(0.15, 1.0, 0.6), at: 0.8),
            ]
        },

        // Needs a Looking Glass display; kept for config fidelity only.
        "holoplay": { c in
            c.font = "resurrections"
            c.glintTexture = "metal"
            c.glyphEdgeCrop = 0.1
            c.cursorColor = .hsl(0.292, 1, 0.8)
            c.cursorIntensity = 2
            c.isolateGlint = true
            c.glintColor = .hsl(0.131, 1, 0.6)
            c.glintIntensity = 3
            c.glintBrightness = -0.5
            c.glintContrast = 1.5
            c.baseBrightness = -0.4
            c.baseContrast = 1.5
            c.highPassThreshold = 0
            c.fallSpeed = 0.3
            c.palette = [
                PaletteEntry(color: .hsl(0.37, 0.6, 0.0), at: 0.0),
                PaletteEntry(color: .hsl(0.37, 0.6, 0.5), at: 1.0),
            ]
            c.cycleSpeed = 0.01       // 0.03 then 0.01; last wins
            c.raindropLength = 0.3
            c.numColumns = 20
            c.ditherMagnitude = 0
            c.bloomStrength = 0       // 0.7 then 0; last wins
            c.volumetric = true
            c.forwardSpeed = 0
            c.density = 3
            c.useHoloplay = true
        },

        "3d": { c in
            c.volumetric = true
            c.fallSpeed = 0.5
            c.cycleSpeed = 0.03
            c.baseBrightness = -0.9
            c.baseContrast = 1.5
            c.raindropLength = 0.3
        },
    ]

    /// Alternate names, from the bottom of the original's `versions` table.
    static let aliases: [String: String] = [
        "throwback": "operator",
        "updated": "resurrections",
        "1999": "operator",
        "2003": "classic",
        "2021": "resurrections",
    ]

    /// Resolves a name (or alias) to a preset. Unknown names fall back to
    /// "classic", matching the original.
    static func preset(named name: String?) -> (name: String, apply: Preset) {
        guard let name else { return ("classic", all["classic"]!) }
        let resolved = aliases[name] ?? name
        if let preset = all[resolved] { return (resolved, preset) }
        return ("classic", all["classic"]!)
    }

    /// Every selectable name, canonical presets first then aliases.
    static var allNames: [String] {
        all.keys.sorted() + aliases.keys.sorted()
    }
}

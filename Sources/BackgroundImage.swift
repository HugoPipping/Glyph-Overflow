import AppKit
import CoreGraphics
import Foundation

/// Finds and analyses the picture the rain falls over.
///
/// Two sources, and the distinction matters more than it looks:
///
/// * **The desktop picture** — `NSWorkspace` hands over its file URL with no
///   permission prompt. Opening it is another matter, and the answer differs
///   between the two places this code runs: the app reads it fine, while the
///   installed screensaver never can, because it lives in a sandbox container
///   and a wallpaper kept in Pictures or on iCloud Drive is outside it. So the
///   saver does not offer it at all — an option that cannot be honoured is
///   better removed than explained — and this refuses it there even if an old
///   preset or a pasted link asks.
/// * **A screenshot** — would need Screen Recording permission, which a
///   screensaver cannot sensibly ask for. Not offered.
enum BackgroundImage {

    /// Where the background comes from.
    enum Source {
        case none
        case desktop
        case file(String)

        init(configValue: String, path: String?) {
            switch configValue {
            case "desktop": self = .desktop
            case "file", "image":
                if let path, !path.isEmpty { self = .file(path) } else { self = .none }
            case "none", "off", "":
                // Explicitly nothing. This has to come before the fallback
                // below, or turning the background off would keep showing
                // whichever picture `url` still pointed at — which is exactly
                // what it used to do.
                self = .none
            default:
                // A bare path in `url` and no `background` at all still works,
                // so pasted configs behave.
                if let path, !path.isEmpty { self = .file(path) } else { self = .none }
            }
        }
    }

    /// The current desktop picture for the main screen, if there is one.
    static func desktopPictureURL() -> URL? {
        guard let screen = NSScreen.main else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }

    static func resolve(_ source: Source) -> URL? {
        switch source {
        case .none: return nil
        case .desktop:
            // The saver is never allowed to read it, whatever a pasted link
            // says. Returning nothing beats returning a path that will fail.
            guard !SaverLifetime.inSaverHost else { return nil }
            return desktopPictureURL()
        case .file(let path):
            let expanded = NSString(string: path).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else { return nil }
            return URL(fileURLWithPath: expanded)
        }
    }

    // MARK: - Keeping a picture where the screensaver can reach it

    /// Where a copy of the chosen picture lives.
    ///
    /// The installed screensaver runs inside a sandbox container — its home
    /// directory is `~/Library/Containers/com.apple.ScreenSaver.Engine.legacy…`
    /// — and it cannot read a file anywhere else. A path to a picture in
    /// Pictures, or on iCloud Drive, is a path it will never be allowed to
    /// open, so remembering where the picture *was* is remembering nothing.
    ///
    /// Choosing the file is the one moment access exists: the open panel is
    /// the user pointing at it, and macOS grants the process that file for as
    /// long as it runs. So that is when the copy is taken, into the same
    /// directory the settings already live in, which the saver can always
    /// read. Afterwards there is nothing to be denied.
    static func storedPictureURL(in directory: URL, extension ext: String) -> URL {
        directory.appendingPathComponent("background." + (ext.isEmpty ? "png" : ext))
    }

    /// Copies a chosen picture next to the settings and returns the copy.
    ///
    /// Returns nil if it cannot be read at all, which the caller should say
    /// out loud rather than storing a path that will quietly show black.
    static func keep(_ picture: URL, in directory: URL) -> URL? {
        // The open panel's grant is what makes this readable; take it while it
        // lasts. Harmless when the file needs no such permission.
        let scoped = picture.startAccessingSecurityScopedResource()
        defer { if scoped { picture.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: picture) else { return nil }

        let destination = storedPictureURL(in: directory, extension: picture.pathExtension)
        do {
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: true)
            // Any previous picture goes: there is only ever one, and leaving
            // the old one behind would hoard a copy of every picture ever
            // chosen inside a container nobody thinks to look in.
            for stale in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            where stale.hasPrefix("background.") {
                try? FileManager.default.removeItem(
                    at: directory.appendingPathComponent(stale))
            }
            try data.write(to: destination, options: .atomic)
        } catch {
            return nil
        }
        return destination
    }

    // MARK: - Palette extraction

    /// A colour ramp derived from a picture.
    ///
    /// Deliberately **not** the image's dominant colours used as ramp stops.
    /// The rain's palette is a luminance ramp — dark through mid to bright —
    /// and dropping five unrelated colours into it gives mud. Instead the
    /// image's dominant *hue* is taken and a proper ramp built in it, so the
    /// rain picks up the picture's colour while keeping the structure that
    /// makes it readable.
    static func palette(from url: URL, saturationBoost: Double = 1.0) -> [PaletteEntry]? {
        guard let hsl = dominantHue(of: url) else { return nil }

        let hue = hsl.hue
        let saturation = min(1.0, max(0.25, hsl.saturation * saturationBoost))

        return [
            PaletteEntry(color: .hsl(hue, saturation * 0.9, 0.0), at: 0.0),
            PaletteEntry(color: .hsl(hue, saturation * 0.95, 0.22), at: 0.25),
            PaletteEntry(color: .hsl(hue, saturation, 0.55), at: 0.7),
            PaletteEntry(color: .hsl(hue, saturation * 0.7, 0.85), at: 1.0),
        ]
    }

    /// The picture's most characteristic hue.
    ///
    /// Pixels are weighted by saturation, so a photo that is mostly grey sky
    /// with one strong colour in it yields that colour rather than grey. Hues
    /// are averaged on the colour *circle* — a plain mean would put the
    /// average of red and violet somewhere around green.
    static func dominantHue(of url: URL) -> (hue: Double, saturation: Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }

        // Decode small: a thumbnail is plenty for a hue average and keeps this
        // off the critical path when the wallpaper is a 6K photograph.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 128,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }

        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                    | CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        var x = 0.0, y = 0.0, saturationTotal = 0.0, weightTotal = 0.0

        for i in 0..<(w * h) {
            let o = i * 4
            let r = Double(pixels[o]) / 255
            let g = Double(pixels[o + 1]) / 255
            let b = Double(pixels[o + 2]) / 255

            let maxC = max(r, max(g, b)), minC = min(r, min(g, b))
            let lightness = (maxC + minC) / 2
            let delta = maxC - minC
            guard delta > 0.02 else { continue }          // grey: no hue to speak of

            let saturation = lightness > 0.5
                ? delta / max(2 - maxC - minC, 0.0001)
                : delta / max(maxC + minC, 0.0001)

            var hue: Double
            if maxC == r { hue = (g - b) / delta + (g < b ? 6 : 0) }
            else if maxC == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue /= 6                                       // turns, as our colours use

            // Weight by how colourful *and* how mid-lit the pixel is: near
            // black and near white carry hue badly.
            let midness = 1 - abs(lightness - 0.5) * 2
            let weight = saturation * saturation * (0.3 + 0.7 * midness)

            let angle = hue * 2 * .pi
            x += cos(angle) * weight
            y += sin(angle) * weight
            saturationTotal += saturation * weight
            weightTotal += weight
        }

        guard weightTotal > 0 else { return nil }

        var hue = atan2(y, x) / (2 * .pi)
        if hue < 0 { hue += 1 }
        return (hue: hue, saturation: saturationTotal / weightTotal)
    }
}

// Grows the blue-noise tile the CRT's static is made of.
//
// Not part of a normal build — the tile is committed, like the clock's
// alphabet — but kept so the picture in Resources is a derivation rather than
// a mystery PNG. `make blue-noise` regenerates it.
//
// ## What blue noise is, and why the static wants it
//
// White noise puts as much energy at low frequencies as at high ones, so a
// white-noise field has clumps and holes at every scale. The eye is far more
// sensitive to the low frequencies, which is why white-noise grain reads as
// mottling rather than as texture. Blue noise has the same values in the same
// quantity — the same amount of error — arranged so that almost all of the
// energy sits high, where the eye discards it. It also has a second property
// this shader leans on: threshold a blue-noise field anywhere and the points
// that survive are evenly spread rather than clumped, which is exactly what is
// wanted of sparse snow.
//
// ## Void and cluster
//
// Ulichney's method (1993), and still the usual one. Filter the binary pattern
// with a wrapped Gaussian; the largest filtered value among the ones is the
// tightest *cluster*, the smallest among the zeros is the largest *void*.
//
//   0. Scatter a tenth of the pixels, then repeatedly move the tightest
//      cluster into the largest void until doing so changes nothing. That
//      leaves a "prototype" — the same number of points, spread as evenly as
//      points can be.
//   1. Take points away one at a time, tightest cluster first, ranking them
//      downwards. The last one removed is the most isolated, and is rank 0.
//   2. Put points back one at a time, largest void first, ranking upwards.
//   3. Go on past the prototype, still filling the largest void each time,
//      until every pixel has a rank.
//
// Ranks 0…N-1 become bytes by dividing by 16, so each of the 256 values
// appears in exactly 16 of the 4096 cells. The tile audit in the render tests
// checks precisely that, and checks the spectrum, because a subtly wrong
// implementation still produces a plausible-looking grey square.
//
// The filter is applied incrementally: adding or removing a point adds or
// subtracts its kernel rather than refiltering the tile, which is what makes
// four thousand steps finish in a moment.

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let side = 64
let count = side * side

/// Ulichney's σ. Wide enough that a point is felt several cells away, narrow
/// enough that the kernel can be cut off without the truncation showing.
let sigma = 1.5
let reach = 8          // 5σ, past which the weight is under a millionth

/// The kernel, precomputed over the offsets it is allowed to reach.
var kernel = [Double](repeating: 0, count: (2 * reach + 1) * (2 * reach + 1))
for dy in -reach...reach {
    for dx in -reach...reach {
        let d2 = Double(dx * dx + dy * dy)
        kernel[(dy + reach) * (2 * reach + 1) + (dx + reach)]
            = exp(-d2 / (2 * sigma * sigma))
    }
}

var energy = [Double](repeating: 0, count: count)
var isOne = [Bool](repeating: false, count: count)

/// Wraps, because the tile is laid edge to edge across the screen: a cluster
/// that straddles the seam is as much a cluster as one in the middle.
func stamp(_ index: Int, _ sign: Double) {
    let x0 = index % side, y0 = index / side
    for dy in -reach...reach {
        let y = ((y0 + dy) % side + side) % side
        for dx in -reach...reach {
            let x = ((x0 + dx) % side + side) % side
            energy[y * side + x]
                += sign * kernel[(dy + reach) * (2 * reach + 1) + (dx + reach)]
        }
    }
}

func add(_ index: Int) { isOne[index] = true; stamp(index, 1) }
func remove(_ index: Int) { isOne[index] = false; stamp(index, -1) }

/// The tightest cluster: the one whose neighbourhood is most crowded.
func tightestCluster() -> Int {
    var best = -1, bestEnergy = -Double.infinity
    for i in 0..<count where isOne[i] && energy[i] > bestEnergy {
        bestEnergy = energy[i]; best = i
    }
    return best
}

/// The largest void: the empty cell furthest from everything.
func largestVoid() -> Int {
    var best = -1, bestEnergy = Double.infinity
    for i in 0..<count where !isOne[i] && energy[i] < bestEnergy {
        bestEnergy = energy[i]; best = i
    }
    return best
}

// A fixed seed, so the committed tile can be reproduced exactly.
var seed: UInt64 = 0x9E3779B97F4A7C15
func nextRandom(_ bound: Int) -> Int {
    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
    return Int(seed % UInt64(bound))
}

// --- the prototype -------------------------------------------------------

let seeds = count / 10
var placed = 0
while placed < seeds {
    let i = nextRandom(count)
    if !isOne[i] { add(i); placed += 1 }
}

// Move the tightest cluster into the largest void until the tightest cluster
// *is* the largest void, at which point the move would undo itself.
while true {
    let cluster = tightestCluster()
    remove(cluster)
    let void = largestVoid()
    if void == cluster { add(cluster); break }
    add(void)
}

var rank = [Int](repeating: 0, count: count)
let prototype = isOne

// --- phase 1: unpick the prototype, ranking downwards ---------------------

var remaining = seeds
while remaining > 0 {
    let cluster = tightestCluster()
    remove(cluster)
    remaining -= 1
    rank[cluster] = remaining
}

// --- phase 2: put it back, ranking upwards --------------------------------

isOne = prototype
energy = [Double](repeating: 0, count: count)
for i in 0..<count where isOne[i] { stamp(i, 1) }

for r in seeds..<(count / 2) {
    let void = largestVoid()
    add(void)
    rank[void] = r
}

// --- phase 3: past halfway, where voids and clusters change places --------
//
// Beyond half the tile the ones are the crowd and the zeros are the rarity, so
// "the largest void" is found by looking for the tightest cluster of zeros.
// Flipping the pattern says the same thing with the code already written.

for i in 0..<count { isOne[i] = !isOne[i] }
energy = [Double](repeating: 0, count: count)
for i in 0..<count where isOne[i] { stamp(i, 1) }

for r in (count / 2)..<count {
    let cluster = tightestCluster()
    remove(cluster)
    rank[cluster] = r
}

// --- out it goes ----------------------------------------------------------

var pixels = [UInt8](repeating: 0, count: count * 4)
for i in 0..<count {
    // Sixteen ranks to a byte, so all 256 values appear equally often.
    let value = UInt8(rank[i] * 256 / count)
    pixels[i * 4 + 0] = value
    pixels[i * 4 + 1] = value
    pixels[i * 4 + 2] = value
    pixels[i * 4 + 3] = 255
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: blue-noise <out.png>\n".utf8))
    exit(2)
}

guard let context = CGContext(data: &pixels, width: side, height: side,
                              bitsPerComponent: 8, bytesPerRow: side * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: arguments[1]) as CFURL,
        UTType.png.identifier as CFString, 1, nil)
else {
    FileHandle.standardError.write(Data("could not write \(arguments[1])\n".utf8))
    exit(1)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { exit(1) }
print("wrote \(arguments[1]) — \(side)×\(side), \(count) ranks")

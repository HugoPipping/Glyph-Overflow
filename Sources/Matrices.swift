import Foundation
import simd

/// 4x4 transforms for volumetric mode.
///
/// The original uses gl-matrix, whose projections map depth to OpenGL's
/// [-1, 1]. **Metal's clip space uses [0, 1]**, so the projections here are
/// rebuilt for Metal rather than transliterated — a verbatim port would clip
/// away everything in front of the midpoint.
///
/// The rotate/translate/scale helpers do match gl-matrix, which post-multiplies:
/// `mat4.rotateX(out, a, r)` means `out = a * Rx(r)`.
enum Matrices {

    static let identity = matrix_identity_float4x4

    static func translation(_ x: Float, _ y: Float, _ z: Float) -> float4x4 {
        float4x4(columns: (
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(x, y, z, 1)
        ))
    }

    static func scale(_ x: Float, _ y: Float, _ z: Float) -> float4x4 {
        float4x4(columns: (
            SIMD4(x, 0, 0, 0),
            SIMD4(0, y, 0, 0),
            SIMD4(0, 0, z, 0),
            SIMD4(0, 0, 0, 1)
        ))
    }

    static func rotationX(_ radians: Float) -> float4x4 {
        let c = cos(radians), s = sin(radians)
        return float4x4(columns: (
            SIMD4(1, 0, 0, 0),
            SIMD4(0, c, s, 0),
            SIMD4(0, -s, c, 0),
            SIMD4(0, 0, 0, 1)
        ))
    }

    static func rotationY(_ radians: Float) -> float4x4 {
        let c = cos(radians), s = sin(radians)
        return float4x4(columns: (
            SIMD4(c, 0, -s, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(s, 0, c, 0),
            SIMD4(0, 0, 0, 1)
        ))
    }

    /// Right-handed perspective looking down -z, depth mapped to [0, 1].
    static func perspective(fovyRadians: Float, aspect: Float,
                            near: Float, far: Float) -> float4x4 {
        let f = 1 / tan(fovyRadians / 2)
        let zRange = near - far
        return float4x4(columns: (
            SIMD4(f / aspect, 0, 0, 0),
            SIMD4(0, f, 0, 0),
            SIMD4(0, 0, far / zRange, -1),
            SIMD4(0, 0, far * near / zRange, 0)
        ))
    }

    /// Right-handed orthographic, depth mapped to [0, 1].
    static func orthographic(left: Float, right: Float,
                             bottom: Float, top: Float,
                             near: Float, far: Float) -> float4x4 {
        let lr = 1 / (left - right)
        let bt = 1 / (bottom - top)
        let nf = 1 / (near - far)
        return float4x4(columns: (
            SIMD4(-2 * lr, 0, 0, 0),
            SIMD4(0, -2 * bt, 0, 0),
            SIMD4(0, 0, nf, 0),
            SIMD4((left + right) * lr, (top + bottom) * bt, near * nf, 1)
        ))
    }
}

/// Matches `struct CameraUniforms` in Rain.metal.
struct CameraUniforms {
    var camera = matrix_identity_float4x4
    var transform = matrix_identity_float4x4
}

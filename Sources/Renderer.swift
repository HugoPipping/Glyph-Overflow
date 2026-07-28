import CoreGraphics
import Foundation
import Metal
import QuartzCore

/// Uniform block handed to the shader each frame.
/// The memory layout here must match `struct Uniforms` in the .metal file.
struct Uniforms {
    var time: Float = 0
    var resolution: SIMD2<Float> = .zero
}

/// Owns the Metal device, pipeline and per-frame drawing.
///
/// Kept deliberately separate from the view so that as the port grows
/// (rainPass, bloomPass, palettePass...) the view stays a thin shell that
/// only deals with AppKit and sizing.
///
/// Can render either to a `CAMetalLayer` (live) or to an offscreen texture
/// (headless capture, used to compare frames against the web original).
final class Renderer {

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    /// nil in headless mode.
    private weak var layer: CAMetalLayer?

    private var startTime = CACurrentMediaTime()

    /// Set when construction fails, so callers can show *something*
    /// rather than a black screen with no explanation.
    private(set) static var lastError: String?

    // MARK: - Setup

    init?(layer: CAMetalLayer?) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            Renderer.fail("no Metal device available")
            return nil
        }
        guard let queue = device.makeCommandQueue() else {
            Renderer.fail("could not create command queue")
            return nil
        }
        guard let libraryURL = ResourceLocator.metallibURL() else {
            Renderer.fail("default.metallib not found in bundle")
            return nil
        }

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(URL: libraryURL)
        } catch {
            Renderer.fail("could not load metallib: \(error.localizedDescription)")
            return nil
        }

        guard let vertexFn = library.makeFunction(name: "fullscreenVertex"),
              let fragmentFn = library.makeFunction(name: "helloFragment") else {
            Renderer.fail("shader functions missing from metallib")
            return nil
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFn
        descriptor.fragmentFunction = fragmentFn
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm

        do {
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            Renderer.fail("pipeline creation failed: \(error.localizedDescription)")
            return nil
        }

        self.device = device
        self.queue = queue
        self.layer = layer
        layer?.device = device
    }

    func resetClock() {
        startTime = CACurrentMediaTime()
    }

    // MARK: - Drawing

    /// Records the whole frame into `commandBuffer`, targeting `texture`.
    /// Shared by the live and headless paths so they can never drift apart.
    private func encode(into texture: MTLTexture,
                        commandBuffer: MTLCommandBuffer,
                        time: Float) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        var uniforms = Uniforms(
            time: time,
            resolution: SIMD2(Float(texture.width), Float(texture.height))
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Live path: draw one frame into the layer's next drawable.
    func draw() {
        guard let layer else { return }

        // A zero-sized drawable happens routinely during setup and teardown;
        // asking for a drawable then would block or return nil.
        let size = layer.drawableSize
        guard size.width >= 1, size.height >= 1 else { return }

        guard let drawable = layer.nextDrawable(),
              let commandBuffer = queue.makeCommandBuffer() else { return }

        encode(into: drawable.texture,
               commandBuffer: commandBuffer,
               time: Float(CACurrentMediaTime() - startTime))

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Headless path: render a single deterministic frame and return it.
    ///
    /// `time` is passed explicitly rather than read from the clock so that
    /// captures are reproducible and can be diffed between runs.
    func renderOffscreen(width: Int, height: Int, time: Float) -> CGImage? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared

        guard let texture = device.makeTexture(descriptor: descriptor),
              let commandBuffer = queue.makeCommandBuffer() else { return nil }

        encode(into: texture, commandBuffer: commandBuffer, time: time)
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        pixels.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!,
                             bytesPerRow: bytesPerRow,
                             from: MTLRegionMake2D(0, 0, width, height),
                             mipmapLevel: 0)
        }

        // .bgra8Unorm maps to byteOrder32Little + premultipliedFirst.
        let bitmapInfo = CGBitmapInfo(rawValue:
            CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width,
                       height: height,
                       bitsPerComponent: 8,
                       bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: bitmapInfo,
                       provider: provider,
                       decode: nil,
                       shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    private static func fail(_ message: String) {
        lastError = message
        NSLog("[MatrixRain] %@", message)
    }
}

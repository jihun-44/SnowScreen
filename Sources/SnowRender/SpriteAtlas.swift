import CoreGraphics
import Metal
import SnowCore

/// The four flake shapes, painted once into the slices of a texture array (slice = `Flake.Kind`).
enum SpriteAtlas {
    private static let size = 64

    static func make(device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = size
        descriptor.height = size
        descriptor.arrayLength = 4
        descriptor.mipmapLevelCount = 7
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw Renderer.Failure.noTexture }

        for kind in [Flake.Kind.dot, .soft, .star, .crystal] {
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                          bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw Renderer.Failure.noTexture }
            context.translateBy(x: 32, y: 32)
            paint(kind, in: context)
            texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: kind.rawValue,
                            withBytes: context.data!, bytesPerRow: size * 4, bytesPerImage: size * size * 4)
        }
        guard let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder()
        else { throw Renderer.Failure.noTexture }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        buffer.commit()
        return texture
    }

    private static func paint(_ kind: Flake.Kind, in context: CGContext) {
        switch kind {
        case .dot: glow(core: 0.65, in: context)
        case .soft: glow(core: 0.25, in: context)
        case .star: arms(width: 6, branches: [], in: context)
        case .crystal: arms(width: 3.5, branches: [(11, 7), (20, 5)], in: context)
        }
    }

    private static func glow(core: CGFloat, in context: CGContext) {
        let alphas: [CGFloat] = [1, 208.0 / 255, 0]   // typed: the iOS SDK cannot infer it
        let colors = alphas.map { CGColor(red: 1, green: 1, blue: 1, alpha: $0) }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                        locations: [0, core, 1]) else { return }
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                   endRadius: 32, options: [])
    }

    private static func arms(width: CGFloat, branches: [(CGFloat, CGFloat)], in context: CGContext) {
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.setLineWidth(width)
        context.setLineCap(.round)
        for _ in 0..<6 {
            context.move(to: .zero)
            context.addLine(to: CGPoint(x: 0, y: -28))
            for (at, length) in branches {
                context.move(to: CGPoint(x: -length, y: -at - length))
                context.addLine(to: CGPoint(x: 0, y: -at))
                context.addLine(to: CGPoint(x: length, y: -at - length))
            }
            context.strokePath()
            context.rotate(by: .pi / 3)
        }
    }
}

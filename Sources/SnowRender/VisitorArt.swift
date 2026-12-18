import CoreGraphics
import Metal
import SnowCore

/// The snow plow, painted once in code (facing right), at twice its size in points.
enum VisitorArt {
    static func plow(device: MTLDevice) throws -> MTLTexture {
        try make(device: device, size: (44, 30), paint: truck)
    }

    private static func make(device: MTLDevice, size: (w: Int, h: Int), paint: (Brush) -> Void) throws -> MTLTexture {
        let width = size.w * 2, height = size.h * 2
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let texture = device.makeTexture(descriptor: descriptor)
        else { throw Renderer.Failure.noTexture }
        context.scaleBy(x: 2, y: 2)
        context.setLineCap(.round)
        paint(Brush(context))
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: context.data!, bytesPerRow: width * 4)
        return texture
    }

    /// y points up.
    struct Brush {
        let context: CGContext
        init(_ context: CGContext) { self.context = context }

        private func color(_ hex: UInt32) -> CGColor {
            CGColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ hex: UInt32) {
            context.setFillColor(color(hex))
            context.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
        }
        func line(_ points: [(CGFloat, CGFloat)], _ width: CGFloat, _ hex: UInt32) {
            context.setStrokeColor(color(hex))
            context.setLineWidth(width)
            context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            context.strokePath()
        }
        func shape(_ points: [(CGFloat, CGFloat)], _ hex: UInt32) {
            context.setFillColor(color(hex))
            context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            context.fillPath()
        }
    }

    private static func truck(_ b: Brush) {
        b.line([(6, 5), (28, 5)], 10, 0x2b2f36)                   // track
        for x in [7, 14, 21, 27] as [CGFloat] { b.oval(x, 5, 2.6, 2.6, 0x8c939d) }
        b.shape([(3, 9), (31, 9), (31, 18), (24, 18), (3, 18)], 0xf2b134)
        b.shape([(7, 17), (22, 17), (20, 27), (9, 27)], 0xf2b134)  // cab
        b.shape([(10, 19), (19, 19), (18, 25), (11, 25)], 0xbfe3ff)
        b.oval(14.5, 28, 2.2, 1.8, 0xff7a1a)                       // beacon
        b.line([(30, 10), (36, 8)], 2.5, 0x5a616b)
        b.shape([(36, 1), (43, 1), (40, 6), (39, 12), (41, 19), (36, 17), (34.5, 9)], 0xc9ced6)
        b.line([(41.5, 19), (39, 12), (40, 6), (43, 1)], 1.4, 0x6c737d)
    }
}

import CoreGraphics
import Metal
import SnowCore

/// The Christmas pictures, painted once in code (facing right), at twice their size in points.
enum VisitorArt {
    static func make(device: MTLDevice, kind: Holiday.Visitor.Kind) throws -> MTLTexture {
        kind == .sleigh ? try make(device: device, size: (220, 80), paint: sleigh)
            : try make(device: device, size: (40, 54), paint: snowman)
    }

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

    private static func reindeer(_ b: Brush, at x: CGFloat, nose: UInt32) {
        let fur: UInt32 = 0x9a6336
        for (hip, foot) in [(-12, -20), (-6, -8), (8, 6), (13, 22)] as [(CGFloat, CGFloat)] {
            b.line([(x + hip, 32), (x + foot, 16)], 3, 0x6e4524)
        }
        b.oval(x, 35, 18, 10, fur)
        b.line([(x + 12, 38), (x + 20, 52)], 8, fur)
        b.oval(x + 23, 54, 9, 7, fur)
        b.line([(x + 19, 59), (x + 15, 72), (x + 9, 74)], 2, 0xd9b98a)
        b.line([(x + 16, 69), (x + 21, 75)], 2, 0xd9b98a)
        b.line([(x + 24, 60), (x + 27, 70), (x + 33, 73)], 2, 0xd9b98a)
        b.oval(x + 24, 56, 1.5, 1.5, 0x1a1a1a)
        b.oval(x + 32, 53, 3, 3, nose)
        b.oval(x - 18, 39, 4, 3, 0xf4efe6)
    }

    private static func sleigh(_ b: Brush) {
        b.line([(60, 36), (118, 40), (170, 40)], 1.5, 0xe8c15a)   // reins
        reindeer(b, at: 118, nose: 0x2b1a10)
        reindeer(b, at: 172, nose: 0xff2d2d)
        b.oval(18, 46, 14, 14, 0x2f7d4f)                          // sack
        b.oval(42, 46, 13, 15, 0xd62828)                          // Santa
        b.oval(46, 60, 7, 7, 0xf2c6a0)
        b.oval(49, 53, 8, 6, 0xffffff)
        b.shape([(37, 63), (55, 64), (34, 78)], 0xd62828)
        b.line([(38, 63), (55, 64)], 4, 0xffffff)
        b.oval(34, 77, 3.5, 3.5, 0xffffff)
        b.oval(49, 61, 1.2, 1.2, 0x1a1a1a)
        b.line([(48, 46), (62, 40)], 6, 0xd62828)
        b.shape([(6, 46), (14, 20), (60, 20), (74, 32), (74, 44), (66, 36), (54, 34), (22, 34)], 0xb71c1c)
        b.line([(16, 22), (60, 22), (70, 30)], 2, 0xe8c15a)
        b.line([(22, 20), (22, 12)], 2, 0xe8c15a)
        b.line([(54, 20), (54, 12)], 2, 0xe8c15a)
        b.line([(8, 10), (70, 10), (78, 16), (76, 22), (71, 20)], 3, 0xe8c15a)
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

    private static func snowman(_ b: Brush) {
        b.line([(11, 24), (2, 34)], 1.8, 0x6e4524)
        b.line([(29, 24), (38, 32)], 1.8, 0x6e4524)
        b.oval(20, 15, 15, 15, 0xb9c8de)                          // outline, so it shows on light walls
        b.oval(20, 15, 14, 14, 0xffffff)
        b.oval(20, 35, 10.5, 10.5, 0xb9c8de)
        b.oval(20, 35, 9.5, 9.5, 0xffffff)
        b.line([(12, 27), (28, 27)], 4, 0xd62828)                 // scarf
        b.line([(15, 27), (12, 18)], 4, 0xd62828)
        b.oval(18, 38, 1.4, 1.4, 0x1a1a1a)
        b.oval(25, 38, 1.4, 1.4, 0x1a1a1a)
        b.shape([(22, 36), (34, 33), (22, 32)], 0xf3891f)         // carrot
        b.oval(21, 19, 1.5, 1.5, 0x1a1a1a)
        b.oval(21, 12, 1.5, 1.5, 0x1a1a1a)
        b.line([(11, 44), (29, 44)], 2.5, 0x222222)               // hat
        b.shape([(14, 44), (26, 44), (26, 53), (14, 53)], 0x222222)
        b.line([(14.5, 46), (25.5, 46)], 2, 0xd62828)
    }
}

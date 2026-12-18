import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
import SnowCore

/// The cat and the visitors, each a small layer of its own over the snow. The snow is drawn at half
/// the Retina resolution to save power; these stay sharp, and moving one redraws nothing.
@MainActor
public final class Characters {
    public let layer = CALayer()
    private let images: [String: CGImage]
    private var pool: [CALayer] = []
    private var shown: (cat: Cat.Look?, visitors: [Holiday.Visitor], height: Float) = (nil, [], 0)

    private struct Placing {
        var image: String
        var center, size: SIMD2<Float>     // from the top left, in points
        var facing: Float = 1, angle: Float = 0
    }

    /// `art` is the folder of the pictures, twice their size in points.
    public init(art: URL) throws {
        var images: [String: CGImage] = [:]
        for name in Cat.Frame.allCases.map(\.rawValue) + ["sleigh", "snowman", "headless"] {
            guard let source = CGImageSourceCreateWithURL(art.appending(path: "\(name).png") as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw Renderer.Failure.noTexture }
            images[name] = image
        }
        images["pupil"] = try Characters.pupil()
        self.images = images
    }

    private static func pupil() throws -> CGImage {
        guard let context = CGContext(data: nil, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Renderer.Failure.noTexture }
        context.setFillColor(CGColor(red: 0.08, green: 0.06, blue: 0.05, alpha: 1))
        context.fillEllipse(in: CGRect(x: 0.5, y: 0.2, width: 11, height: 11.6))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fillEllipse(in: CGRect(x: 6.2, y: 6.4, width: 3.2, height: 3.2))
        guard let image = context.makeImage() else { throw Renderer.Failure.noTexture }
        return image
    }

    /// `height` is the view's: positions arrive measured from the top, layers count from the bottom.
    public func update(cat: Cat.Look?, visitors: [Holiday.Visitor], height: Float) {
        guard cat != shown.cat || visitors != shown.visitors || height != shown.height else { return }
        shown = (cat, visitors, height)
        var placings = visitors.map { visitor in
            Placing(image: visitor.kind == .sleigh ? "sleigh" : visitor.isHeadless ? "headless" : "snowman",
                    center: visitor.position, size: visitor.size, facing: visitor.facing, angle: visitor.tilt)
        }
        if let cat {
            // the sitting pictures face us; the crouching and lying ones were drawn facing left
            let facing: Float = switch cat.frame {
            case .sit, .blink: 1
            case .crouch, .roll, .rollKick, .play: -cat.facing
            default: cat.facing
            }
            placings.append(Placing(image: cat.frame.rawValue, center: cat.position, size: Cat.size, facing: facing))
            if cat.frame == .sit {
                for eye in Cat.eyeCentres {
                    placings.append(Placing(image: "pupil", center: cat.position + eye + cat.eyes, size: SIMD2(6, 6)))
                }
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)   // no fading or gliding of its own
        while pool.count < placings.count {
            let new = CALayer()
            layer.addSublayer(new)
            pool.append(new)
        }
        for (i, sprite) in pool.enumerated() {
            guard i < placings.count else { sprite.isHidden = true; continue }
            let p = placings[i]
            sprite.isHidden = false
            sprite.contents = images[p.image]
            sprite.bounds = CGRect(x: 0, y: 0, width: CGFloat(p.size.x), height: CGFloat(p.size.y))
            // on whole Retina pixels, or it blurs
            sprite.position = CGPoint(x: CGFloat((p.center.x * 2).rounded() / 2),
                                      y: CGFloat(((height - p.center.y) * 2).rounded() / 2))
            sprite.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(-p.angle))
                .scaledBy(x: CGFloat(p.facing), y: 1))
        }
        CATransaction.commit()
    }
}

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
        var facing: Float = 1, angle: Float = 0, squash: Float = 0
    }

    /// `art` is the folder of the pictures, twice their size in points.
    public init(art: URL) throws {
        var images: [String: CGImage] = [:]
        for name in Cat.Frame.allCases.map(\.rawValue) + ["snowman", "headless"] {
            guard let source = CGImageSourceCreateWithURL(art.appending(path: "\(name).png") as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw Renderer.Failure.noTexture }
            images[name] = image
        }
        images["sit"] = try Characters.emptyEyed(images["sit"]!)
        images["pupil"] = try Characters.pupil()
        self.images = images
    }

    /// The sitting picture with its drawn pupils painted over, so that ones that move can go there.
    private static func emptyEyed(_ sit: CGImage) throws -> CGImage {
        let context = try canvas(sit.width, sit.height)
        context.draw(sit, in: CGRect(x: 0, y: 0, width: sit.width, height: sit.height))
        context.setFillColor(CGColor(srgbRed: 0.99, green: 0.92, blue: 0.69, alpha: 1))
        for eye in Cat.eyeCentres {     // in the picture's pixels, counted from the bottom
            let centre = CGPoint(x: Double(sit.width) / 2 + Double(eye.x) * 2, y: Double(sit.height) / 2 - Double(eye.y) * 2)
            context.fillEllipse(in: CGRect(x: centre.x - 10.5, y: centre.y - 11.5, width: 21, height: 23))
        }
        guard let image = context.makeImage() else { throw Renderer.Failure.noTexture }
        return image
    }

    private static func pupil() throws -> CGImage {
        let context = try canvas(26, 34)
        context.setFillColor(CGColor(srgbRed: 0.02, green: 0.01, blue: 0.01, alpha: 1))
        context.fillEllipse(in: CGRect(x: 0.5, y: 0.5, width: 25, height: 33))
        guard let image = context.makeImage() else { throw Renderer.Failure.noTexture }
        return image
    }

    private static func canvas(_ width: Int, _ height: Int) throws -> CGContext {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Renderer.Failure.noTexture }
        return context
    }

    /// A swinging picture is wider than the rest, so that its paws can stay in the middle.
    private func size(of frame: Cat.Frame) -> SIMD2<Float> {
        let image = images[frame.rawValue]!
        return SIMD2(Float(image.width), Float(image.height)) / 2
    }

    /// `height` is the view's: positions arrive measured from the top, layers count from the bottom.
    public func update(cat: Cat.Look?, visitors: [Holiday.Visitor], height: Float) {
        guard cat != shown.cat || visitors != shown.visitors || height != shown.height else { return }
        shown = (cat, visitors, height)
        var placings = visitors.map { visitor in
            Placing(image: visitor.isHeadless ? "headless" : "snowman",
                    center: visitor.position, size: visitor.size, facing: visitor.facing, angle: visitor.tilt)
        }
        if let cat {
            // squashed about its feet, a little wider as it gets shorter
            let spread = SIMD2(1 + cat.squash * 0.6, 1 - cat.squash), feet = SIMD2(0, Cat.size.y / 2)
            func placed(_ offset: SIMD2<Float>) -> SIMD2<Float> { cat.position + feet + (offset - feet) * spread }
            placings.append(Placing(image: cat.frame.rawValue, center: placed(.zero), size: size(of: cat.frame), facing: cat.facing,
                                    angle: cat.angle, squash: cat.squash))
            if cat.frame == .sit {
                for eye in Cat.eyeCentres {
                    placings.append(Placing(image: "pupil", center: placed(eye + cat.eyes), size: SIMD2(6.5, 8.5)))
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
            // the compositor slides a pupil to its new place, smooth even when we step at 5 fps
            if p.image == "pupil", !sprite.isHidden, sprite.contents != nil {
                let glide = CABasicAnimation(keyPath: "position")
                glide.fromValue = (sprite.presentation() ?? sprite).position
                glide.duration = 0.15
                sprite.add(glide, forKey: "glide")
            } else {
                sprite.removeAnimation(forKey: "glide")
            }
            sprite.contents = images[p.image]
            sprite.bounds = CGRect(x: 0, y: 0, width: CGFloat(p.size.x), height: CGFloat(p.size.y))
            // on whole Retina pixels, or it blurs
            sprite.position = CGPoint(x: CGFloat((p.center.x * 2).rounded() / 2),
                                      y: CGFloat(((height - p.center.y) * 2).rounded() / 2))
            sprite.isHidden = false
            sprite.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(-p.angle))
                .scaledBy(x: CGFloat(p.facing * (1 + p.squash * 0.6)), y: CGFloat(1 - p.squash)))
        }
        CATransaction.commit()
    }
}

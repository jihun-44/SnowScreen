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
        self.images = images
    }

    /// A swinging picture is wider than the rest, so that its paws can stay in the middle.
    private func size(of frame: Cat.Frame) -> SIMD2<Float> {
        let image = images[frame.rawValue]!
        return SIMD2(Float(image.width), Float(image.height)) / 2
    }

    /// `height` is the view's: positions arrive measured from the top, layers count from the bottom.
    public func update(cat: Cat.Look?, visitors: [Holiday.Visitor], height: Float) {
        guard cat != shown.cat || visitors != shown.visitors || height != shown.height else { return }
        // a turn of the head melts from one picture into the next; the compositor does it, not us
        let gazes: Set<Cat.Frame> = [.sit, .lookLeft, .lookRight, .lookUp, .tilt]
        let turned = shown.cat.map { was in cat.map { was.frame != $0.frame && gazes.isSuperset(of: [was.frame, $0.frame]) } ?? false } ?? false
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
            if turned, i == visitors.count {
                let melt = CATransition()
                melt.duration = 0.12
                sprite.add(melt, forKey: "turn")
            }
            sprite.contents = images[p.image]
            sprite.bounds = CGRect(x: 0, y: 0, width: CGFloat(p.size.x), height: CGFloat(p.size.y))
            // on whole Retina pixels, or it blurs
            sprite.position = CGPoint(x: CGFloat((p.center.x * 2).rounded() / 2),
                                      y: CGFloat(((height - p.center.y) * 2).rounded() / 2))
            sprite.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(-p.angle))
                .scaledBy(x: CGFloat(p.facing * (1 + p.squash * 0.6)), y: CGFloat(1 - p.squash)))
        }
        CATransaction.commit()
    }
}

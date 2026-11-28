import AppKit
import QuartzCore

/// A transparent Metal surface.
final class OverlayView: NSView {
    let metalLayer = CAMetalLayer()

    init(device: MTLDevice) {
        super.init(frame: .zero)
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.maximumDrawableCount = 2   // a full-screen drawable is ~17MB
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func makeBackingLayer() -> CALayer { metalLayer }

    /// One pixel per point even on Retina: a quarter of the pixels to draw and composite, and soft
    /// flakes hardly show the difference.
    func fitDrawable() {
        let scale: CGFloat = 1
        metalLayer.contentsScale = scale
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metalLayer.drawableSize != size { metalLayer.drawableSize = size }
    }
}

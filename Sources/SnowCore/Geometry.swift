/// Points, origin at the top-left of the main screen, y down.
public struct Rect: Equatable, Sendable {
    public var x, y, w, h: Float

    public init(x: Float, y: Float, w: Float, h: Float) {
        (self.x, self.y, self.w, self.h) = (x, y, w, h)
    }

    func contains(_ p: SIMD2<Float>) -> Bool {
        p.x >= x && p.x <= x + w && p.y >= y && p.y <= y + h
    }
}

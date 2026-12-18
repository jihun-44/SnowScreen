import Foundation

/// Christmas visitors: now and then a sleigh crosses the sky and a snowman walks along the Dock.
public struct Holiday: Sendable {
    public struct Visitor: Equatable, Sendable {
        public enum Kind: Sendable { case sleigh, snowman }
        public let kind: Kind
        public internal(set) var position: SIMD2<Float>   // centre
        public let facing: Float                          // 1 rightwards, -1 leftwards
        public internal(set) var tilt: Float = 0
        public internal(set) var isHeadless = false       // the cat has made off with the snowman's head
        let base: Float
        var age: Float = 0
        public var size: SIMD2<Float> { Visitor.size(of: kind) }
        public static func size(of kind: Kind) -> SIMD2<Float> { kind == .sleigh ? SIMD2(220, 80) : SIMD2(56, 78) }
    }

    public private(set) var visitors: [Visitor] = []
    private var sleighIn: Float = 180, snowmanIn: Float = 360   // a few minutes after the app starts
    private var rng: SplitMix64

    public init(seed: UInt64) { rng = SplitMix64(seed: seed) }

    /// Takes a snowman's head; false if there was none to take.
    public mutating func takeHead() -> Bool {
        guard let i = visitors.firstIndex(where: { $0.kind == .snowman && !$0.isHeadless }) else { return false }
        visitors[i].isHeadless = true
        return true
    }

    /// `ground` is the y of the floor, `perch` the Dock if it shows.
    public mutating func step(dt: Float, width: Float, height: Float, ground: Float, perch: Rect? = nil) {
        sleighIn -= dt
        snowmanIn -= dt
        if sleighIn <= 0 {
            sleighIn = 1200 + rng.unit() * 600     // every 20–30 minutes
            arrive(.sleigh, width: width, base: height * (0.1 + rng.unit() * 0.2))
        }
        if snowmanIn <= 0 {
            snowmanIn = 900 + rng.unit() * 600     // every 15–25 minutes
            arrive(.snowman, width: width, base: ground)
        }
        for i in visitors.indices {
            var v = visitors[i]
            v.age += dt
            switch v.kind {
            case .sleigh:   // glides on a gentle wave
                v.position = SIMD2(v.position.x + v.facing * 150 * dt, v.base + sin(v.age * 2) * 8)
                v.tilt = cos(v.age * 2) * 0.05 * v.facing
            case .snowman:  // hops and waddles
                let x = v.position.x + v.facing * 35 * dt
                // one big hop up onto the Dock and another down, over 60 pt at each end
                var under = ground
                if let perch {
                    let inside = min(x - perch.x, perch.x + perch.w - x)
                    let t = min(max((inside + 30) / 60, 0), 1)
                    under += (perch.y - ground) * t - 60 * t * (1 - t)
                }
                v.position = SIMD2(x, under - v.size.y / 2 - abs(sin(v.age * 6)) * 3)
                v.tilt = sin(v.age * 6) * 0.1
            }
            visitors[i] = v
        }
        visitors.removeAll { v in
            v.facing > 0 ? v.position.x > width + v.size.x / 2 : v.position.x < -v.size.x / 2
        }
    }

    private mutating func arrive(_ kind: Visitor.Kind, width: Float, base: Float) {
        let facing: Float = rng.unit() < 0.5 ? 1 : -1
        var visitor = Visitor(kind: kind, position: .zero, facing: facing, base: base)
        visitor.position = SIMD2(facing > 0 ? -visitor.size.x / 2 : width + visitor.size.x / 2, base)
        visitors.append(visitor)
    }
}

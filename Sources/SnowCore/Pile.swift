import Foundation

/// Snow lying on one window top: a height per column, under a ceiling that tapers at both ends.
public struct Pile: Sendable {
    public static let column: Float = 2

    public internal(set) var h: [Float]
    public private(set) var cap: [Float]

    public init(width: Float, depth: Float, rng: inout SplitMix64) {
        cap = Pile.ceiling(width: width, depth: depth, rng: &rng)
        h = Array(repeating: 0, count: cap.count)
    }

    private static func ceiling(width: Float, depth: Float, rng: inout SplitMix64) -> [Float] {
        let n = max(0, Int(width / column))
        let p = rng.unit() * 7, q = rng.unit() * 7
        return (0..<n).map { c in
            let t = min(1, (Float(min(c, n - 1 - c)) * column + 1) / 40)
            let wave = 0.8 + 0.12 * sin(Float(c) * 0.035 + p) + 0.08 * sin(Float(c) * 0.09 + q)
            return depth * (t * (2 - t)).squareRoot() * wave
        }
    }

    public var mass: Float { h.reduce(0, +) }

    /// Height change per point around a column; positive means it rises to the right.
    func slope(at c: Int) -> Float {
        guard !h.isEmpty else { return 0 }
        let right = h[min(max(c + 4, 0), h.count - 1)], left = h[min(max(c - 4, 0), h.count - 1)]
        return (right - left) / (8 * Pile.column)
    }

    private static let kernel: [Float] = [0.25, 0.45, 0.7, 0.95, 1.1, 0.95, 0.7, 0.45, 0.25]

    mutating func deposit(column: Int) {
        let n = h.count
        guard n > 0 else { return }
        var c = min(max(column, 0), n - 1)
        // slide downhill while the slope is steeper than snow can hold
        for _ in 0..<16 {
            if c > 0, h[c] - h[c - 1] > 1.2 { c -= 1 }
            else if c < n - 1, h[c] - h[c + 1] > 1.2 { c += 1 }
            else { break }
        }
        for (i, amount) in Pile.kernel.enumerated() {
            let k = c + i - 4
            if k >= 0, k < n { h[k] = max(h[k], min(cap[k], h[k] + amount)) }
        }
    }

    /// Lets steep steps collapse into a slope without losing any snow.
    mutating func slump(from: Int, to: Int, passes: Int) {
        let a = max(from, 0), b = min(to, h.count - 1)
        guard a < b else { return }
        for _ in 0..<passes {
            for k in a..<b {
                let d = h[k] - h[k + 1], extra = abs(d) - 1.6
                if extra > 0 {
                    let move = (d > 0 ? extra : -extra) / 2
                    h[k] -= move
                    h[k + 1] += move
                }
            }
        }
    }

    /// Spreads a clod of `mass` around column `c` and lets it slump.
    mutating func add(mass: Float, at c: Int, radius: Float) {
        let half = max(3, Int((radius * 1.4 / Pile.column).rounded()))
        let lo = max(0, c - half), hi = min(h.count - 1, c + half)
        guard lo <= hi else { return }
        func weight(_ k: Int) -> Float { 1 + cos(.pi * Float(k - c) / Float(half + 1)) }
        let total = (lo...hi).reduce(Float(0)) { $0 + weight($1) }
        for k in lo...hi { h[k] += mass * weight(k) / total }
        let a = max(0, lo - half), b = min(h.count - 1, hi + half)
        slump(from: a, to: b, passes: 8)
        // shortcut: an overfull pile just drops the excess; pour it onward if that ever shows
        for k in a...b { h[k] = min(h[k], cap[k] * 1.3 + 4) }
    }

    mutating func fill(ratio: Float) {
        for c in h.indices { h[c] = cap[c] * ratio * (0.9 + 0.1 * sin(Float(c) * 0.13)) }
    }

    mutating func resize(width: Float, depth: Float, rng: inout SplitMix64) {
        let old = h
        cap = Pile.ceiling(width: width, depth: depth, rng: &rng)
        h = cap.indices.map { i in
            guard !old.isEmpty else { return 0 }
            let at = min(max((Float(i) + 0.5) / Float(cap.count) * Float(old.count) - 0.5, 0), Float(old.count - 1))
            let k = Int(at), next = min(k + 1, old.count - 1)
            return old[k] + (old[next] - old[k]) * (at - Float(k))
        }
    }
}

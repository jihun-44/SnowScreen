import Foundation

extension SnowWindow {
    /// Radius of the window's rounded top corners: snow lies on the curve and pours down it.
    public static let corner: Float = 16

    /// How far below the window's top edge its surface is, `x` points from the left edge.
    public static func drop(at x: Float, width: Float) -> Float {
        let d = max(0, min(x, width - x))
        guard d < corner else { return 0 }
        return corner - (corner * corner - (corner - d) * (corner - d)).squareRoot()
    }

    /// A little snow plow clearing this window's top.
    public struct Plow: Sendable {
        public internal(set) var at: Float        // points from the left edge
        public let direction: Float               // 1 drives rightwards, -1 leftwards
        var load: Float = 0                       // snow in front of the blade that has no room yet
    }
}

extension SnowWorld {
    /// When a window's snow is nearly as deep as it can get, a plow pushes it all off one side.
    mutating func plow(window i: Int, dt: Float) {
        windows[i].plowRest = max(0, windows[i].plowRest - dt)
        let width = windows[i].frame.w
        if windows[i].plow == nil {
            guard needsPlow(window: i) else { return }
            let direction: Float = rng.unit() < 0.5 ? -1 : 1
            windows[i].plow = SnowWindow.Plow(at: direction > 0 ? 0 : width, direction: direction)
        }
        guard var plow = windows[i].plow else { return }
        plow.at += plow.direction * 70 * dt
        let blade = plow.at + plow.direction * 20
        let n = windows[i].pile.h.count

        // scoop up everything the blade has passed
        for c in 0..<n where (Float(c) * Pile.column - blade) * plow.direction <= 0 {
            plow.load += windows[i].pile.h[c]
            windows[i].pile.h[c] = 0
        }
        // heap it just ahead of the blade; past the edge it flows over and down the corner
        let step = plow.direction > 0 ? 1 : -1
        var c = Int(floor(blade / Pile.column)) + step
        for _ in 0..<10 where c >= 0 && c < n {
            let room = max(0, 2 * Snow.depth - windows[i].pile.h[c])
            let moved = min(plow.load, room)
            windows[i].pile.h[c] += moved
            plow.load -= moved
            c += step
        }
        let side = plow.direction > 0 ? 1 : 0
        if c < 0 || c >= n {
            let over = plow.load * min(1, dt * 4)
            windows[i].over[side] += over
            plow.load -= over
        }
        if plow.at < 0 || plow.at > width {      // reached the far side: the rest goes over, and it leaves
            windows[i].over[side] += plow.load
            windows[i].plow = nil
            windows[i].plowRest = 120
        } else {
            windows[i].plow = plow
        }
    }

    private func needsPlow(window i: Int) -> Bool {
        let window = windows[i], frame = window.frame
        guard plows, pilesSnow, gust <= 0, window.plowRest == 0, !window.isUnderMenuBar, frame.w >= 160,
              !windows.contains(where: { $0.plow != nil }),          // one at a time
              window.pile.mass > 0.7 * window.pile.cap.reduce(0, +)
        else { return false }
        return [0.25, 0.5, 0.75].allSatisfy { !isCovered(SIMD2(frame.x + frame.w * $0, frame.y - 1), above: i) }
    }
}

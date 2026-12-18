import Foundation

extension SnowWindow {
    /// Radius of the window's rounded top corners: snow lies on the curve and pours down it.
    public static let corner: Float = 16

    /// How far below the window's top edge its surface is, `x` points from the left edge.
    public static func drop(at x: Float, width: Float, corner: Float = corner) -> Float {
        let d = max(0, min(x, width - x))
        guard d < corner else { return 0 }
        return corner - (corner * corner - (corner - d) * (corner - d)).squareRoot()
    }

    public func drop(at x: Float) -> Float { Self.drop(at: x, width: frame.w, corner: corner) }

    /// A little snow plow clearing this window's top.
    public struct Plow: Sendable {
        public internal(set) var at: Float        // points from the left edge
        public let direction: Float               // 1 drives rightwards, -1 leftwards
        var load: Float = 0                       // snow in front of the blade that has no room yet
    }
}

/// The plow after a lifted window has tossed it: it tumbles, falls and is gone.
public struct ThrownPlow: Sendable {
    public internal(set) var position: SIMD2<Float>   // its middle
    var velocity: SIMD2<Float>
    public internal(set) var angle: Float
    public let direction: Float
}

extension WindowSnapshot {
    /// A strip along the bottom of the screen that collects snow, for the iPad, which has no windows.
    /// It reaches past both sides, so its rounded corners (and the plow's way in and out) are off screen.
    public static func bottomSurface(width: Float, height: Float) -> WindowSnapshot {
        WindowSnapshot(id: 0, frame: Rect(x: -40, y: height - 6, w: width + 80, h: 6))
    }
}

extension SnowWorld {
    /// When a window's snow gets deep, a plow pushes it all off one side. Depth alone brings it.
    mutating func plow(window i: Int, dt: Float) {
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
        } else {
            windows[i].plow = plow
        }
    }

    mutating func throwPlow(window i: Int, velocity: SIMD2<Float>) {
        let window = windows[i]
        guard let plow = window.plow else { return }
        let position = SIMD2(window.frame.x + plow.at, window.frame.y + window.drop(at: plow.at) - 14)
        thrownPlow = ThrownPlow(position: position,
                                velocity: SIMD2(velocity.x + plow.direction * 70, velocity.y),
                                angle: 0, direction: plow.direction)
    }

    mutating func dropPlow(dt: Float) {
        guard var plow = thrownPlow else { return }
        plow.velocity.y += Snow.gravity * dt
        plow.position += plow.velocity * dt
        plow.angle += plow.direction * 5 * dt
        thrownPlow = plow.position.y < height + 30 ? plow : nil
    }

    private func needsPlow(window i: Int) -> Bool {
        let window = windows[i], frame = window.frame
        guard plows, plowOnly == nil || plowOnly == window.id, pilesSnow, gust <= 0, !window.catchesNothing, window.id != Dock.id, window.id != Dock.floorID,
              frame.w >= 160,
              !windows.contains(where: { $0.plow != nil }),          // one at a time
              window.pile.mass > 0.7 * window.pile.cap.reduce(0, +)
        else { return false }
        return [0.25, 0.5, 0.75].allSatisfy { !isCovered(SIMD2(frame.x + frame.w * $0, frame.y - 1), above: i) }
    }
}

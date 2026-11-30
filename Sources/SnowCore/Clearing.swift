extension SnowWorld {
    private static let brush: Float = 26

    /// The cursor brushing through the snow; `dx` is how far it moved sideways.
    public mutating func sweep(at cursor: SIMD2<Float>, dx: Float) {
        let radius = SnowWorld.brush
        for i in windows.indices {
            let frame = windows[i].frame
            for c in windows[i].pile.h.indices {
                let x = frame.x + Float(c) * Pile.column, d = abs(x - cursor.x)
                if d > radius || isCovered(SIMD2(x, frame.y - 1), above: i) { continue }
                let bottom = cursor.y + (radius * radius - d * d).squareRoot()   // lowest point of the brush
                let drop = SnowWindow.drop(at: Float(c) * Pile.column, width: frame.w)
                let top = frame.y + drop - windows[i].pile.h[c]
                if bottom > top, cursor.y - radius < frame.y {
                    scrape(window: i, column: c, amount: bottom - top, velocity: SIMD2(dx * 8, -20))
                }
            }
        }
    }

    /// A gust that carries the snow on the windows away over 2.5 seconds.
    public mutating func blow() { gust = 2.5 }

    mutating func blowAway(dt: Float) {
        guard gust > 0 else { return }
        gust -= dt
        for i in windows.indices {
            for c in windows[i].pile.h.indices where rng.unit() < dt * 14 {
                scrape(window: i, column: c, amount: 6, velocity: SIMD2(220 + rng.unit() * 200, -60))
            }
        }
    }

    /// Takes snow off one column and throws it as grains.
    private mutating func scrape(window i: Int, column c: Int, amount: Float, velocity: SIMD2<Float>) {
        let cut = min(windows[i].pile.h[c], amount)
        guard cut > 0 else { return }
        windows[i].pile.h[c] -= cut
        let frame = windows[i].frame
        var n = cut / 3
        while n > rng.unit() {
            n -= 1
            guard flakes.count < Snow.maxFlakes else { continue }
            var grain = Flake.grain(rng: &rng)
            grain.kind = .dot
            grain.isLoose = true
            grain.position = SIMD2(frame.x + Float(c) * Pile.column,
                                   frame.y + SnowWindow.drop(at: Float(c) * Pile.column, width: frame.w)
                                       - windows[i].pile.h[c] - rng.unit() * cut)
            grain.velocity = SIMD2(velocity.x + (rng.unit() - 0.5) * 90, velocity.y - rng.unit() * 70)
            flakes.append(grain)
        }
    }
}

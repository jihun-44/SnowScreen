import Foundation

extension SnowWorld {
    mutating func move(window i: Int, dt: Float) {
        var window = windows[i]
        let moved = SIMD2(window.frame.x, window.frame.y) - window.previous
        let velocity = window.velocity + (moved / dt - window.velocity) * min(1, dt * 12)
        let change = velocity - window.velocity
        let acceleration = hypot(change.x, change.y) / dt

        // two steps averaged: one may find the window where it was and the next twice as far on
        let step = (moved + window.lastStep) / (2 * dt)
        window.lastStep = moved
        let leftBehind = hypot(step.x, step.y) > Snow.letGo || -step.y > Snow.letGoUp
        if leftBehind || abs(change.x / dt) > Snow.fling || change.y / dt > Snow.lift {
            // the first step of a jerk reads half speed in `step`, so this step counts too
            let up = -min(step.y, moved.y / dt)
            if up > Snow.letGoUp {
                // thrown from where the window is now: from behind it the toss would not be seen
                crumble(window: i, velocity: SIMD2(window.velocity.x, -min(up * Snow.toss, Snow.maxToss)),
                        spread: 0.04)
            } else {
                // from where the window was: the snow is left behind, even when the window teleports
                crumble(window: i, velocity: SIMD2(window.velocity.x, max(0, window.velocity.y)), spread: 0.12,
                        from: window.previous)
            }
            window.pile = windows[i].pile
            window.plow = nil
            window.slideSpeed = 0
            window.over = .zero
            for k in flakes.indices where flakes[k].ride?.window == window.id { flakes[k].ride = nil }
        } else if acceleration > Snow.slip {
            // inertia: only the part of the jolt that friction can't hold
            let push = change.x * (1 - Snow.slip / acceleration)
            window.slideSpeed = min(max(window.slideSpeed - push, -Snow.maxSlide), Snow.maxSlide)
        }
        window.velocity = velocity
        window.creep(dx: moved.x, distance: hypot(moved.x, moved.y))
        window.slide(dt: dt)
        windows[i] = window
        shed(window: i, dt: dt)
    }

    /// Breaks the whole cap into clods that let go one after another instead of all at once.
    mutating func crumble(window i: Int, velocity: SIMD2<Float>, spread: Float, from origin: SIMD2<Float>? = nil) {
        let origin = origin ?? SIMD2(windows[i].frame.x, windows[i].frame.y)
        if velocity.y < 0 { throwPlow(window: i, velocity: velocity) }
        windows[i].plow = nil                  // a thrown window shakes the plow off too
        let count = windows[i].pile.h.count
        var c = 0
        while c < count {
            let n = 3 + Int(rng.unit() * 4)
            var mass: Float = 0
            for k in c..<min(count, c + n) {
                mass += windows[i].pile.h[k]
                windows[i].pile.h[k] = 0
            }
            if mass > 3 {
                let position = SIMD2(origin.x + (Float(c) + Float(n) / 2) * Pile.column,
                                     origin.y - mass / Float(n) / 2)
                var drift = SIMD2(velocity.x + (rng.unit() - 0.5) * 24, velocity.y)
                if drift.y < 0 { drift.y *= 0.75 + rng.unit() * 0.4 }   // a toss spreads out
                addLump(at: position, mass: mass, velocity: drift, wait: rng.unit() * spread, from: windows[i].id)
            }
            c += n
        }
    }

    private mutating func addLump(at position: SIMD2<Float>, mass: Float, velocity: SIMD2<Float>, wait: Float,
                                  from window: UInt32) {
        let radius = (mass * Pile.column / .pi).squareRoot()
        let bits = (0..<min(36, 6 + Int(mass / 3))).map { _ -> SIMD3<Float> in
            let a = rng.unit() * 7, d = rng.unit().squareRoot() * 1.1
            return SIMD3(cos(a) * d, sin(a) * d * 0.75, 1.5 + rng.unit() * 2.5)
        }
        lumps.append(Lump(position: position, velocity: velocity, mass: mass, radius: radius,
                          wait: wait, age: 0, bits: bits, shakenFrom: window))
    }

    /// There is no wall at the window's edge: snow piled steeper than it can hold there flows over.
    private mutating func shed(window i: Int, dt: Float) {
        let n = windows[i].pile.h.count
        var flowed = false
        for side in 0..<2 {
            for d in 0..<min(24, n) {
                let c = side == 1 ? n - 1 - d : d
                let extra = windows[i].pile.h[c] - (7 + Float(d) * 2.2) * Snow.depth / 38
                guard extra > 0 else { continue }
                let out = extra * min(1, dt * 7)
                windows[i].pile.h[c] -= out
                windows[i].over[side] += out
                flowed = true
            }
        }
        if flowed { windows[i].pile.slump(from: 0, to: n - 1, passes: 1) }

        let frame = windows[i].frame
        for side in 0..<2 {
            while windows[i].over[side] >= Snow.grainMass {
                windows[i].over[side] -= Snow.grainMass
                guard flakes.count < Snow.maxFlakes else { continue }
                var grain = Flake.grain(rng: &rng)
                let out: Float = side == 1 ? 1 : -1
                let inward = rng.unit() * SnowWindow.corner * 0.6
                let at = side == 1 ? Float(n) * Pile.column - 0.5 - inward : inward
                grain.kind = .dot
                grain.isLoose = true
                // the window moving on leaves the grain behind: inertia carries it sideways
                grain.ride = Flake.Ride(window: windows[i].id, at: at,
                                        speed: out * (25 + rng.unit() * 30) - windows[i].velocity.x * 0.05,
                                        direction: out, time: 6)
                grain.position = SIMD2(frame.x + at, frame.y + windows[i].drop(at: at) - 1)
                flakes.append(grain)
            }
        }
    }

    mutating func dropLumps(dt: Float) {
        var kept: [Lump] = []
        for var lump in lumps {
            lump.wait -= dt
            if lump.wait > 0 {
                kept.append(lump)
                continue
            }
            lump.age += dt
            let oldBottom = lump.position.y + lump.radius * 0.5
            lump.velocity.y = min(lump.velocity.y + Snow.gravity * dt, 520)
            lump.velocity.x *= exp(-0.5 * dt)
            if gust > 0 { lump.velocity.x += 400 * dt }
            lump.position += lump.velocity * dt
            if lump.velocity.y > 0, land(lump, from: oldBottom) { continue }
            if lump.position.y < height, lump.position.x > -80, lump.position.x < width + 80 { kept.append(lump) }
        }
        lumps = kept
    }

    /// Puts a falling clod onto the first window top it crossed this step.
    private mutating func land(_ lump: Lump, from oldBottom: Float) -> Bool {
        let bottom = lump.position.y + lump.radius * 0.5
        for i in windows.indices.reversed() {
            let window = windows[i]
            let c = Int(floor((lump.position.x - window.frame.x) / Pile.column))
            guard !window.catchesNothing, window.id != lump.shakenFrom, c >= 0, c < window.pile.h.count
            else { continue }
            let top = window.pile.h[c] - window.drop(at: Float(c) * Pile.column)
            guard oldBottom <= window.previous.y - top, bottom >= window.frame.y - top,
                  !isCovered(SIMD2(lump.position.x, window.frame.y - 1), above: i) else { continue }
            windows[i].pile.add(mass: lump.mass, at: c, radius: lump.radius)
            for _ in 0..<Int(min(14, lump.radius).rounded(.up)) {
                var powder = Flake.grain(rng: &rng)
                powder.position = SIMD2(lump.position.x + (rng.unit() - 0.5) * lump.radius * 2, window.frame.y - top)
                powder.velocity = SIMD2((rng.unit() - 0.5) * 90, -30 - rng.unit() * 60)
                powder.isLoose = true
                powder.ghost = 0.45
                powder.kind = .dot
                powder.z = 0.3
                flakes.append(powder)
            }
            return true
        }
        return false
    }
}

extension SnowWindow {
    /// The cap slides across the window; what passes an edge is poured off by `shed`.
    mutating func slide(dt: Float) {
        guard slideSpeed != 0 || abs(slideOffset) >= 1 else { return }
        let n = pile.h.count
        slideOffset += slideSpeed * dt / Pile.column
        let whole = slideOffset.rounded(.towardZero)
        slideOffset -= whole
        let k = min(max(Int(whole), -n), n)
        if k > 0 {
            for c in (n - k)..<n { over.y += pile.h[c] }
            pile.h = Array(repeating: 0, count: k) + pile.h.prefix(n - k)
        } else if k < 0 {
            for c in 0..<(-k) { over.x += pile.h[c] }
            pile.h = Array(pile.h.dropFirst(-k)) + Array(repeating: 0, count: -k)
        }
        if k != 0 { pile.slump(from: 0, to: n - 1, passes: 3) }
        let speed = max(0, abs(slideSpeed) - Snow.friction * dt)
        slideSpeed = slideSpeed < 0 ? -speed : speed
    }

    /// Any movement at all lets a little go: the cap lags behind, and the rims crumble.
    mutating func creep(dx: Float, distance: Float) {
        guard distance > 0 else { return }
        let n = pile.h.count, part = min(0.5, distance * 0.0005)
        slideOffset -= dx * 0.17 / Pile.column   // the cap visibly trails the window
        let lean = dx / distance                 // 1 all rightwards, -1 all leftwards
        for d in 0..<min(24, n) {
            for side in 0..<2 {
                let c = side == 1 ? n - 1 - d : d
                // inertia: it is the side being left behind that crumbles
                let out = pile.h[c] * part * (1 + 0.8 * (side == 0 ? lean : -lean))
                pile.h[c] -= out
                over[side] += out
            }
        }
    }
}

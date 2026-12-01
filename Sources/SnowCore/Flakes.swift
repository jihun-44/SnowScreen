import Foundation

extension SnowWorld {
    /// One breeze for everyone, rising and dying, with slow eddies across the height.
    public static func breeze(y: Float, time: Float) -> Float {
        20 * sin(time / 5.3) + 13 * sin(time / 1.9 + 1.3) + 7 * sin(time / 0.73 + 4) + 12 * sin(y / 95 + time / 1.4)
    }

    /// Sideways speed the breeze gives a falling flake; near ones are pushed harder.
    static func drift(y: Float, z: Float, time: Float) -> Float {
        breeze(y: y, time: time) * (0.35 + z)
    }

    private var airborneTarget: Int { min(Int(width * amount.density), Snow.maxFlakes) }

    /// Drops the surplus evenly across the sky, so turning the amount down shows at once.
    mutating func thinOut() {
        let airborne = flakes.reduce(0) { $0 + ($1.isLoose ? 0 : 1) }
        guard airborne > airborneTarget else { return }
        var seen = 0, kept = 0
        flakes = flakes.filter { flake in
            if flake.isLoose { return true }
            seen += 1
            guard kept < seen * airborneTarget / airborne else { return false }
            kept += 1
            return true
        }
    }

    /// Starts mid-snowfall instead of with an empty sky.
    mutating func fillSky() {
        flakes = (0..<airborneTarget).map { _ in
            var flake = Flake.grain(rng: &rng)
            flake.position = SIMD2(rng.unit() * width, rng.unit() * height)
            flake.velocity = SIMD2(0, 20)
            return flake
        }
    }

    /// Fresh snow falls from the top; it reaches in from the sides only when the breeze sways it there.
    mutating func spawn(dt: Float) {
        guard spawnsSnow else { return }
        var airborne = flakes.reduce(0) { $0 + ($1.isLoose ? 0 : 1) }
        var n = dt * Float(airborneTarget) * 0.4
        while n > rng.unit(), airborne < airborneTarget {
            var flake = Flake.grain(rng: &rng)
            flake.position = SIMD2(rng.unit() * width, -5 - rng.unit() * 30)
            flake.velocity = SIMD2(0, 20)
            flakes.append(flake)
            n -= 1
            airborne += 1
        }
    }

    mutating func moveFlakes(dt: Float) {
        var kept: [Flake] = []
        kept.reserveCapacity(flakes.count)
        for var flake in flakes where advance(&flake, dt: dt) {
            kept.append(flake)
        }
        flakes = kept
    }

    /// Moves one flake; false once it has settled or left the screen.
    private mutating func advance(_ f: inout Flake, dt: Float) -> Bool {
        if let ride = f.ride {
            if gust <= 0, let i = windows.firstIndex(where: { $0.id == ride.window && !$0.catchesNothing }) {
                return self.ride(&f, ride, on: i, dt: dt)
            }
            f.ride = nil
        }
        let oldY = f.position.y
        let wind = SnowWorld.drift(y: oldY, z: f.z, time: time)
        let sway = sin(time * f.frequency + f.phase)
        if f.isLoose {
            f.velocity.y = min(f.velocity.y + Snow.gravity * dt, 90 + f.fall * 2.6)
            f.velocity.x += (wind + sway * 25 - f.velocity.x) * min(1, dt * 1.8)
        } else {
            let k = min(1, dt * 2.5)
            f.velocity.x += (wind + sway * (8 + f.z * 18) - f.velocity.x) * k
            f.velocity.y += (f.fall * (1 + 0.3 * cos(time * f.frequency * 1.7 + f.phase)) - f.velocity.y) * k
        }
        if gust > 0 { f.velocity.x += 700 * dt }
        f.position += f.velocity * dt
        if f.position.x < -80 || f.position.x > width + 80 { return false }
        if let ghost = f.ghost {
            f.ghost = ghost - dt
            return ghost - dt > 0
        }
        if gust <= 0, pilesSnow {
            for i in windows.indices.reversed() {
                if let kept = touch(&f, window: i, from: oldY) { return kept }
            }
        }
        return f.position.y < height
    }

    /// nil if the flake did not cross this window top; otherwise whether it lives on.
    private mutating func touch(_ f: inout Flake, window i: Int, from oldY: Float) -> Bool? {
        // cheap rejection first: this runs for every flake against every window, every frame
        guard oldY <= windows[i].previous.y + SnowWindow.corner, f.position.y >= windows[i].frame.y - 40,
              f.position.x >= windows[i].frame.x else { return nil }
        let window = windows[i]
        let at = f.position.x - window.frame.x
        let c = Int(floor(at / Pile.column))
        guard !window.catchesNothing, c >= 0, c < window.pile.h.count else { return nil }
        let top = window.pile.h[c] - SnowWindow.drop(at: at, width: window.frame.w)
        guard oldY <= window.previous.y - top, f.position.y >= window.frame.y - top,
              !isCovered(SIMD2(f.position.x, window.frame.y - 1), above: i) else { return nil }
        // the fuller or steeper the spot, the more likely the grain slides on instead of staying
        let full = window.pile.h[c] / window.pile.cap[c]
        let steep = abs(window.pile.slope(at: c)) > 0.35 && full > 0.3
        if rng.unit() < (steep ? 0.8 : (full - 0.45) / 0.35) {
            // far from an edge it would only creep, white on white, so it is not followed: thousands
            // of those cost real CPU
            if !steep, min(at, window.frame.w - at) >= Snow.slideReach { return false }
            let direction: Float = at < window.frame.w / 2 ? -1 : 1
            f.ride = Flake.Ride(window: window.id, at: at, speed: direction * 25, direction: direction, time: 6)
            f.isLoose = true
            f.position.y = window.frame.y - top - 1
            return true
        }
        // fresh snow settles at half speed; snow that already lay somewhere keeps all of itself
        if f.isLoose || rng.unit() < 0.5 { windows[i].pile.deposit(column: c) }
        return false
    }

    /// A grain riding the slope toward an edge.
    private mutating func ride(_ f: inout Flake, _ ride: Flake.Ride, on i: Int, dt: Float) -> Bool {
        var ride = ride
        let window = windows[i]
        let n = window.pile.h.count
        let slope = window.pile.slope(at: Int(floor(ride.at / Pile.column)))
        // steeper and steeper as the corner curves away
        let fromEdge = max(0, min(ride.at, window.frame.w - ride.at))
        let curve = ride.direction * 400 * max(0, 1 - fromEdge / SnowWindow.corner)
        ride.speed = (ride.speed + (ride.direction * 70 - slope * 450 + curve) * dt) * exp(-1.4 * dt)
        ride.at += ride.speed * dt
        if ride.at < 0 || ride.at >= Float(n) * Pile.column {   // over the edge: fall from here
            f.position = SIMD2(ride.at < 0 ? window.frame.x - 2 : window.frame.x + window.frame.w + 2,
                               window.frame.y + SnowWindow.corner)
            f.velocity = SIMD2(ride.speed * 0.4, 40)
            f.ride = nil
            return true
        }
        let c = Int(ride.at / Pile.column)
        let drop = SnowWindow.drop(at: ride.at, width: window.frame.w)
        f.position = SIMD2(window.frame.x + ride.at, window.frame.y + drop - window.pile.h[c] - 1)
        ride.time -= dt
        f.ride = ride
        if ride.time > 0 { return true }
        windows[i].pile.deposit(column: c)
        return false
    }
}

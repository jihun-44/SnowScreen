import Testing
@testable import SnowCore

// Grains sliding along full piles once outnumbered the falling snow within a minute, and the CPU followed.
@Test func slidingGrainsStayFewAsTheSnowBuildsUp() {
    var world = SnowWorld(width: 1470, height: 956, topInset: 33, seed: 5, amount: .heavy)
    world.sync((0..<10).map { i in
        let x = Float((i * 137) % 600), y = Float(60 + (i * 83) % 420)
        return WindowSnapshot(id: UInt32(i + 1), frame: Rect(x: x, y: y, w: 520 + Float((i * 97) % 400), h: 360))
    })
    let falling = Int(1470 * SnowAmount.heavy.density)
    var total = 0
    for frame in 0..<(30 * 90) {
        world.step(dt: 1 / 30)
        if frame % 30 == 0 { total += world.flakes.count }
    }
    // the average: a plow pushing its load over the edge may add a short burst
    #expect(total / 90 < falling * 13 / 10, "\(total / 90) grains on average for \(falling) falling")
}

/// A grain dropped onto a heaped pile `x` points from its left edge: does it slide?
private func slides(from x: Float) -> Bool {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 9)
    world.spawnsSnow = false
    world.plows = false
    world.flakes = []
    world.sync([WindowSnapshot(id: 1, frame: Rect(x: 100, y: 400, w: 600, h: 200))])
    world.windows[0].pile.h = world.windows[0].pile.cap       // full to the brim
    var grain = Flake.grain(rng: &world.rng)
    grain.position = SIMD2(100 + x, 370)
    grain.velocity = SIMD2(0, 60)
    grain.ghost = nil
    world.flakes = [grain]
    for _ in 0..<60 {
        world.step(dt: 1 / 60)
        if world.flakes.contains(where: { $0.ride?.window == 1 && abs($0.position.x - 100 - x) < 30 }) { return true }
    }
    return false
}

@Test func grainsLandingNearAnEdgeStillSlideOffIt() {
    #expect(slides(from: 45))
    #expect(slides(from: 555))
}

@Test func grainsLandingFarFromAnyEdgeSettleWhereTheyAre() {
    #expect(!slides(from: 300))
}

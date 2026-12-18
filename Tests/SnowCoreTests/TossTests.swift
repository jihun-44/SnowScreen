import Testing
@testable import SnowCore

private let dt: Float = 1 / 60

/// A full window with a plow on it, moved straight up (or down, speed < 0) for a few steps.
private func moved(upAt speed: Float) -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 7)
    world.spawnsSnow = false
    world.flakes = []
    var window = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 500, w: 300, h: 100))
    world.sync([window])
    world.windows[0].pile.fill(ratio: 1)
    world.step(dt: dt)
    #expect(world.windows[0].plow != nil)
    for _ in 0..<6 {
        window.frame.y -= speed * dt
        world.sync([window])
        world.step(dt: dt)
    }
    return world
}

@Test func aQuickLiftThrowsTheSnowUpAndItFallsBack() {
    var world = moved(upAt: 1200)
    #expect(!world.lumps.isEmpty && world.lumps.allSatisfy { $0.velocity.y < 0 })
    var top: Float = 800
    for _ in 0..<90 {
        world.step(dt: dt)
        top = min(top, world.lumps.map(\.position.y).min() ?? 800)
    }
    #expect(top < 300, "rose only to \(top)")       // well above the window's new top, 380
    #expect(world.lumps.allSatisfy { $0.velocity.y > 0 })
}

@Test func aQuickLiftThrowsThePlowOffTheScreen() throws {
    var world = moved(upAt: 1200)
    #expect(world.windows[0].plow == nil)
    let thrown = try #require(world.thrownPlow)
    var top = thrown.position.y, last = thrown
    for _ in 0..<(5 * 60) {
        world.step(dt: dt)
        guard let plow = world.thrownPlow else { break }
        top = min(top, plow.position.y)
        last = plow
    }
    #expect(top < thrown.position.y - 100)
    #expect(last.angle != thrown.angle && last.position.y > 700)
    #expect(world.thrownPlow == nil)
}

@Test func aQuickDropStillThrowsNothingUp() {
    let world = moved(upAt: -1600)
    #expect(world.thrownPlow == nil && world.lumps.allSatisfy { $0.velocity.y >= 0 })
}

import Testing
@testable import SnowCore

private func snowy(_ windows: [WindowSnapshot]) -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 9)
    world.spawnsSnow = false
    world.plows = false
    world.flakes = []
    world.sync(windows)
    return world
}

private let main = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 400, w: 300, h: 200))

@Test func sweepRemovesOnlyUnderCursor() {
    var world = snowy([main])
    world.windows[0].pile.fill(ratio: 1)
    let before = world.windows[0].pile.h
    world.sweep(at: SIMD2(450, 395), dx: 10)
    let after = world.windows[0].pile.h
    #expect(after[75] < before[75])
    #expect(after.prefix(30) == before.prefix(30) && after.suffix(30) == before.suffix(30))
    #expect(!world.flakes.isEmpty)
}

@Test func sweepIgnoresHiddenSnow() {
    var world = snowy([main, WindowSnapshot(id: 2, frame: Rect(x: 250, y: 380, w: 400, h: 100))])
    world.windows[0].pile.fill(ratio: 1)
    let before = world.windows[0].pile.h
    world.sweep(at: SIMD2(450, 395), dx: 10)
    #expect(world.windows[0].pile.h == before)
}

@Test func blowClearsWindows() {
    var world = snowy([main])
    world.windows[0].pile.fill(ratio: 1)
    let before = world.windows[0].pile.mass
    world.blow()
    for _ in 0..<180 { world.step(dt: 1 / 60) }
    #expect(world.windows[0].pile.mass < 0.1 * before)
}

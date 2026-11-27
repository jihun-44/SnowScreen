import Testing
@testable import SnowCore

private func run(_ world: inout SnowWorld, seconds: Int) {
    for _ in 0..<(seconds * 60) { world.step(dt: 1 / 60) }
}

private func world(windows: [WindowSnapshot], seed: UInt64 = 11) -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: seed)
    world.sync(windows)
    return world
}

private let single = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 500, w: 300, h: 100))

@Test func twelvePercentAreFront() {
    var rng = SplitMix64(seed: 5)
    let front = (0..<100_000).filter { _ in Flake.grain(rng: &rng).isFront }.count
    #expect((0.11...0.13).contains(Double(front) / 100_000))
}

@Test func snowEntersOnlyFromTheSide() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 1)
    #expect(world.flakes.isEmpty)
    var newcomersOnScreen = 0
    for _ in 0..<1800 {
        let before = world.flakes.count
        world.spawn(dt: 1 / 60)
        newcomersOnScreen += world.flakes.dropFirst(before).filter { $0.position.x >= 0 || $0.position.y < 0 }.count
        world.moveFlakes(dt: 1 / 60)
        world.time += 1 / 60
    }
    #expect(newcomersOnScreen == 0)
    #expect(world.flakes.contains { $0.position.x > 500 })   // the wind carries them across
}

@Test func onlyALightSnowfall() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 2)
    run(&world, seconds: 60)
    #expect((100...350).contains(world.flakes.count), "\(world.flakes.count)")
}

@Test func frontFlakesNeverPile() {
    var world = world(windows: [single])
    world.spawnsSnow = false
    world.flakes = (0..<200).map { i in
        var flake = Flake.grain(rng: &world.rng)
        flake.z = 0.9
        flake.position = SIMD2(310 + Float(i), 470)
        return flake
    }
    run(&world, seconds: 20)
    #expect(world.windows[0].pile.mass == 0)
}

@Test func hiddenTopCatchesNothing() {
    let back = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 500, w: 200, h: 100))
    let front = WindowSnapshot(id: 2, frame: Rect(x: 280, y: 480, w: 240, h: 100))
    var world = world(windows: [back, front])
    run(&world, seconds: 60)
    #expect(world.windows[0].pile.mass == 0)
    #expect(world.windows[1].pile.mass > 0)
}

@Test func piledSnowStaysThin() {
    var world = world(windows: [single])
    run(&world, seconds: 180)
    let pile = world.windows[0].pile
    #expect(pile.h.indices.allSatisfy { pile.h[$0] <= pile.cap[$0] * 1.3 + 4 })
    #expect(pile.h.max()! <= 14)
    #expect(pile.mass > 0)
}

@Test func offscreenFlakesAreRemoved() {
    var world = world(windows: [single])
    run(&world, seconds: 60)
    #expect(world.flakes.count <= 7000)
    #expect(world.flakes.count > 100)
    #expect(world.flakes.allSatisfy { (-80...1080).contains($0.position.x) && $0.position.y < 800 })
}

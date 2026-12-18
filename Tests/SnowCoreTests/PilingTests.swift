import Testing
@testable import SnowCore

private let upper = WindowSnapshot(id: 2, frame: Rect(x: 300, y: 300, w: 200, h: 100))
private let lower = WindowSnapshot(id: 1, frame: Rect(x: 200, y: 600, w: 400, h: 100))

private func run(_ world: inout SnowWorld, seconds: Int) {
    for _ in 0..<(seconds * 60) { world.step(dt: 1 / 60) }
}

private func world() -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 6)
    world.sync([lower, upper])
    return world
}

private func mass(_ world: SnowWorld) -> Float { world.windows.reduce(0) { $0 + $1.pile.mass } }

@Test func nothingPilesWhenTurnedOff() {
    var scene = world()
    scene.pilesSnow = false
    run(&scene, seconds: 60)
    #expect(mass(scene) == 0)
    #expect(scene.flakes.allSatisfy { $0.ride == nil })
}

@Test func turningOffClearsLyingSnowAndSnowInFlight() {
    var scene = world()
    for i in scene.windows.indices { scene.windows[i].pile.fill(ratio: 1) }
    scene.crumble(window: 1, velocity: .zero, spread: 0.2)
    scene.pilesSnow = false
    #expect(mass(scene) == 0 && scene.lumps.isEmpty)
    run(&scene, seconds: 5)
    #expect(mass(scene) == 0)
}

@Test func turningOffAlsoClearsWindowsThatAreAway() {
    var scene = world()
    for i in scene.windows.indices { scene.windows[i].pile.fill(ratio: 1) }
    scene.sync([], spaceChanged: true)
    scene.pilesSnow = false
    scene.sync([lower, upper], spaceChanged: true)
    #expect(mass(scene) == 0)
}

@Test func turningBackOnPilesAgain() {
    var scene = world()
    scene.pilesSnow = false
    run(&scene, seconds: 5)
    scene.pilesSnow = true
    run(&scene, seconds: 60)
    #expect(mass(scene) > 0)
}

// what pours off an edge is taken out grain by grain, so a grain must put the same back
@Test func aGrainAddsAsMuchAsItTakesAway() {
    var rng = SplitMix64(seed: 1)
    var pile = Pile(width: 200, depth: Snow.depth, rng: &rng)
    pile.deposit(column: 50)
    #expect(abs(pile.mass - Snow.grainMass) < 0.01)
    #expect(Snow.grainMass > 5)
}

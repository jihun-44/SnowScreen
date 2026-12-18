import Testing
@testable import SnowCore

private let dt: Float = 1 / 60

private func quietWorld() -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 7)
    world.spawnsSnow = false
    world.plows = false
    world.flakes = []
    return world
}

private func run(_ world: inout SnowWorld, steps: Int) {
    for _ in 0..<steps { world.step(dt: dt) }
}

/// One full window dragged sideways; returns the share of its snow that left.
private func lostAfterDrag(speed: Float, seconds: Float) -> Float {
    var world = quietWorld()
    var window = WindowSnapshot(id: 1, frame: Rect(x: 10, y: 400, w: 213, h: 200))
    world.sync([window])
    world.windows[0].pile.fill(ratio: 1)
    run(&world, steps: 120)
    let before = world.windows[0].pile.mass
    for _ in 0..<Int((seconds * 60).rounded()) {
        window.frame.x += speed * dt
        world.sync([window])
        world.step(dt: dt)
    }
    run(&world, steps: 60)
    return 1 - world.windows[0].pile.mass / before
}

@Test func stillWindowLosesNothing() {
    #expect(lostAfterDrag(speed: 0, seconds: 1) < 0.01)
}

@Test func slowDragShedsALittle() {
    let lost = lostAfterDrag(speed: 60, seconds: 1)
    #expect((0.01...0.12).contains(lost), "lost \(lost)")
}

@Test func anOrdinaryDragKeepsMostOfItsSnow() {
    for speed: Float in [300, 600, -600] {
        let lost = lostAfterDrag(speed: speed, seconds: 0.35)
        #expect((0.03...0.40).contains(lost), "lost \(lost) at \(speed)")
    }
}

@Test func fastDragShedsMore() {
    let lost = lostAfterDrag(speed: 1400, seconds: 0.35)
    #expect((0.45...0.75).contains(lost), "lost \(lost)")
}

@Test func aYankDropsItAll() {
    for speed: Float in [2000, -2000] {
        let lost = lostAfterDrag(speed: speed, seconds: 0.2)
        #expect(lost >= 0.9, "lost \(lost) at \(speed)")
    }
}

/// Moves a full window straight up or down; returns the share of its snow that left.
private func lostAfterLift(speed: Float) -> Float {
    var world = quietWorld()
    var window = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 600, w: 213, h: 100))
    world.sync([window])
    world.windows[0].pile.fill(ratio: 1)
    run(&world, steps: 120)
    let before = world.windows[0].pile.mass
    for _ in 0..<24 {
        window.frame.y -= speed * dt
        world.sync([window])
        world.step(dt: dt)
    }
    run(&world, steps: 60)
    return 1 - world.windows[0].pile.mass / before
}

// Going up, snow that lags shows inside the window, so it lets go sooner than sideways.
@Test func liftingAWindowQuicklyDropsItsSnow() {
    #expect(lostAfterLift(speed: 1100) >= 0.9)
    #expect(lostAfterLift(speed: 700) < 0.4)
}

@Test func theSideLeftBehindShedsTheMost() {
    for speed: Float in [400, -400] {
        var world = quietWorld()
        var window = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 400, w: 300, h: 200))
        world.sync([window])
        world.windows[0].pile.fill(ratio: 1)
        run(&world, steps: 120)
        var behind = Set<Int>(), ahead = Set<Int>()
        for _ in 0..<30 {
            window.frame.x += speed * dt
            world.sync([window])
            world.step(dt: dt)
            // grains are told apart by their own random phase, which stays with them
            for grain in world.flakes where grain.ride != nil {
                let trailing = grain.ride!.direction == (speed > 0 ? -1 : 1)
                if trailing { behind.insert(Int(grain.phase * 100_000)) }
                else { ahead.insert(Int(grain.phase * 100_000)) }
            }
        }
        #expect(behind.count >= 10 && behind.count >= ahead.count * 3,
                "\(behind.count) behind, \(ahead.count) ahead at \(speed)")
    }
}

@Test func anUnevenStepDoesNotShakeSlowSnowOff() {
    var world = quietWorld()
    var window = WindowSnapshot(id: 1, frame: Rect(x: 10, y: 400, w: 213, h: 200))
    world.sync([window])
    world.windows[0].pile.fill(ratio: 1)
    run(&world, steps: 120)
    let before = world.windows[0].pile.mass
    // 150 pt/s, seen as a double step every other frame
    for frame in 0..<60 {
        if frame % 2 == 0 { window.frame.x += 300 * dt }
        world.sync([window])
        world.step(dt: dt)
    }
    run(&world, steps: 60)
    #expect(world.windows[0].pile.mass > 0.7 * before)
}

@Test func grainsRidingAWindowLetGoWithTheRest() {
    var world = quietWorld()
    var window = WindowSnapshot(id: 1, frame: Rect(x: 100, y: 400, w: 400, h: 200))
    world.sync([window])
    var grain = Flake.grain(rng: &world.rng)
    grain.ride = Flake.Ride(window: 1, at: 200, speed: 0, direction: 1, time: 6)
    grain.position = SIMD2(300, 399)
    world.flakes = [grain]
    for _ in 0..<6 {
        window.frame.x += 2000 * dt
        world.sync([window])
        world.step(dt: dt)
    }
    #expect(world.flakes.allSatisfy { $0.ride == nil })
}

@Test func flingDropsAlmostAll() {
    let lost = lostAfterDrag(speed: 2200, seconds: 0.15)
    #expect(lost >= 0.90, "lost \(lost)")
}

@Test func snowStaysFiniteAndNonNegative() {
    var world = quietWorld()
    var window = WindowSnapshot(id: 1, frame: Rect(x: 300, y: 400, w: 213, h: 200))
    world.sync([window])
    world.windows[0].pile.fill(ratio: 1)
    for turn in 0..<20 {
        for _ in 0..<12 {
            window.frame.x += (turn % 2 == 0 ? 2000 : -2000) * dt
            world.sync([window])
            world.step(dt: dt)
        }
    }
    #expect(world.windows[0].pile.h.allSatisfy { $0.isFinite && $0 >= 0 })
}

@Test func crumbledSnowLandsBelow() {
    var world = quietWorld()
    let lower = WindowSnapshot(id: 1, frame: Rect(x: 200, y: 600, w: 400, h: 100))
    let upper = WindowSnapshot(id: 2, frame: Rect(x: 300, y: 300, w: 200, h: 100))
    world.sync([lower, upper])
    world.windows[1].pile.fill(ratio: 1)
    let dropped = world.windows[1].pile.mass
    world.crumble(window: 1, velocity: .zero, spread: 0.2)
    world.windows.remove(at: 1)
    run(&world, steps: 240)
    #expect(world.windows[0].pile.mass >= 0.85 * dropped, "gained \(world.windows[0].pile.mass) of \(dropped)")
}

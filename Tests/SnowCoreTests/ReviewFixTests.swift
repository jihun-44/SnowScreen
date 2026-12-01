import Testing
@testable import SnowCore

private let dt: Float = 1 / 30

private func snowy(_ windows: [WindowSnapshot]) -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 12)
    world.spawnsSnow = false
    world.plows = false
    world.flakes = []
    world.sync(windows)
    for i in world.windows.indices { world.windows[i].pile.fill(ratio: 1) }
    for _ in 0..<60 { world.step(dt: dt) }
    return world
}

private func snap(_ id: UInt32, x: Float = 100) -> WindowSnapshot {
    WindowSnapshot(id: id, frame: Rect(x: x, y: 400, w: 400, h: 200))
}

/// A window that moves by itself (no mouse button), read the way the app reads it.
private func lostMovingByItself(speed: Float) -> Float {
    var world = snowy([snap(1)])
    var polling = WindowPolling()
    let before = world.windows[0].pile.mass
    var x: Float = 100
    for frame in 0..<90 {
        let now = 100 + Double(frame) / 30
        // starts just after a read, so the one that notices it has 0.2s of unseen motion
        if frame >= 7, frame < 37 { x += speed * dt }
        if polling.shouldRead(at: now, mouseDown: false),
           world.sync([snap(1, x: x)], afterGap: polling.isStale) {
            polling.noteMovement(at: now)
        }
        world.step(dt: dt)
    }
    return 1 - world.windows[0].pile.mass / before
}

@Test func aWindowMovingByItselfShedsLikeADrag() {
    let gentle = lostMovingByItself(speed: 200), brisk = lostMovingByItself(speed: 400)
    #expect(gentle > 0.01 && gentle < 0.15, "lost \(gentle)")
    #expect(brisk >= 0.9, "lost \(brisk)")
}

@Test func aBigJumpIsStillAThrowAfterAGap() {
    var world = snowy([snap(1, x: 0)])
    let before = world.windows[0].pile.mass
    world.sync([snap(1, x: 600)], afterGap: true)
    for _ in 0..<90 { world.step(dt: dt) }
    #expect(world.windows[0].pile.mass < 0.1 * before)
}

@Test func syncSaysWhetherAWindowMoved() {
    var world = snowy([snap(1)])
    #expect(world.sync([snap(1)]) == false)
    #expect(world.sync([snap(1, x: 110)]) == true)
}

@Test func spaceNewsArrivingJustAfterTheWindowLeftKeepsItsSnow() {
    var world = snowy([snap(1)])
    let mass = world.windows[0].pile.mass
    world.sync([])                               // the list changes first
    for _ in 0..<3 { world.step(dt: dt) }
    world.sync([], spaceChanged: true)           // the notification follows 0.1s later
    for _ in 0..<30 { world.step(dt: dt) }
    #expect(world.lumps.isEmpty)
    world.sync([snap(1)], spaceChanged: true)
    #expect(world.windows[0].pile.mass == mass)
}

@Test func aClosedWindowStillDropsItsSnowShortly() {
    var world = snowy([snap(1)])
    world.sync([])
    world.sync([])
    for _ in 0..<12 { world.step(dt: dt) }       // 0.4s
    #expect(!world.lumps.isEmpty)
    #expect(world.windows.isEmpty)
}

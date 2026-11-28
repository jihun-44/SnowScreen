import Testing
@testable import SnowCore

@Test func idleFramesAreTwentyASecondAndMovingOnesSixty() {
    #expect(Pace.framesPerSecond(quick: false) == 20)
    #expect(Pace.framesPerSecond(quick: true) == 60)
    #expect(Pace.step(elapsed: 1.0 / 20) == 0.05)          // slow frames must not slow the snow down
    #expect(Pace.step(elapsed: 3) == 0.05)
    #expect(Pace.step(elapsed: 0) == 0.001)
}

@Test func nobodyThereAfterFiveQuietMinutes() {
    #expect(!Pace.isAway(secondsSinceInput: 299))
    #expect(Pace.isAway(secondsSinceInput: 300))
}

@Test func snowStaysThinAndStillAtTwentyFrames() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 11)
    world.sync([WindowSnapshot(id: 1, frame: Rect(x: 300, y: 500, w: 300, h: 100))])
    for _ in 0..<(180 * 20) { world.step(dt: 0.05) }
    let pile = world.windows[0].pile
    #expect(pile.h.indices.allSatisfy { pile.h[$0].isFinite && pile.h[$0] <= pile.cap[$0] * 1.3 + 4 })
    #expect(pile.mass > 0 && pile.h.max()! <= 14)
    #expect(world.lumps.isEmpty)
}

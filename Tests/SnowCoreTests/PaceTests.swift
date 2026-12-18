import Testing
@testable import SnowCore

@Test func idleFramesAreThirtyASecondAndMovingOnesSixty() {
    #expect(Pace.framesPerSecond(quick: false) == 30)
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

@Test func nothingIsDrawnWhileTheDesktopIsSwitching() {
    #expect(Pace.isSwitching(secondsSinceSpaceChange: 0))
    #expect(Pace.isSwitching(secondsSinceSpaceChange: -0.01))   // a frame stamped just before the notice
    #expect(!Pace.isSwitching(secondsSinceSpaceChange: 0.4))
    #expect(!Pace.isSwitching(secondsSinceSpaceChange: .infinity))
}

@Test func aSlidingDesktopIsToldFromAMovedWindow() {
    func windows(_ xs: [Float]) -> [WindowSnapshot] {
        xs.enumerated().map { WindowSnapshot(id: UInt32($0.offset + 1), frame: Rect(x: $0.element, y: 100, w: 200, h: 150)) }
    }
    #expect(WindowList.isSliding(from: windows([16, 47, 193]), to: windows([-90, -59, 87]), screenWidth: 1280))
    #expect(!WindowList.isSliding(from: windows([16, 47, 193]), to: windows([16, 47, 400]), screenWidth: 1280))
    #expect(!WindowList.isSliding(from: windows([16, 47]), to: windows([20, 51]), screenWidth: 1280))       // too little
    #expect(!WindowList.isSliding(from: windows([16, 47]), to: windows([300, 100]), screenWidth: 1280))     // not together
    #expect(!WindowList.isSliding(from: windows([16]), to: windows([-90]), screenWidth: 1280))              // one small window
    let full = { (x: Float) in [WindowSnapshot(id: 9, frame: Rect(x: x, y: 29, w: 1280, h: 803))] }
    #expect(WindowList.isSliding(from: full(5271), to: full(5186), screenWidth: 1280))
}

@Test func aCoveredScreenWaitsBeforeSnowingAgain() {
    #expect(Pace.isStillCovered(secondsSinceCovered: 0.3))     // a swipe away has only just begun
    #expect(!Pace.isStillCovered(secondsSinceCovered: 0.7))
}

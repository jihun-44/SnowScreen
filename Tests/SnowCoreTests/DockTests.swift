import Testing
@testable import SnowCore

@Test func theDockIsASurfaceInTheMiddleOfTheBottom() throws {
    let dock = try #require(Dock.surface(screen: SIMD2(1280, 832), reserved: 54, tile: 34, tiles: 20, separators: 1))
    #expect(dock.id == Dock.id && dock.frame.y > 832 - 54 - 1 && dock.frame.y < 832 - 40)
    #expect(abs(dock.frame.x + dock.frame.w / 2 - 640) < 1)
    #expect(dock.frame.w > 20 * 34 && dock.frame.w < 1280)
}

@Test func aHiddenOrSideDockIsNotOne() {
    #expect(Dock.surface(screen: SIMD2(1280, 832), reserved: 4, tile: 34, tiles: 20, separators: 1) == nil)
}

@Test func snowGathersOnTheDockButNoPlowDrivesThere() {
    var world = SnowWorld(width: 1280, height: 832, topInset: 29, seed: 1)
    world.sync([Dock.surface(screen: SIMD2(1280, 832), reserved: 54, tile: 34, tiles: 20, separators: 1)!])
    var plowed = false
    for _ in 0..<(30 * 600) { world.step(dt: 1 / 30); if world.windows[0].plow != nil { plowed = true } }
    #expect(world.windows[0].pile.mass > 100 && !plowed)
}

@Test func theWidthMatchesADockThatWasMeasured() throws {
    // 20 icons of 34 pt and one divider were 741 pt wide on screen
    let dock = try #require(Dock.surface(screen: SIMD2(1280, 832), reserved: 54, tile: 34, tiles: 20, separators: 1))
    #expect(dock.frame.w == 741)
}

@Test func snowAlsoGathersOnTheFloorUnderTheDock() {
    var world = SnowWorld(width: 1280, height: 832, topInset: 29, seed: 1)
    world.sync([Dock.surface(screen: SIMD2(1280, 832), reserved: 54, tile: 34, tiles: 20, separators: 1)!,
                Dock.floor(screen: SIMD2(1280, 832))])
    var plowed = false
    for _ in 0..<(30 * 600) {
        world.step(dt: 1 / 30)
        if world.windows[1].plow != nil { plowed = true }
    }
    let floor = world.windows[1]
    #expect(floor.frame.y == 830 && floor.frame.x < 0 && floor.frame.w > 1280)
    #expect(floor.pile.mass > 200 && !plowed)
}

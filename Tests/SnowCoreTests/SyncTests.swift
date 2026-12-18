import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func snap(_ id: UInt32, x: Float = 300, y: Float = 400, w: Float = 300, h: Float = 200) -> WindowSnapshot {
    WindowSnapshot(id: id, frame: Rect(x: x, y: y, w: w, h: h))
}

private func run(_ world: inout SnowWorld, steps: Int) {
    for _ in 0..<steps { world.step(dt: 1 / 60) }
}

/// Windows already full of snow, with nothing falling.
private func snowy(_ windows: [WindowSnapshot], topInset: Float = 0) -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: topInset, seed: 3)
    world.spawnsSnow = false
    world.plows = false
    world.flakes = []
    world.sync(windows)
    for i in world.windows.indices { world.windows[i].pile.fill(ratio: 1) }
    run(&world, steps: 120)
    return world
}

private func entry(id: Int, layer: Int = 0, alpha: Double = 1, pid: Int = 10, width: CGFloat = 400) -> NSDictionary {
    [kCGWindowNumber as String: id, kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha,
     kCGWindowOwnerPID as String: pid,
     kCGWindowBounds as String: CGRect(x: 10, y: 50, width: width, height: 300).dictionaryRepresentation]
        as [String: Any] as NSDictionary
}

@Test func parseKeepsOnlyNormalWindows() {
    let raw = [entry(id: 1), entry(id: 2, layer: 25), entry(id: 3, alpha: 0), entry(id: 4, width: 20),
               entry(id: 5, pid: 99), entry(id: 6)]
    let windows = WindowList.parse(raw, excludingPID: 99)
    #expect(windows.map(\.id) == [6, 1])
    #expect(windows[0].frame == Rect(x: 10, y: 50, w: 400, h: 300))
}

@Test func oneClosedWindowDropsItsSnow() {
    var world = snowy([snap(1, x: 0), snap(2, x: 500)])
    world.sync([snap(1, x: 0)])
    run(&world, steps: 18)
    #expect(world.lumps.count > 0)
    #expect(world.windows.map(\.id) == [1])
}

@Test func manyVanishingWindowsAreRestored() {
    let all = [snap(1, x: 0, w: 200), snap(2, x: 300, w: 200), snap(3, x: 600, w: 200)]
    var world = snowy(all)
    let masses = world.windows.map(\.pile.mass)
    world.sync([])
    #expect(world.lumps.isEmpty && world.windows.isEmpty)
    world.sync(all)
    #expect(world.windows.map(\.pile.mass) == masses)
}

@Test func spaceChangeKeepsSnow() {
    var world = snowy([snap(1)])
    let mass = world.windows[0].pile.mass
    world.sync([], spaceChanged: true)
    #expect(world.lumps.isEmpty)
    world.sync([snap(1)], spaceChanged: true)
    #expect(world.windows[0].pile.mass == mass)
}

@Test func resizeIsNotAJolt() {
    var world = snowy([snap(1)])
    world.sync([snap(1, x: 450, w: 150)])
    run(&world, steps: 1)
    #expect(world.lumps.isEmpty)
    #expect(world.windows[0].pile.h.count == 75)
}

@Test func teleportDropsTheCap() {
    var world = snowy([snap(1, x: 0, w: 150)])
    let before = world.windows[0].pile.mass
    world.sync([snap(1, x: 800, w: 150)])
    run(&world, steps: 180)
    #expect(world.windows[0].pile.mass < 0.1 * before)
}

@Test func settleAbsorbsAJumpAfterPause() {
    var world = snowy([snap(1, x: 0, w: 150), snap(2, x: 400, w: 150)])
    let before = world.windows[0].pile.mass
    world.settle()
    world.sync([snap(1, x: 800, w: 150)])   // one moved far, one closed while we were away
    run(&world, steps: 1)
    #expect(world.lumps.isEmpty)
    #expect(abs(world.windows[0].pile.mass - before) < 0.01 * before)
}

@Test func windowUnderMenuBarGetsNoSnow() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 25, seed: 4)
    world.sync([snap(1, y: 25, w: 900)])
    run(&world, steps: 3600)
    #expect(world.windows[0].pile.mass == 0)
}

@Test func movingUnderTheMenuBarDropsSnowOnce() {
    var world = snowy([snap(1, y: 60)], topInset: 25)
    world.sync([snap(1, y: 25)])
    #expect(world.lumps.count > 0)
    let count = world.lumps.count
    world.sync([snap(1, y: 25)])
    #expect(world.lumps.count == count && world.windows[0].pile.mass == 0)
}

@Test func oddFramesDoNotCrash() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 5)
    for step in 0..<600 {
        let width: Float = step % 2 == 0 ? 80 : 2000
        world.sync([snap(1, x: -500, w: width), snap(2, x: 990, w: width), snap(3, y: 900, w: width)])
        run(&world, steps: 1)
    }
    #expect(world.windows.allSatisfy { $0.pile.h.allSatisfy(\.isFinite) })
}

@Test func fullScreenIsDetected() {
    let screen = Rect(x: 0, y: 0, w: 1000, h: 800)
    #expect(WindowList.hasFullScreen([snap(1, x: 0, y: 0, w: 1000, h: 800)], screen: screen))
    // on a notched Mac a full-screen app starts under the menu bar and runs to the very bottom
    #expect(WindowList.hasFullScreen([snap(1, x: 0, y: 25, w: 1000, h: 775)], screen: screen, topInset: 25))
    // a maximised window stops above the Dock
    #expect(!WindowList.hasFullScreen([snap(1, x: 0, y: 25, w: 1000, h: 700)], screen: screen, topInset: 25))
    #expect(!WindowList.hasFullScreen([snap(1, x: 0, y: 60, w: 1000, h: 740)], screen: screen, topInset: 25))
}

@Test func chromeFullScreenInPiecesIsDetected() {
    // what a 1280×832 notched Mac really listed while Chrome was full screen
    let screen = Rect(x: 0, y: 0, w: 1280, h: 832)
    let chrome = [snap(1, x: 0, y: 29, w: 1280, h: 41), snap(2, x: 0, y: 70, w: 1280, h: 81),
                  snap(3, x: 0, y: 29, w: 1280, h: 158), snap(4, x: 0, y: 151, w: 1280, h: 681)]
    #expect(WindowList.hasFullScreen(chrome, screen: screen, topInset: 29))
    #expect(!WindowList.hasFullScreen([chrome[0], chrome[3]], screen: screen, topInset: 29))     // a gap between
    #expect(!WindowList.hasFullScreen(Array(chrome.prefix(3)), screen: screen, topInset: 29))    // stops short
    let halves = [snap(1, x: 0, y: 29, w: 640, h: 803), snap(2, x: 640, y: 29, w: 640, h: 803)]
    #expect(!WindowList.hasFullScreen(halves, screen: screen, topInset: 29))
}

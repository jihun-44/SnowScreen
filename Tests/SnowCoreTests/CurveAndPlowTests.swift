import Testing
@testable import SnowCore

private let frame = Rect(x: 300, y: 500, w: 300, h: 100)

private func world(fill: Float) -> SnowWorld {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 21)
    world.spawnsSnow = false
    world.flakes = []
    world.sync([WindowSnapshot(id: 1, frame: frame)])
    world.windows[0].pile.fill(ratio: fill)
    return world
}

private func run(_ world: inout SnowWorld, seconds: Float) {
    for _ in 0..<Int(seconds * 30) { world.step(dt: 1 / 30) }
}

@Test func theSurfaceDropsAroundTheRoundedCorners() {
    #expect(SnowWindow.drop(at: 150, width: 300) == 0)
    #expect(SnowWindow.drop(at: 16, width: 300) == 0)
    #expect(SnowWindow.drop(at: 0, width: 300) == 16 && SnowWindow.drop(at: 300, width: 300) == 16)
    #expect(abs(SnowWindow.drop(at: 2, width: 300) - SnowWindow.drop(at: 298, width: 300)) < 0.001)
}

@Test func pouringSnowSlidesDownTheCorner() {
    var scene = world(fill: 1)
    scene.plows = false
    var seenOnCurve = false
    for _ in 0..<90 {
        scene.step(dt: 1 / 30)
        seenOnCurve = seenOnCurve || scene.flakes.contains {
            $0.ride != nil && $0.position.y > frame.y + 2 && $0.position.x >= frame.x && $0.position.x <= frame.x + frame.w
        }
    }
    #expect(seenOnCurve)
}

@Test func aFullWindowGetsAPlowThatSendsTheSnowOverOneSide() {
    var scene = world(fill: 1)
    let before = scene.windows[0].pile.mass
    scene.step(dt: 1 / 30)
    let direction = scene.windows[0].plow!.direction
    run(&scene, seconds: 2)
    let middle = scene.windows[0].plow!.at
    let behind = direction > 0 ? scene.windows[0].pile.h.prefix(Int(middle / 2) - 20)
                               : scene.windows[0].pile.h.suffix(Int((frame.w - middle) / 2) - 20)
    #expect(behind.allSatisfy { $0 < 0.5 })
    run(&scene, seconds: 10)
    #expect(scene.windows[0].plow == nil)
    #expect(scene.windows[0].pile.mass < 0.2 * before)
}

@Test func thePlowComesForDeepSnowOnlyAndAsOftenAsItGetsDeep() {
    var thin = world(fill: 0.4)
    run(&thin, seconds: 3)
    #expect(thin.windows[0].plow == nil)
    var full = world(fill: 1)
    run(&full, seconds: 12)
    #expect(full.windows[0].plow == nil)       // job done, and nothing deep to clear
    full.windows[0].pile.fill(ratio: 1)
    run(&full, seconds: 0.5)
    #expect(full.windows[0].plow != nil)       // deep again: it comes again, no timetable
}

@Test func hiddenOrNarrowTopsGetNoPlow() {
    var scene = world(fill: 1)
    scene.sync([WindowSnapshot(id: 1, frame: frame),
                WindowSnapshot(id: 2, frame: Rect(x: 280, y: 450, w: 340, h: 100))])
    run(&scene, seconds: 1)
    #expect(scene.windows[0].plow == nil)
    var narrow = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 3)
    narrow.sync([WindowSnapshot(id: 1, frame: Rect(x: 100, y: 400, w: 100, h: 80))])
    narrow.windows[0].pile.fill(ratio: 1)
    run(&narrow, seconds: 1)
    #expect(narrow.windows[0].plow == nil)
}

@Test(arguments: SnowAmount.allCases, [Float(300), 600])
func atEveryAmountThePlowComesOnlyOnceTheSnowIsDeep(amount: SnowAmount, width: Float) {
    var scene = SnowWorld(width: 1280, height: 832, topInset: 29, seed: 4, amount: amount)
    scene.sync([WindowSnapshot(id: 1, frame: Rect(x: 300, y: 400, w: width, h: 300))])
    var fillBefore: Float = 0
    var arrived = false
    for _ in 0..<(20 * 60 * 30) where !arrived {
        let pile = scene.windows[0].pile
        fillBefore = pile.mass / pile.cap.reduce(0, +)
        scene.step(dt: 1 / 30)
        arrived = scene.windows[0].plow != nil
    }
    #expect(arrived && fillBefore >= 0.69, "\(amount) \(width): arrived \(arrived) at \(fillBefore)")
}

@Test func theBottomOfAScreenCanBeTheOnlyPlaceThePlowClears() {
    // the iPad: a surface along the bottom, wider than the screen so its corners stay out of sight
    let bottom = WindowSnapshot.bottomSurface(width: 1000, height: 800)
    #expect(bottom.frame.x < -SnowWindow.corner && bottom.frame.x + bottom.frame.w > 1000 + SnowWindow.corner)
    var scene = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 5)
    scene.plowOnly = bottom.id
    scene.sync([bottom, WindowSnapshot(id: 1, frame: Rect(x: 300, y: 300, w: 300, h: 100))])
    scene.windows[1].pile.fill(ratio: 1)
    for _ in 0..<30 { scene.step(dt: 1 / 30) }
    #expect(scene.windows.allSatisfy { $0.plow == nil })        // a deep card brings nothing
    scene.windows[0].pile.fill(ratio: 1)
    scene.step(dt: 1 / 30)
    #expect(scene.windows[0].plow != nil)
    for _ in 0..<(30 * 30) { scene.step(dt: 1 / 30) }
    #expect(scene.windows[0].plow == nil)
    #expect(scene.windows[0].pile.mass < 0.25 * scene.windows[0].pile.cap.reduce(0, +))
}

@Test func fallingSnowSettlesAlongTheBottom() {
    var scene = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 6)
    scene.sync([.bottomSurface(width: 1000, height: 800)])
    for _ in 0..<(60 * 30) { scene.step(dt: 1 / 30) }
    #expect(scene.windows[0].pile.mass > 100)
}

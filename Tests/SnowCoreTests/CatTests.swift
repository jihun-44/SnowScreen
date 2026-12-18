import Testing
@testable import SnowCore

private let ground: Float = 700
private let far = SIMD2<Float>(0, 0)

private func run(_ cat: inout Cat, _ holiday: inout Holiday, seconds: Float, cursor: SIMD2<Float> = far,
                 each: (Cat) -> Void = { _ in }) {
    for _ in 0..<Int(seconds * 30) {
        holiday.step(dt: 1 / 30, width: 1000, height: 800, ground: ground)
        cat.step(dt: 1 / 30, width: 1000, ground: ground, cursor: cursor, holiday: &holiday)
        each(cat)
    }
}

@Test func theCatSitsOnTheDockAndWatchesTheCursor() {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    run(&cat, &holiday, seconds: 0.1, cursor: SIMD2(1000, ground - 30))
    #expect(cat.look.position.y + Cat.size.y / 2 == ground)
    #expect(cat.look.eyes.x > 0 && !cat.isMoving)
    run(&cat, &holiday, seconds: 0.1, cursor: SIMD2(0, ground - 30))
    #expect(cat.look.eyes.x < 0)
}

@Test func nowAndThenItRunsAndRollsButMostlySits() {
    var cat = Cat(width: 1000, seed: 2), holiday = Holiday(seed: 2)
    var frames: Set<Cat.Frame> = [], moving = 0, total = 0
    run(&cat, &holiday, seconds: 170) { cat in    // before the first visitor
        frames.insert(cat.look.frame)
        total += 1
        if cat.isMoving { moving += 1 }
        #expect(cat.look.position.x >= 0 && cat.look.position.x <= 1000)
    }
    #expect(frames.isSuperset(of: [.sit, .blink, .crouch, .run1, .run6, .roll]))
    #expect(Float(moving) / Float(total) < 0.25)   // moving costs CPU
}

@Test func itStealsTheSnowmansHead() {
    var cat = Cat(width: 1000, seed: 3), holiday = Holiday(seed: 3)
    var played = false
    run(&cat, &holiday, seconds: 400) { if $0.look.frame == .play { played = true } }
    #expect(played)
}

@Test func aStolenHeadStaysStolen() {
    var holiday = Holiday(seed: 4)
    while !holiday.visitors.contains(where: { $0.kind == .snowman }) {
        holiday.step(dt: 0.1, width: 1000, height: 800, ground: ground)
    }
    let first = holiday.takeHead(), second = holiday.takeHead()
    #expect(first && !second)
}

@Test func whileTheSnowRestsTheSittingCatHardlyChanges() {
    var cat = Cat(width: 1000, seed: 5), holiday = Holiday(seed: 5)
    var looks: [Cat.Look] = []
    for i in 0..<30 {   // 6 s at 5 fps, the cursor wandering about on one side
        cat.step(dt: 0.2, width: 1000, ground: ground, cursor: SIMD2(100 + Float(i) * 5, 100 + Float(i) * 2),
                 holiday: &holiday, calm: true)
        if looks.last != cat.look { looks.append(cat.look) }
    }
    #expect(looks.count == 1)
}

@Test func itCrouchesThenPicksUpSpeed() {
    var cat = Cat(width: 1000, seed: 2), holiday = Holiday(seed: 2)
    var frames: [Cat.Frame] = [], xs: [Float] = []
    run(&cat, &holiday, seconds: 40) { if $0.isMoving { frames.append($0.look.frame); xs.append($0.look.position.x) } }
    #expect(frames.first == .crouch)
    let moved = zip(xs.dropFirst(), xs).map { abs($0 - $1) }.filter { $0 > 0 }
    #expect(moved.count > 10 && moved[0] < 2 && moved.max()! > 5)
}

private let perch = Rect(x: 250, y: 650, w: 500, h: 46)

private func feet(_ cat: Cat) -> Float { cat.look.position.y + Cat.size.y / 2 }

@Test func theCatJumpsOntoTheDockAndDownToTheFloor() {
    var levels: Set<Float> = []
    for seed: UInt64 in 1...6 {
    var cat = Cat(width: 1000, seed: seed), holiday = Holiday(seed: seed)
    var last: SIMD2<Float>?
    for _ in 0..<(170 * 30) {
        cat.step(dt: 1 / 30, width: 1000, ground: ground, perch: perch, cursor: far, holiday: &holiday)
        if let last { #expect(abs(cat.look.position.y - last.y) < 15 && abs(cat.look.position.x - last.x) < 15) }
        last = cat.look.position
        guard !cat.isMoving else { continue }
        // at rest it is either well on the Dock or well clear of it
        let x = cat.look.position.x
        if feet(cat) == perch.y { #expect(x >= 280 && x <= 720) }
        else { #expect(x <= 220 || x >= 780) }
        levels.insert(feet(cat))
    }
    }
    #expect(levels == [perch.y, ground])
}

@Test func theCatComesDownWhenTheDockHides() {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    cat.step(dt: 1 / 30, width: 1000, ground: ground, perch: perch, cursor: far, holiday: &holiday)
    #expect(feet(cat) == perch.y)            // it starts above the Dock
    for _ in 0..<30 { cat.step(dt: 1 / 30, width: 1000, ground: ground, cursor: far, holiday: &holiday) }
    #expect(feet(cat) == ground)
}

@Test func itPeeksFromTheEdgeAndPlaysInTheSnow() {
    var frames: Set<Cat.Frame> = [], kicks = 0
    for seed: UInt64 in 1...4 {
        var cat = Cat(width: 1000, seed: seed), holiday = Holiday(seed: seed)
        run(&cat, &holiday, seconds: 170) { cat in
            frames.insert(cat.look.frame)
            if cat.kick != nil { kicks += 1 }
            if cat.look.frame == .peek {
                let x = cat.look.position.x
                #expect(x == Cat.size.x / 2 || x == 1000 - Cat.size.x / 2)
                #expect(cat.look.facing == (x < 500 ? 1 : -1))
            }
        }
    }
    #expect(frames.isSuperset(of: [.peek, .peek2, .paw, .dig, .shake]))
    #expect(kicks > 10)
}

@Test func itSwipesAtACursorThatComesClose() {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    run(&cat, &holiday, seconds: 2)
    let near = cat.look.position + SIMD2(-30, -20)
    run(&cat, &holiday, seconds: 0.2, cursor: near)
    #expect(cat.look.frame == .swipe && cat.look.facing == -1)
    run(&cat, &holiday, seconds: 3, cursor: near)
    #expect(cat.look.frame != .swipe)        // once, not for as long as the cursor stays
}

@Test func itCreepsUpOnTheSnowman() {
    var cat = Cat(width: 1000, seed: 3), holiday = Holiday(seed: 3)
    var frames: Set<Cat.Frame> = []
    run(&cat, &holiday, seconds: 400) { frames.insert($0.look.frame) }
    #expect(frames.isSuperset(of: [.walk1, .walk2, .play]))
}

@Test func aJumpShowsItsOwnPictures() {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    cat.step(dt: 1 / 30, width: 1000, ground: ground, perch: perch, cursor: far, holiday: &holiday)
    var frames: [Cat.Frame] = []
    for _ in 0..<30 {
        cat.step(dt: 1 / 30, width: 1000, ground: ground, cursor: far, holiday: &holiday)
        if frames.last != cat.look.frame { frames.append(cat.look.frame) }
    }
    #expect(frames.starts(with: [.ready, .leap, .fly, .land]))
}

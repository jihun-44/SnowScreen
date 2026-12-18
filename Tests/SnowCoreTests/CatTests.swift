import Foundation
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

@Test func theCatStartsOutSitting() {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    run(&cat, &holiday, seconds: 0.1, cursor: SIMD2(1000, ground - 30))
    #expect(cat.look.position.y + Cat.size.y / 2 == ground)
    #expect(!cat.isMoving)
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
    #expect(frames.isSuperset(of: [.sit, .blink, .rise1, .rise8, .run1, .run8, .roll1, .roll3]))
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
    #expect(looks.count <= 3 && Set(looks.map(\.frame)) == [.sit])    // only its eyes, a point at a time
}

@Test func itCrouchesThenPicksUpSpeed() {
    var cat = Cat(width: 1000, seed: 2), holiday = Holiday(seed: 2)
    var frames: [Cat.Frame] = [], xs: [Float] = []
    run(&cat, &holiday, seconds: 40) { if $0.isMoving { frames.append($0.look.frame); xs.append($0.look.position.x) } }
    #expect(frames.first == .rise1)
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
    #expect(frames.isSuperset(of: [.peek, .peek2, .peek3, .peek4, .paw, .paw2, .dig, .dig2, .shake, .shake2]))
    #expect(kicks > 10)
}

/// A sitting cat, and a spot just up and to the left of it that a cursor can come to.
private func sittingCat() -> (Cat, Holiday, SIMD2<Float>) {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    run(&cat, &holiday, seconds: 2)
    return (cat, holiday, cat.look.position + SIMD2(-70, -60))
}

private let hanging = Set(Cat.Frame.allCases.filter { $0.rawValue.hasPrefix("swing") } + [.hang3])

private func pawTip(_ look: Cat.Look) -> SIMD2<Float> {
    let p = Cat.paw(look.frame) * SIMD2(look.facing, 1), s = sin(look.angle), c = cos(look.angle)
    return look.position + SIMD2(p.x * c - p.y * s, p.x * s + p.y * c)
}

@Test func itLeapsAtACursorThatComesCloseAndHangsFromIt() {
    var (cat, holiday, near) = sittingCat()
    var frames: [Cat.Frame] = []
    run(&cat, &holiday, seconds: 2, cursor: near) { if frames.last != $0.look.frame { frames.append($0.look.frame) } }
    #expect(frames.contains(.ready2) && frames.contains(.soar) && hanging.contains(frames.last!))
    let off = pawTip(cat.look) - near
    #expect(abs(off.x) < 1 && abs(off.y) < 1 && cat.isMoving)
}

@Test func theHangingCatFollowsTheCursorSwinging() {
    var (cat, holiday, cursor) = sittingCat()
    run(&cat, &holiday, seconds: 1.5, cursor: cursor)
    for _ in 0..<30 {
        cursor.x += 6
        run(&cat, &holiday, seconds: 1 / 30, cursor: cursor)
    }
    let off = pawTip(cat.look) - cursor
    #expect(hanging.contains(cat.look.frame) && abs(off.x) < 1 && abs(off.y) < 1)
    #expect([.swing2, .swing3].contains(cat.look.frame))       // the legs trail behind
    var angles: [Float] = []
    run(&cat, &holiday, seconds: 2, cursor: cursor) { angles.append($0.look.angle) }
    #expect(cat.look.frame == .swing1)                        // left be, it sways a little, step by step
    #expect(zip(angles.suffix(30), angles.suffix(29)).allSatisfy { abs($0 - $1) < 0.02 })
    #expect(angles.suffix(45).max()! - angles.suffix(45).min()! > 0.1)
}

@Test func hardShakingGetsItOffButOneFlickDoesNot() {
    var (cat, holiday, near) = sittingCat()
    run(&cat, &holiday, seconds: 1.5, cursor: near)
    run(&cat, &holiday, seconds: 1, cursor: near + SIMD2(-200, 0))
    #expect(hanging.contains(cat.look.frame))
    var frames: Set<Cat.Frame> = [], last = cat.look.position.y
    for i in 0..<75 {          // half a second of shaking, then left be
        let x: Float = i < 15 && i % 2 == 1 ? -200 : 0
        run(&cat, &holiday, seconds: 1 / 30, cursor: near + SIMD2(x, 0)) {
            frames.insert($0.look.frame)
            #expect($0.look.position.y - last < 30)    // falls, not teleports
            last = $0.look.position.y
        }
    }
    #expect(frames.isSuperset(of: [.fall2, .swipe]))   // it hangs low: its legs are out at once
    #expect(feet(cat) == ground && cat.look.angle == 0)
}

@Test func itLetsGoInTimeAndDoesNotPesterAgain() {
    var (cat, holiday, near) = sittingCat()
    run(&cat, &holiday, seconds: 18, cursor: near)
    #expect(!hanging.contains(cat.look.frame) && feet(cat) == ground)
    run(&cat, &holiday, seconds: 2)                          // the cursor goes and comes back too soon
    run(&cat, &holiday, seconds: 1, cursor: near) { #expect(!hanging.contains($0.look.frame)) }
}

@Test func itCannotReachHighNorLeapWhileResting() {
    var (cat, holiday, near) = sittingCat()
    run(&cat, &holiday, seconds: 1, cursor: near + SIMD2(0, -200)) { #expect([.sit, .half, .blink].contains($0.look.frame)) }
    for _ in 0..<30 {
        cat.step(dt: 0.2, width: 1000, ground: ground, cursor: near, holiday: &holiday, calm: true)
        #expect(![.ready2, .soar, .swing1].contains(cat.look.frame))
    }
    (cat, holiday, near) = sittingCat()
    run(&cat, &holiday, seconds: 1.5, cursor: near)
    for i in 1...40 { run(&cat, &holiday, seconds: 1 / 30, cursor: near - SIMD2(0, Float(i) * 15)) }
    #expect(!hanging.contains(cat.look.frame))                // dragged too high, it drops off
}

@Test func strokingItMakesItRoll() {
    var (cat, holiday, _) = sittingCat()
    let belly = cat.look.position
    for i in 0..<60 {
        run(&cat, &holiday, seconds: 1 / 30, cursor: belly + SIMD2(Float(abs(i % 16 - 8)) * 4 - 16, 0))
    }
    #expect(cat.look.frame.rawValue.hasPrefix("roll"))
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
    #expect(frames.starts(with: [.ready, .ready2, .leap, .soar, .fly, .drop, .land, .land2]))
}

@Test func itsLegsKeepPaceWithTheGround() {
    var cat = Cat(width: 1000, seed: 2), holiday = Holiday(seed: 2)
    var held: [(frame: Cat.Frame, moved: Float)] = [], last: Float = 0
    run(&cat, &holiday, seconds: 170) { cat in
        let moved = abs(cat.look.position.x - last)
        last = cat.look.position.x
        if held.last?.frame == cat.look.frame { held[held.count - 1].moved += moved }
        else { held.append((cat.look.frame, moved)) }
    }
    let isRun = { (frame: Cat.Frame) in frame.rawValue.hasPrefix("run") }
    // a picture between two other running pictures, at any speed, covers the same ground
    let inner = held.indices.dropFirst().dropLast().filter {
        isRun(held[$0 - 1].frame) && isRun(held[$0].frame) && isRun(held[$0 + 1].frame)
    }
    #expect(inner.count > 10)
    for i in inner { #expect(held[i].moved > 5 && held[i].moved < 17.1) }
}

@Test func itNeverChangesSpeedAllAtOnce() {
    var cat = Cat(width: 1000, seed: 3), holiday = Holiday(seed: 3)
    run(&cat, &holiday, seconds: 0.1)
    var last = cat.look.position.x, speed: Float = 0, worst: Float = 0, shook = 0
    run(&cat, &holiday, seconds: 400) { cat in
        let moved = abs(cat.look.position.x - last)     // pt per step
        shook = [.shake, .shake2].contains(cat.look.frame) ? 2 : shook - 1     // it shivers on purpose
        if shook <= 0 { worst = max(worst, abs(moved - speed)) }
        (last, speed) = (cat.look.position.x, moved)
    }
    #expect(worst < 2.1)
}

@Test func afterARunItSitsDownTheWayItGotUp() {
    var cat = Cat(width: 1000, seed: 2), holiday = Holiday(seed: 2)
    var frames: [Cat.Frame] = []
    run(&cat, &holiday, seconds: 60) { if frames.last != $0.look.frame { frames.append($0.look.frame) } }
    let ran = frames.firstIndex { $0.rawValue.hasPrefix("run") }!
    let after = frames[ran...].drop { $0.rawValue.hasPrefix("run") }
    #expect(after.first == .rise8 && after.prefix(8).contains(.rise1))
}

@Test func theSwayNeverSnapsAsADragDiesAway() {
    var (cat, holiday, cursor) = sittingCat()
    run(&cat, &holiday, seconds: 1.5, cursor: cursor)
    var last = cat.look.angle, steps: [Float] = [], frames: [Cat.Frame] = []
    for i in 0..<120 {
        if i < 30 { cursor.x += 6 }
        run(&cat, &holiday, seconds: 1 / 30, cursor: cursor)
        steps.append(abs(cat.look.angle - last))
        last = cat.look.angle
        if frames.last != cat.look.frame { frames.append(cat.look.frame) }
    }
    #expect(steps.max()! < 0.05)
    #expect(frames.count <= 8)       // no picture flickering to and fro
}

@Test func itRunsOnFromADockJumpAndGivesAtLandingAndDigging() {
    var ran = 0, landed: Float = 0, dug: Float = 0
    for seed: UInt64 in 1...6 {
        var cat = Cat(width: 1000, seed: seed), holiday = Holiday(seed: seed)
        var jumped = false, x: Float = 0, after = 0
        for _ in 0..<(170 * 30) {
            cat.step(dt: 1 / 30, width: 1000, ground: ground, perch: perch, cursor: far, holiday: &holiday)
            let frame = cat.look.frame
            if frame == .land || frame == .land2 { jumped = true; landed = max(landed, cat.look.squash) }
            else if jumped, String(describing: frame).hasPrefix("run") {
                after += 1
                if after == 2 {       // the first only turns from landing to running
                    if abs(cat.look.position.x - x) > 3 { ran += 1 }
                    (jumped, after) = (false, 0)
                }
            } else if frame == .dig { dug = max(dug, cat.look.squash) }
            else { (jumped, after) = (false, 0) }
            x = cat.look.position.x
        }
    }
    #expect(ran > 0)
    #expect(landed > 0.05)
    #expect(dug > 0.03)
}

@Test func itsPupilsFollowTheCursorWhileItSits() {
    var cat = Cat(width: 1000, seed: 1), holiday = Holiday(seed: 1)
    func eyes(toward cursor: SIMD2<Float>) -> SIMD2<Float> {
        run(&cat, &holiday, seconds: 0.1, cursor: cursor)
        return cat.look.eyes
    }
    let at = SIMD2<Float>(700, ground - 40)
    #expect(eyes(toward: at + SIMD2(400, 0)).x > 2 && eyes(toward: at - SIMD2(400, 0)).x < -2)
    #expect(eyes(toward: at - SIMD2(0, 400)).y < -1.5)
    let slightly = eyes(toward: at - SIMD2(60, 300))
    #expect(slightly.x < 0 && slightly.x > -2)       // by degrees, not left or right only
}

import Testing
@testable import SnowCore

private func run(_ holiday: inout Holiday, seconds: Float) {
    for _ in 0..<Int(seconds * 30) { holiday.step(dt: 1 / 30, width: 1280, height: 832, ground: 780) }
}

/// When each visit of a kind begins, in seconds, over `hours` hours.
private func arrivals(_ kind: Holiday.Visitor.Kind, hours: Int) -> [Float] {
    var holiday = Holiday(seed: 1)
    var times: [Float] = []
    var present = false
    for frame in 0..<(30 * 3600 * hours) {
        holiday.step(dt: 1 / 30, width: 1280, height: 832, ground: 780)
        let now = holiday.visitors.contains { $0.kind == kind }
        if now, !present { times.append(Float(frame) / 30) }
        present = now
    }
    return times
}

@Test func visitsAreRareTreats() {
    let sleigh = arrivals(.sleigh, hours: 3), snowman = arrivals(.snowman, hours: 3)
    #expect(sleigh.count >= 5 && (175...185).contains(sleigh[0]))
    #expect(zip(sleigh, sleigh.dropFirst()).allSatisfy { (1195...1805).contains($1 - $0) })   // 20–30 minutes
    #expect(snowman.count >= 6 && (355...365).contains(snowman[0]))
    #expect(zip(snowman, snowman.dropFirst()).allSatisfy { (895...1505).contains($1 - $0) })  // 15–25 minutes
}

@Test func sleighCrossesTheUpperSkyAndLeaves() {
    var holiday = Holiday(seed: 2)
    run(&holiday, seconds: 181)
    let sleigh = holiday.visitors.first { $0.kind == .sleigh }!
    #expect(sleigh.position.y > 50 && sleigh.position.y < 300)
    run(&holiday, seconds: 12)
    #expect(!holiday.visitors.contains { $0.kind == .sleigh })
}

@Test func snowmanWalksOnTheDock() {
    var holiday = Holiday(seed: 3)
    run(&holiday, seconds: 365)
    let snowman = holiday.visitors.first { $0.kind == .snowman }!
    let feet = snowman.position.y + snowman.size.y / 2
    #expect(feet <= 780 && feet > 776)
}

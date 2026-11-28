import Testing
@testable import SnowCore

private func run(_ holiday: inout Holiday, seconds: Float) {
    for _ in 0..<Int(seconds * 30) { holiday.step(dt: 1 / 30, width: 1280, height: 832, ground: 780) }
}

@Test func sleighComesSoonThenAboutEveryFiveMinutes() {
    var holiday = Holiday(seed: 1)
    var arrivals: [Float] = []
    var present = false
    for frame in 0..<(30 * 900) {
        holiday.step(dt: 1 / 30, width: 1280, height: 832, ground: 780)
        let now = holiday.visitors.contains { $0.kind == .sleigh }
        if now, !present { arrivals.append(Float(frame) / 30) }
        present = now
    }
    #expect(arrivals.count >= 3 && arrivals[0] < 10)
    #expect(zip(arrivals, arrivals.dropFirst()).allSatisfy { (239...362).contains($1 - $0) })
}

@Test func sleighCrossesTheUpperSkyAndLeaves() {
    var holiday = Holiday(seed: 2)
    run(&holiday, seconds: 9)
    let sleigh = holiday.visitors.first { $0.kind == .sleigh }!
    #expect(sleigh.position.y > 50 && sleigh.position.y < 300)
    run(&holiday, seconds: 12)
    #expect(!holiday.visitors.contains { $0.kind == .sleigh })
}

@Test func snowmanWalksOnTheDock() {
    var holiday = Holiday(seed: 3)
    run(&holiday, seconds: 30)
    let snowman = holiday.visitors.first { $0.kind == .snowman }!
    let feet = snowman.position.y + snowman.size.y / 2
    #expect(feet <= 780 && feet > 776)
}

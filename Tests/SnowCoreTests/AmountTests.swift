import Testing
@testable import SnowCore

private func airborne(_ world: SnowWorld) -> Int { world.flakes.filter { !$0.isLoose }.count }

private func run(_ world: inout SnowWorld, seconds: Int) {
    for _ in 0..<(seconds * 60) { world.step(dt: 1 / 60) }
}

@Test func eachAmountStartsWithItsOwnSnowfall() {
    let counts = SnowAmount.allCases.map {
        airborne(SnowWorld(width: 1000, height: 800, topInset: 0, seed: 1, amount: $0))
    }
    #expect(counts == [250, 600, 1500])
}

@Test func turningItDownShowsAtOnce() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 1, amount: .heavy)
    world.amount = .light
    #expect(airborne(world) == 250)
}

@Test func turningItUpFillsFromTheTop() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 1, amount: .light)
    world.amount = .heavy
    #expect(airborne(world) == 250)          // nothing pops up in mid-air
    run(&world, seconds: 60)
    #expect((900...1500).contains(airborne(world)), "\(airborne(world))")
}

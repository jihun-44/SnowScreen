import Testing
@testable import SnowCore

@Test func depositStaysUnderCap() {
    var rng = SplitMix64(seed: 1)
    var pile = Pile(width: 200, depth: 12, rng: &rng)
    for _ in 0..<20_000 { pile.deposit(column: Int.random(in: 0..<pile.h.count, using: &rng)) }
    #expect(pile.h.indices.allSatisfy { pile.h[$0] >= 0 && pile.h[$0] <= pile.cap[$0] })
    #expect(pile.mass > 0)
}

@Test func slumpKeepsMassAndSoftensSteps() {
    var rng = SplitMix64(seed: 2)
    var pile = Pile(width: 200, depth: 12, rng: &rng)
    pile.h[50] = 100
    pile.slump(from: 0, to: pile.h.count - 1, passes: 200)
    #expect(abs(pile.mass - 100) < 0.01)
    let steps = zip(pile.h, pile.h.dropFirst()).map { abs($0 - $1) }
    #expect(steps.max()! <= 1.7)
}

@Test(arguments: [Float(0), 1, 3, 5, 9])
func narrowPilesDoNotCrash(width: Float) {
    var rng = SplitMix64(seed: 3)
    var pile = Pile(width: width, depth: 12, rng: &rng)
    pile.deposit(column: 0)
    pile.slump(from: 0, to: pile.h.count - 1, passes: 3)
    pile.fill(ratio: 1)
    pile.resize(width: 300, depth: 12, rng: &rng)
    #expect(pile.h.count == 150 && pile.cap.count == 150)
    pile.resize(width: width, depth: 12, rng: &rng)
    #expect(pile.h.count == Int(width / Pile.column))
}

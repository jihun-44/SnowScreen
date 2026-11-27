import Testing
@testable import SnowCore

private func reads(_ polling: inout WindowPolling, from: Double, seconds: Double, mouseDown: Bool) -> Int {
    var count = 0
    for frame in 0..<Int(seconds * 60) where polling.shouldRead(at: from + Double(frame) / 60, mouseDown: mouseDown) {
        count += 1
    }
    return count
}

@Test func idleScreenIsReadFiveTimesASecond() {
    var polling = WindowPolling()
    let count = reads(&polling, from: 100, seconds: 1, mouseDown: false)
    #expect((4...6).contains(count))
}

@Test func aMovingWindowIsReadEveryFrame() {
    var polling = WindowPolling()
    var count = 0
    for frame in 0..<60 {
        let now = 100 + Double(frame) / 60
        if polling.shouldRead(at: now, mouseDown: true) {
            count += 1
            polling.noteMovement(at: now)
        }
    }
    #expect(count == 60)
}

@Test func holdingTheMouseStillFallsBackAfterHalfASecond() {
    var polling = WindowPolling()
    let first = reads(&polling, from: 100, seconds: 0.5, mouseDown: true)
    let held = reads(&polling, from: 101, seconds: 1, mouseDown: true)
    #expect(first == 30)
    #expect(held <= 6)
}

@Test func staysQuickForHalfASecondAfterTheLastMovement() {
    var polling = WindowPolling()
    polling.noteMovement(at: 101)
    let justAfter = reads(&polling, from: 101, seconds: 0.4, mouseDown: false)
    let later = reads(&polling, from: 102, seconds: 1, mouseDown: false)
    #expect(justAfter == 24)
    #expect(later <= 6)
}

@Test func forcedReadHappensAtOnce() {
    var polling = WindowPolling()
    _ = polling.shouldRead(at: 100, mouseDown: false)
    polling.force()
    let read = polling.shouldRead(at: 100.001, mouseDown: false)
    #expect(read)
}

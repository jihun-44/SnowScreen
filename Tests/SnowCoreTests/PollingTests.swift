import Testing
@testable import SnowCore

private func reads(_ polling: inout WindowPolling, from: Double, seconds: Double, mouseDown: Bool) -> Int {
    var count = 0
    for frame in 0..<Int(seconds * 60) where polling.shouldRead(at: from + Double(frame) / 60, mouseDown: mouseDown) {
        count += 1
    }
    return count
}

@Test func idleScreenIsReadTenTimesASecond() {
    var polling = WindowPolling()
    let count = reads(&polling, from: 100, seconds: 1, mouseDown: false)
    #expect((9...11).contains(count))
}

@Test func draggingIsReadEveryFrame() {
    var polling = WindowPolling()
    let count = reads(&polling, from: 100, seconds: 1, mouseDown: true)
    #expect(count == 60)
}

@Test func staysQuickForHalfASecondAfterRelease() {
    var polling = WindowPolling()
    _ = reads(&polling, from: 100, seconds: 1, mouseDown: true)
    let justAfter = reads(&polling, from: 101, seconds: 0.4, mouseDown: false)
    let later = reads(&polling, from: 102, seconds: 1, mouseDown: false)
    #expect(justAfter == 24)
    #expect(later <= 11)
}

@Test func forcedReadHappensAtOnce() {
    var polling = WindowPolling()
    _ = polling.shouldRead(at: 100, mouseDown: false)
    polling.force()
    let read = polling.shouldRead(at: 100.001, mouseDown: false)
    #expect(read)
}

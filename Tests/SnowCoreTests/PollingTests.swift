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
    #expect((14...16).contains(first))     // a click alone is looked into 30 times a second, not 60
    #expect(held <= 6)
}

@Test func aClickAloneDoesNotRaiseTheFrameRate() {
    var polling = WindowPolling()
    _ = polling.shouldRead(at: 100, mouseDown: true)
    #expect(!polling.isQuick(at: 100.01))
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

/// A fake system: one window being dragged among two, and a count of how it was looked at.
private struct Desk {
    var windows = [WindowSnapshot(id: 1, frame: Rect(x: 0, y: 100, w: 300, h: 200)),
                   WindowSnapshot(id: 2, frame: Rect(x: 400, y: 100, w: 300, h: 200))]
    var full = 0, partial = 0

    /// Runs `frames` frames at 60 fps, nudging window 2 before each one.
    mutating func drag(_ polling: inout WindowPolling, from start: Double, frames: Int, mouseDown: Bool = false) {
        for frame in 0..<frames {
            let now = start + Double(frame) / 60
            windows[1].frame.x += 3
            let seen = windows
            let result = polling.read(at: now, mouseDown: mouseDown,
                                      all: { full += 1; return seen },
                                      only: { ids in
                                          partial += 1
                                          return seen.reduce(into: [:]) { if ids.contains($1.id) { $0[$1.id] = $1.frame } }
                                      })
            if let result {
                #expect(result == seen)          // nothing the snow sees is out of date
                polling.noteMovement(at: now)
            }
        }
    }
}

@Test func aDraggedWindowIsMostlyReadByItself() {
    var polling = WindowPolling()
    var desk = Desk()
    desk.drag(&polling, from: 100, frames: 1)      // the first sight of the desk
    desk.drag(&polling, from: 100.2, frames: 60)
    #expect(desk.full + desk.partial == 61)        // still looked at every frame
    #expect((8...14).contains(desk.full))          // the whole list only about ten times a second
}

@Test func theWholeListIsReadAgainWhenTheMouseGoesDown() {
    var polling = WindowPolling()
    var desk = Desk()
    desk.drag(&polling, from: 100, frames: 1)
    desk.drag(&polling, from: 100.2, frames: 10)
    let full = desk.full
    desk.drag(&polling, from: 100.2 + 10.0 / 60, frames: 1, mouseDown: true)
    #expect(desk.full == full + 1)                 // a click may have changed which window is in front
}

@Test func aVanishedWindowSendsUsBackToTheWholeList() {
    var polling = WindowPolling()
    var desk = Desk()
    desk.drag(&polling, from: 100, frames: 1)
    desk.drag(&polling, from: 100.2, frames: 3)
    var full = 0
    let result = polling.read(at: 100.25, mouseDown: false, all: { full += 1; return [] }, only: { _ in [:] })
    #expect(result == [])
    #expect(full == 1)
}

@Test func aCrowdOfMovingWindowsIsReadAsAWhole() {
    var polling = WindowPolling()
    var windows = (1...5).map { WindowSnapshot(id: UInt32($0), frame: Rect(x: Float($0) * 100, y: 100, w: 90, h: 90)) }
    var partial = 0
    for frame in 0..<30 {
        let now = 100 + Double(frame) / 60
        for i in windows.indices { windows[i].frame.x += 2 }
        if polling.read(at: now, mouseDown: false, all: { windows }, only: { _ in partial += 1; return [:] }) != nil {
            polling.noteMovement(at: now)
        }
    }
    #expect(partial == 0)
}

#if os(macOS)
@Test func askingForOneWindowGivesTheListedFrame() {
    // uses whatever is on this Mac's screen; nothing to compare on an empty one
    guard let first = WindowList.current(excludingPID: -1).last else { return }
    #expect(WindowList.frames(of: [first.id]) == [first.id: first.frame])
}
#endif

import Testing
@testable import SnowCore

private let usable = Rect(x: 0, y: 25, w: 1000, h: 700)

private func snap(_ id: UInt32, _ x: Float, _ y: Float, _ w: Float, _ h: Float) -> WindowSnapshot {
    WindowSnapshot(id: id, frame: Rect(x: x, y: y, w: w, h: h))
}

private func covered(_ windows: [WindowSnapshot]) -> Bool {
    WindowList.hidesAllSnow(windows, usable: usable, topInset: 25)
}

@Test func aMaximisedWindowHidesTheSnow() {
    #expect(covered([snap(1, 0, 25, 1000, 700)]))
}

@Test func twoTiledHalvesHideTheSnow() {
    #expect(covered([snap(1, 0, 25, 500, 700), snap(2, 500, 25, 500, 700)]))
}

@Test func openDesktopShowsTheSnow() {
    #expect(!covered([]))
    #expect(!covered([snap(1, 100, 100, 400, 300)]))
    #expect(!covered([snap(1, 0, 25, 400, 700), snap(2, 600, 25, 400, 700)]))
}

@Test func aSmallWindowInFrontStillShowsItsSnow() {
    #expect(!covered([snap(1, 0, 25, 1000, 700), snap(2, 300, 300, 300, 200)]))
}

@Test func aSmallWindowBehindIsHidden() {
    #expect(covered([snap(2, 300, 300, 300, 200), snap(1, 0, 25, 1000, 700)]))
}

@Test func aFullScreenDesktopIsFollowedWhileItSlides() {
    let screen = Rect(x: 0, y: 0, w: 1000, h: 800)
    func offset(x: Float, w: Float = 1000) -> Float? {
        WindowList.fullScreenOffset([WindowSnapshot(id: 1, frame: Rect(x: x, y: 30, w: w, h: 770))],
                                    screen: screen, topInset: 30)
    }
    #expect(offset(x: 700) == 700)
    #expect(offset(x: -700) == -700)
    #expect(offset(x: 0) == 0)                   // arrived
    #expect(offset(x: 700, w: 300) == nil)       // an ordinary window
}

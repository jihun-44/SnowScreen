import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func entry(_ id: Int, _ owner: String, _ bounds: CGRect) -> NSDictionary {
    [kCGWindowNumber as String: id, kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0,
     kCGWindowOwnerPID as String: 10, kCGWindowOwnerName as String: owner,
     kCGWindowBounds as String: bounds.dictionaryRepresentation] as [String: Any] as NSDictionary
}

@Test func stageManagerThumbnailsHoldNoSnow() {
    // as listed on a real Mac: the system lays a window of its own exactly over each thumbnail
    let thumb = CGRect(x: -2, y: 370, width: 109, height: 121)
    let raw = [entry(332, "Claude", CGRect(x: 204, y: 29, width: 1059, height: 747)),
               entry(658, "WindowManager", thumb), entry(692, "Docker Desktop", thumb)]
    let windows = WindowList.parse(raw, excludingPID: 99)
    #expect(windows.first { $0.id == 332 }?.holdsSnow == true)
    #expect(windows.filter { $0.id != 332 }.map(\.holdsSnow) == [false, false])
}

@Test func snowNeverGathersOnAThumbnailAndFallsWhenAWindowBecomesOne() {
    var world = SnowWorld(width: 1280, height: 832, topInset: 29, seed: 8)
    let thumb = WindowSnapshot(id: 1, frame: Rect(x: 20, y: 370, w: 109, h: 121), holdsSnow: false)
    world.sync([thumb])
    for _ in 0..<(60 * 30) { world.step(dt: 1 / 30) }
    #expect(world.windows[0].pile.mass == 0)

    let open = Rect(x: 300, y: 300, w: 400, h: 300)
    world.sync([thumb, WindowSnapshot(id: 2, frame: open)])
    world.windows[1].pile.fill(ratio: 1)
    world.sync([thumb, WindowSnapshot(id: 2, frame: Rect(x: 20, y: 500, w: 109, h: 121), holdsSnow: false)])
    #expect(world.windows[1].pile.mass == 0 && !world.lumps.isEmpty)
}

@Test func thumbnailTopsDoNotKeepTheSnowFromResting() {
    let usable = Rect(x: 0, y: 29, w: 1000, h: 700)
    let windows = [WindowSnapshot(id: 1, frame: Rect(x: 0, y: 29, w: 1000, h: 700)),
                   WindowSnapshot(id: 2, frame: Rect(x: 10, y: 300, w: 109, h: 121), holdsSnow: false)]
    #expect(WindowList.hidesAllSnow(windows, usable: usable, topInset: 29))
}

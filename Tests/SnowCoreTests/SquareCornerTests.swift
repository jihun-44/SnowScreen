import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

private func entry(_ id: Int, pid: Int) -> NSDictionary {
    [kCGWindowNumber as String: id, kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0,
     kCGWindowOwnerPID as String: pid,
     kCGWindowBounds as String: CGRect(x: 100, y: 400, width: 300, height: 200).dictionaryRepresentation]
}

@Test func aSquareAppsWindowsGetSquareCorners() {
    let windows = WindowList.parse([entry(1, pid: 10), entry(2, pid: 11)], excludingPID: 99, squarePIDs: [11])
    #expect(windows.map(\.corner) == [0, SnowWindow.corner])   // back to front
}

@Test func snowLiesFlatToTheEdgeOfASquareWindow() {
    var world = SnowWorld(width: 1000, height: 800, topInset: 0, seed: 1)
    world.sync([WindowSnapshot(id: 1, frame: Rect(x: 100, y: 400, w: 300, h: 200), corner: 0)])
    #expect(world.windows[0].drop(at: 0) == 0)
}

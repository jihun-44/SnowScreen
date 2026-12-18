/// The Dock as a top that holds snow. The system tells only how much room it takes at the bottom, so its
/// width is worked out from what is in it.
public enum Dock {
    public static let id: UInt32 = 0xD0C0_0000
    public static let floorID: UInt32 = 0xD0C0_0001

    /// The very bottom of the screen, under the Dock. Its ends reach past the sides.
    public static func floor(screen: SIMD2<Float>) -> WindowSnapshot {
        // only 2 pt above the edge, so the heap stays below the Dock's icons
        WindowSnapshot(id: floorID, frame: Rect(x: -40, y: screen.y - 2, w: screen.x + 80, h: 2))
    }

    /// `reserved` is the strip the screen keeps free for it, `tile` the icon size set for it.
    /// nil when it is hidden or stands at a side.
    public static func surface(screen: SIMD2<Float>, reserved: Float, tile: Float, tiles: Int,
                               separators: Int) -> WindowSnapshot? {
        guard reserved > 20, tiles > 0 else { return nil }
        // shortcut: measured on one Mac; magnification and windows minimised into the Dock are not counted
        let width = min(screen.x - 8, Float(tiles) * (tile + 2) + Float(separators) * 15 + 6)
        let top = screen.y - reserved + 2
        return WindowSnapshot(id: id, frame: Rect(x: (screen.x - width) / 2, y: top, w: width, h: screen.y - top - 4),
                              corner: min(20, reserved * 0.38))
    }
}

/// Listing the windows is the costliest thing the app does, so it is done every frame only
/// while windows are actually moving, and 30 times a second just after the mouse button goes down.
public struct WindowPolling: Sendable {
    private var lastRead = -Double.infinity
    private var movedUntil = -Double.infinity
    private var clickedUntil = -Double.infinity
    private var wasDown = false
    private var lastFull = -Double.infinity
    private var seen: [WindowSnapshot] = []
    private var movers: Set<UInt32> = []     // the windows found moving during this quick spell

    /// Whether the latest read came after a gap, so motion since the one before went unseen.
    public private(set) var isStale = true

    public init() {}

    public mutating func force() { (lastRead, lastFull, movers) = (-.infinity, -.infinity, []) }

    /// A read found a window that had moved: keep reading every frame for a while.
    public mutating func noteMovement(at now: Double) { movedUntil = now + 0.5 }

    /// True while a window may be moving.
    public func isQuick(at now: Double) -> Bool { now < movedUntil }

    /// The windows as they are now, or nil if it is not time to look. `all` lists everything;
    /// `only` finds just the asked windows, which is enough for most frames of a drag.
    public mutating func read(at now: Double, mouseDown: Bool, all: () -> [WindowSnapshot],
                              only: ([UInt32]) -> [UInt32: Rect]) -> [WindowSnapshot]? {
        guard shouldRead(at: now, mouseDown: mouseDown) else { return nil }
        if !isQuick(at: now) { movers = [] }
        // the whole list still ten times a second, for windows that opened, closed or changed order
        if (1...3).contains(movers.count), now - lastFull < 0.099 {
            let frames = only(Array(movers))
            if frames.count == movers.count {
                for i in seen.indices { if let frame = frames[seen[i].id] { seen[i].frame = frame } }
                return seen
            }
        }
        let windows = all()
        let before = Dictionary(seen.map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
        for window in windows {
            if let old = before[window.id], old != window.frame { movers.insert(window.id) }
        }
        (seen, lastFull) = (windows, now)
        return windows
    }

    public mutating func shouldRead(at now: Double, mouseDown: Bool) -> Bool {
        // a click may bring another window to the front: look at everything
        if mouseDown, !wasDown { (clickedUntil, lastFull, movers) = (now + 0.5, -.infinity, []) }
        wasDown = mouseDown
        // most clicks move nothing: watch closely, but not at the pace of a drag
        let wait = isQuick(at: now) ? 0 : now < clickedUntil ? 0.032 : 0.199
        guard now - lastRead >= wait else { return false }
        isStale = now - lastRead > 0.05
        lastRead = now
        return true
    }
}

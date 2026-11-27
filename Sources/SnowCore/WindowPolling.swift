/// Listing the windows is the costliest thing the app does, so it is done every frame only
/// while windows are actually moving, and just after the mouse button goes down.
public struct WindowPolling: Sendable {
    private var lastRead = -Double.infinity
    private var quickUntil = -Double.infinity
    private var wasDown = false

    /// Whether the latest read came after a gap, so motion since the one before went unseen.
    public private(set) var isStale = true

    public init() {}

    public mutating func force() { lastRead = -.infinity }

    /// A read found a window that had moved: keep reading every frame for a while.
    public mutating func noteMovement(at now: Double) { quickUntil = now + 0.5 }

    /// True while a window may be moving.
    public func isQuick(at now: Double) -> Bool { now < quickUntil }

    public mutating func shouldRead(at now: Double, mouseDown: Bool) -> Bool {
        if mouseDown, !wasDown { quickUntil = now + 0.5 }
        wasDown = mouseDown
        guard now < quickUntil || now - lastRead >= 0.199 else { return false }
        isStale = now - lastRead > 0.05
        lastRead = now
        return true
    }
}

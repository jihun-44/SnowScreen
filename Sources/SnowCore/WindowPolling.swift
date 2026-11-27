/// Listing the windows is the costliest thing the app does, so it is done every frame only
/// while something can be dragging a window.
public struct WindowPolling: Sendable {
    private var lastRead = -Double.infinity
    private var quickUntil = -Double.infinity

    public init() {}

    public mutating func force() { lastRead = -.infinity }

    /// True while a window may be moving under the mouse.
    public func isQuick(at now: Double) -> Bool { now < quickUntil }

    public mutating func shouldRead(at now: Double, mouseDown: Bool) -> Bool {
        if mouseDown { quickUntil = now + 0.5 }
        guard now < quickUntil || now - lastRead >= 0.099 else { return false }
        lastRead = now
        return true
    }
}

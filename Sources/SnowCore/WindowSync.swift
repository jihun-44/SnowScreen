import CoreGraphics
import Foundation
#if os(macOS)
import AppKit
import os
#endif

public enum WindowList {
#if os(macOS)   // iPadOS has no list of other apps' windows
    /// `raw` is front to back, as CoreGraphics lists it; the result is back to front.
    /// Only number, layer, alpha, owner and bounds are read: never titles.
    /// The entries stay as the system made them: turning every one into a Swift dictionary costs more
    /// than the few values looked up here.
    public static func parse(_ raw: [NSDictionary], excludingPID: Int32,
                             squarePIDs: Set<Int32> = []) -> [WindowSnapshot] {
        // Stage Manager draws its side windows tilted, so their listed rectangle is mostly thin air.
        // It lays a window of its own exactly over each of them, which gives them away.
        let thumbnails = raw.compactMap { entry -> CGRect? in
            guard let owner = entry[kCGWindowOwnerName] as? NSString, owner.isEqual(to: "WindowManager")
            else { return nil }
            return bounds(of: entry)
        }
        return raw.reversed().compactMap { entry in
            // the layer first: it rules out the menu bar and everything else that is not a window
            guard entry[kCGWindowLayer] as? Int == 0,
                  let id = entry[kCGWindowNumber] as? Int,
                  let alpha = entry[kCGWindowAlpha] as? Double, alpha > 0.05,
                  let pid = entry[kCGWindowOwnerPID] as? Int, pid != Int(excludingPID),
                  let bounds = bounds(of: entry), bounds.width >= 80, bounds.height >= 40
            else { return nil }
            return WindowSnapshot(id: UInt32(id), frame: Rect(bounds), holdsSnow: !thumbnails.contains(bounds),
                                  corner: squarePIDs.contains(Int32(pid)) ? 0 : SnowWindow.corner)
        }
    }

    private static func bounds(of entry: NSDictionary) -> CGRect? {
        (entry[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    public static func current(excludingPID: Int32) -> [WindowSnapshot] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as NSArray? as? [NSDictionary] ?? []
        return parse(raw, excludingPID: excludingPID, squarePIDs: squarePIDs())
    }

    private static let squares = OSAllocatedUnfairLock(initialState: (at: -Double.infinity, pids: Set<Int32>()))

    /// The system does not tell how round a window is, so the square ones are known by their app.
    private static func squarePIDs() -> Set<Int32> {
        let now = ProcessInfo.processInfo.systemUptime
        return squares.withLock { known in
            // asking costs about as much as listing the windows, so only every other second
            if now - known.at >= 2 {
                let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Stickies")
                known = (now, Set(apps.map(\.processIdentifier)))
            }
            return known.pids
        }
    }

    /// Where these windows are now, far cheaper than listing everything. One that is gone is left out.
    public static func frames(of ids: [UInt32]) -> [UInt32: Rect] {
        // the system wants the numbers themselves in the array's pointer slots
        var slots = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let array = CFArrayCreate(nil, &slots, slots.count, nil),
              let raw = CGWindowListCreateDescriptionFromArray(array) as NSArray? as? [NSDictionary]
        else { return [:] }
        var frames: [UInt32: Rect] = [:]
        for entry in raw {
            if let id = entry[kCGWindowNumber] as? Int, let bounds = bounds(of: entry) {
                frames[UInt32(id)] = Rect(bounds)
            }
        }
        return frames
    }
#endif

    /// True when nothing would be seen: windows cover the whole usable area and no window top
    /// that can hold snow shows. `windows` is back to front.
    public static func hidesAllSnow(_ windows: [WindowSnapshot], usable: Rect, topInset: Float) -> Bool {
        func hidden(_ p: SIMD2<Float>, from index: Int) -> Bool {
            windows[index...].contains { $0.frame.contains(p) }
        }
        guard !windows.isEmpty else { return false }
        // inset by 12pt: tiled windows may keep a thin margin to the screen edge
        let inner = Rect(x: usable.x + 12, y: usable.y + 12, w: usable.w - 24, h: usable.h - 24)
        for column in 0...24 {
            for row in 0...16 {
                let point = SIMD2(inner.x + inner.w * Float(column) / 24, inner.y + inner.h * Float(row) / 16)
                if !hidden(point, from: 0) { return false }
            }
        }
        for (i, window) in windows.enumerated() where window.holdsSnow && window.frame.y > topInset + 1 {
            let left = max(window.frame.x, usable.x), right = min(window.frame.x + window.frame.w, usable.x + usable.w)
            for x in stride(from: left + 1, to: right, by: 20) where !hidden(SIMD2(x, window.frame.y - 1), from: i + 1) {
                return false
            }
        }
        return true
    }

    /// A desktop sliding away: the windows shift sideways together. macOS says the desktop changed only
    /// once the slide is over, and until then they would look thrown.
    public static func isSliding(from old: [WindowSnapshot], to new: [WindowSnapshot], screenWidth: Float) -> Bool {
        var before: [UInt32: Rect] = [:]
        for window in old { before[window.id] = window.frame }
        var shift: Float?, together = 0
        for window in new {
            guard let was = before[window.id] else { continue }
            let dx = window.frame.x - was.x
            guard abs(dx) > 40, abs(window.frame.y - was.y) < 2, window.frame.w == was.w else { return false }
            if let shift, abs(dx - shift) > 2 { return false }
            shift = dx
            together += window.frame.w >= screenWidth - 1 ? 2 : 1   // a screen-wide window is evidence enough
        }
        return together >= 2
    }

    /// How far to the side the nearest full-screen desktop stands: 0 once it is in place, more while
    /// it slides in or out, nil when none is on screen.
    public static func fullScreenOffset(_ windows: [WindowSnapshot], screen: Rect, topInset: Float = 0) -> Float? {
        windows.compactMap { window -> Float? in
            guard window.frame.w >= screen.w - 1,
                  hasFullScreen(windows, screen: Rect(x: window.frame.x, y: screen.y, w: screen.w, h: screen.h),
                                topInset: topInset)
            else { return nil }
            return window.frame.x - screen.x
        }.min { abs($0) < abs($1) }
    }

    /// Screen-wide windows that together run from the top (or just under the menu bar, as full-screen
    /// apps do on notched Macs) to the very bottom, over the Dock's place. Browsers split a full-screen
    /// window into tab bar, bookmark bar and page, so one window alone is not enough to look for.
    public static func hasFullScreen(_ windows: [WindowSnapshot], screen: Rect, topInset: Float = 0) -> Bool {
        // written out in steps: one chained expression is too much for the iPad compiler
        let left: Float = screen.x + 1, right: Float = screen.x + screen.w - 1
        var wide: [Rect] = []
        for window in windows where window.frame.x <= left {
            if window.frame.x + window.frame.w >= right { wide.append(window.frame) }
        }
        wide.sort { (a: Rect, b: Rect) -> Bool in a.y < b.y }
        var reach: Float = screen.y + topInset + 1   // how far down they cover without a gap
        for f in wide where f.y <= reach {
            let bottom: Float = f.y + f.h
            reach = max(reach, bottom)
        }
        let end: Float = screen.y + screen.h - 1
        return reach >= end
    }
}

#if os(macOS)
private extension Rect {
    init(_ r: CGRect) { self.init(x: Float(r.minX), y: Float(r.minY), w: Float(r.width), h: Float(r.height)) }
}
#endif

extension SnowWorld {
    private static let stashLimit = 100

    /// Take the next `sync` as it comes: after a pause nothing counts as a jolt or a closed window.
    public mutating func settle() { isSettling = true }

    /// Takes the latest window list (back to front) and says whether a known window moved.
    /// `afterGap`: some time passed unwatched, so a modest move is steady motion, not a jolt.
    @discardableResult
    public mutating func sync(_ snapshots: [WindowSnapshot], spaceChanged: Bool = false,
                              afterGap: Bool = false) -> Bool {
        let wanted = Set(snapshots.map(\.id))
        let gone = windows.filter { !wanted.contains($0.id) }
        if spaceChanged || isSettling {
            // a desktop switch or a pause: nothing was closed, keep the snow
            for window in closing.map(\.window) + gone { keep(window) }
            closing = []
        } else if gone.count == 1 {
            // probably closed or minimised, but news of a desktop switch can still be on its way
            closing.append((gone[0], time + 0.25))
        } else {
            for window in gone { keep(window) }
        }

        var moved = false
        var next: [SnowWindow] = []
        var newlyBare: [Int] = []
        for snapshot in snapshots {
            let frame = snapshot.frame, origin = SIMD2(frame.x, frame.y)
            var window: SnowWindow
            if let known = windows.first(where: { $0.id == snapshot.id }) {
                window = known
                if window.frame != frame { moved = true }
                if isSettling {
                    window.rest(at: origin)
                } else if afterGap {
                    // too far for steady motion stays a throw; anything less just loosens a little snow
                    let delta = origin - window.previous
                    let distance = (delta * delta).sum().squareRoot()
                    if distance < 200 {
                        window.creep(dx: delta.x, distance: distance)
                        window.previous = origin
                    }
                }
            } else if let k = closing.firstIndex(where: { $0.window.id == snapshot.id }) {
                window = closing.remove(at: k).window
                window.rest(at: origin)
            } else if let k = stash.firstIndex(where: { $0.id == snapshot.id }) {
                window = stash.remove(at: k)
                window.rest(at: origin)
            } else {
                let pile = Pile(width: frame.w, depth: Snow.depth, rng: &rng)
                window = SnowWindow(id: snapshot.id, frame: frame, pile: pile, previous: origin)
            }
            if window.frame.w != frame.w || window.frame.h != frame.h {
                if window.frame.w != frame.w { window.pile.resize(width: frame.w, depth: Snow.depth, rng: &rng) }
                window.rest(at: origin)
            }
            window.frame = frame
            let catchesNothing = frame.y <= topInset + 1 || !snapshot.holdsSnow
            if catchesNothing, !window.catchesNothing { newlyBare.append(next.count) }
            window.catchesNothing = catchesNothing
            window.corner = snapshot.corner
            next.append(window)
        }
        windows = next
        for i in newlyBare { crumble(window: i, velocity: .zero, spread: 0.35) }
        isSettling = false
        return moved
    }

    private mutating func keep(_ window: SnowWindow) {
        stash.removeAll { $0.id == window.id }
        stash.append(window)
        stash.removeFirst(max(0, stash.count - SnowWorld.stashLimit))
    }

    /// No desktop switch was announced in time: these windows really closed, so their snow falls.
    mutating func finishClosing() {
        let due = closing.filter { $0.deadline <= time }
        guard !due.isEmpty else { return }
        closing.removeAll { $0.deadline <= time }
        for entry in due {
            windows.append(entry.window)
            crumble(window: windows.count - 1, velocity: .zero, spread: 0.35)
            windows.removeLast()
        }
    }
}

extension SnowWindow {
    mutating func clearSnow() {
        for c in pile.h.indices { pile.h[c] = 0 }
        over = .zero
        plow = nil
    }

    /// Forgets any motion, as if the window had always been at `origin`.
    mutating func rest(at origin: SIMD2<Float>) {
        previous = origin
        velocity = .zero
        lastStep = .zero
        slideSpeed = 0
        slideOffset = 0
    }
}

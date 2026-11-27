import CoreGraphics
import Foundation

public enum WindowList {
    /// `raw` is front to back, as CoreGraphics lists it; the result is back to front.
    /// Only number, layer, alpha, owner and bounds are read: never titles.
    public static func parse(_ raw: [[String: Any]], excludingPID: Int32) -> [WindowSnapshot] {
        raw.reversed().compactMap { entry in
            guard let id = entry[kCGWindowNumber as String] as? Int,
                  entry[kCGWindowLayer as String] as? Int == 0,
                  let alpha = entry[kCGWindowAlpha as String] as? Double, alpha > 0.05,
                  let pid = entry[kCGWindowOwnerPID as String] as? Int, pid != Int(excludingPID),
                  let dictionary = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary),
                  bounds.width >= 80, bounds.height >= 40
            else { return nil }
            let frame = Rect(x: Float(bounds.minX), y: Float(bounds.minY),
                             w: Float(bounds.width), h: Float(bounds.height))
            return WindowSnapshot(id: UInt32(id), frame: frame)
        }
    }

    public static func current(excludingPID: Int32) -> [WindowSnapshot] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return parse(raw, excludingPID: excludingPID)
    }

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
        for (i, window) in windows.enumerated() where window.frame.y > topInset + 1 {
            let left = max(window.frame.x, usable.x), right = min(window.frame.x + window.frame.w, usable.x + usable.w)
            for x in stride(from: left + 1, to: right, by: 20) where !hidden(SIMD2(x, window.frame.y - 1), from: i + 1) {
                return false
            }
        }
        return true
    }

    public static func hasFullScreen(_ windows: [WindowSnapshot], screen: Rect) -> Bool {
        windows.contains { window in
            let f = window.frame
            return f.x <= screen.x + 1 && f.y <= screen.y + 1
                && f.x + f.w >= screen.x + screen.w - 1 && f.y + f.h >= screen.y + screen.h - 1
        }
    }
}

extension SnowWorld {
    private static let stashLimit = 100

    /// Take the next `sync` as it comes: after a pause nothing counts as a jolt or a closed window.
    public mutating func settle() { isSettling = true }

    public mutating func sync(_ snapshots: [WindowSnapshot], spaceChanged: Bool = false) {
        let wanted = Set(snapshots.map(\.id))
        let gone = windows.indices.filter { !wanted.contains(windows[$0].id) }
        // one window gone is a close or minimise; several at once is a desktop switch: keep their snow
        if gone.count == 1, !spaceChanged, !isSettling {
            crumble(window: gone[0], velocity: .zero, spread: 0.35)
        } else {
            for i in gone {
                stash.removeAll { $0.id == windows[i].id }
                stash.append(windows[i])
            }
            stash.removeFirst(max(0, stash.count - SnowWorld.stashLimit))
        }

        var next: [SnowWindow] = []
        var newlyUnderMenuBar: [Int] = []
        for snapshot in snapshots {
            let frame = snapshot.frame, origin = SIMD2(frame.x, frame.y)
            var window: SnowWindow
            if let known = windows.first(where: { $0.id == snapshot.id }) {
                window = known
                if isSettling { window.rest(at: origin) }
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
            let underMenuBar = frame.y <= topInset + 1
            if underMenuBar, !window.isUnderMenuBar { newlyUnderMenuBar.append(next.count) }
            window.isUnderMenuBar = underMenuBar
            next.append(window)
        }
        windows = next
        for i in newlyUnderMenuBar { crumble(window: i, velocity: .zero, spread: 0.35) }
        isSettling = false
    }
}

extension SnowWindow {
    mutating func clearSnow() {
        for c in pile.h.indices { pile.h[c] = 0 }
        over = .zero
    }

    /// Forgets any motion, as if the window had always been at `origin`.
    mutating func rest(at origin: SIMD2<Float>) {
        previous = origin
        velocity = .zero
        slideSpeed = 0
        slideOffset = 0
    }
}

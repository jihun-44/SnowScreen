import Foundation

enum Snow {
    static let depth: Float = 18          // tallest a window's snow gets, pt
    static let gravity: Float = 700
    static let maxFlakes = 7000
    static let slideReach: Float = 60     // grains landing this close to an edge slide off it, pt
    static let grainMass: Float = 5.8   // what one grain adds to a pile and takes from it
    // pt/s²: starts sliding / whole cap goes / dropped from under it
    static let slip: Float = 6000
    static let fling: Float = 32000
    static let lift: Float = 16000
    static let friction: Float = 800
    static let maxSlide: Float = 200
    // pt/s: a yank this fast takes all the snow off; ordinary drags only shed some. Upward it goes
    // sooner, because the screen shows snow about 25 ms late and lagging snow then sits inside the window
    static let letGo: Float = 1600
    static let letGoUp: Float = 850
    // snow leaves a lifted window at this share of its speed, at most this fast, pt/s
    static let toss: Float = 0.8
    static let maxToss: Float = 750
}

/// How much snow is in the air, in flakes per point of screen width.
public enum SnowAmount: String, CaseIterable, Sendable {
    case light, normal, heavy

    var density: Float {
        switch self {
        case .light: 0.18
        case .normal: 0.42
        case .heavy: 1.05
        }
    }
}

public struct WindowSnapshot: Equatable, Sendable {
    public var id: UInt32
    public var frame: Rect
    public var holdsSnow: Bool           // false: hides snow behind it but catches none

    public var corner: Float             // radius of its rounded corners, 0 for a square one

    public init(id: UInt32, frame: Rect, holdsSnow: Bool = true, corner: Float = SnowWindow.corner) {
        (self.id, self.frame, self.holdsSnow, self.corner) = (id, frame, holdsSnow, corner)
    }
}

public struct SnowWindow: Sendable {
    public let id: UInt32
    public internal(set) var frame: Rect
    public internal(set) var pile: Pile
    var previous: SIMD2<Float>
    public internal(set) var corner = SnowWindow.corner
    var catchesNothing = false            // under the menu bar, or a Stage Manager thumbnail
    var velocity = SIMD2<Float>.zero
    var lastStep = SIMD2<Float>.zero      // how far it moved in the step before
    var slideSpeed: Float = 0
    var slideOffset: Float = 0
    var over = SIMD2<Float>.zero          // snow waiting to pour off the left (x) and right (y) edge
    public internal(set) var plow: Plow?
}

public struct Flake: Sendable {
    public enum Kind: Int, Sendable { case dot, soft, star, crystal }

    public struct Ride: Sendable {
        public var window: UInt32
        public var at, speed, direction, time: Float
    }

    public var position = SIMD2<Float>.zero
    public var velocity = SIMD2<Float>.zero
    public var z, fall, phase, frequency, spin: Float
    public var kind: Kind
    public var isLoose = false
    public var ghost: Float?
    public var ride: Ride?

    /// z is depth: far flakes are small, faint and slow; near ones big, bright and fast.
    static func grain(rng: inout SplitMix64) -> Flake {
        let z = pow(rng.unit(), 1.6)
        let roll = rng.unit()
        let kind: Kind = z > 0.5 && roll < 0.3 ? .crystal
            : z > 0.3 && roll < 0.45 ? .star
            : z > 0.35 && roll < 0.75 ? .soft : .dot
        let slow: Float = kind == .crystal || kind == .star ? 0.8 : 1   // flat flakes float
        let fall = (16 + z * 48 + rng.unit() * 10) * slow
        return Flake(z: z, fall: fall, phase: rng.unit() * 7, frequency: 0.8 + rng.unit() * 1.8,
                     spin: (rng.unit() - 0.5) * 1.4, kind: kind)
    }
}

/// A clod of snow. `mass` is in column-height units and is conserved, so more snow means bigger clods.
public struct Lump: Sendable {
    public var position, velocity: SIMD2<Float>
    public var mass, radius, wait, age: Float
    public var bits: [SIMD3<Float>]       // x, y offset in radii; dot size
    var shakenFrom: UInt32?               // the window it left, which it does not land on again
}

public struct SnowWorld: Sendable {
    public let width, height, topInset: Float
    public internal(set) var windows: [SnowWindow] = []   // back → front
    public internal(set) var flakes: [Flake] = []
    public internal(set) var lumps: [Lump] = []
    public internal(set) var thrownPlow: ThrownPlow?
    public internal(set) var time: Float = 0
    public var spawnsSnow = true
    public var plows = true
    public var plowOnly: UInt32?          // the one surface the plow may clear; nil for any window
    public var amount: SnowAmount { didSet { thinOut() } }
    /// Off: snow only falls, and nothing settles on the windows.
    public var pilesSnow = true { didSet { if !pilesSnow { clearPiles() } } }
    var rng: SplitMix64
    var stash: [SnowWindow] = []          // snow of windows that are away, oldest first
    var closing: [(window: SnowWindow, deadline: Float)] = []   // just vanished: closed, or a desktop switch?
    var isSettling = false
    var gust: Float = 0                   // seconds of wind left

    public init(width: Float, height: Float, topInset: Float, seed: UInt64, amount: SnowAmount = .normal) {
        (self.width, self.height, self.topInset) = (width, height, topInset)
        self.amount = amount
        rng = SplitMix64(seed: seed)
        fillSky()
    }

    public mutating func step(dt: Float) {
        time += dt
        finishClosing()
        for i in windows.indices {
            plow(window: i, dt: dt)
            move(window: i, dt: dt)
        }
        blowAway(dt: dt)
        spawn(dt: dt)
        dropLumps(dt: dt)
        dropPlow(dt: dt)
        moveFlakes(dt: dt)
        for i in windows.indices { windows[i].previous = SIMD2(windows[i].frame.x, windows[i].frame.y) }
    }

    private mutating func clearPiles() {
        for i in windows.indices { windows[i].clearSnow() }
        for i in stash.indices { stash[i].clearSnow() }
        for i in closing.indices { closing[i].window.clearSnow() }
        lumps = []
        thrownPlow = nil
        flakes.removeAll { $0.ride != nil }
    }

    /// Whether a window in front of `index` hides the point.
    func isCovered(_ point: SIMD2<Float>, above index: Int) -> Bool {
        windows.dropFirst(index + 1).contains { $0.frame.contains(point) }
    }
}

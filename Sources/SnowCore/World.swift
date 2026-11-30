import Foundation

enum Snow {
    static let depth: Float = 12          // tallest a window's snow gets, pt
    static let gravity: Float = 700
    static let maxFlakes = 7000
    static let grainMass: Float = 1.3
    // pt/s²: starts sliding / whole cap goes / dropped from under it
    static let slip: Float = 4500
    static let fling: Float = 24000
    static let lift: Float = 12000
    static let friction: Float = 800
    static let maxSlide: Float = 200
}

/// How much snow is in the air, in flakes per point of screen width.
public enum SnowAmount: String, CaseIterable, Sendable {
    case light, normal, heavy

    /// Share of a window's room that brings the plow. Less snow in the air fills it far more slowly,
    /// so the plow comes sooner: after two or three quiet minutes at any amount.
    var plowFill: Float {
        switch self {
        case .light: 0.25
        case .normal: 0.5
        case .heavy: 0.7
        }
    }

    var density: Float {
        switch self {
        case .light: 0.25
        case .normal: 0.6
        case .heavy: 1.5
        }
    }
}

public struct WindowSnapshot: Equatable, Sendable {
    public var id: UInt32
    public var frame: Rect

    public init(id: UInt32, frame: Rect) {
        self.id = id
        self.frame = frame
    }
}

public struct SnowWindow: Sendable {
    public let id: UInt32
    public internal(set) var frame: Rect
    public internal(set) var pile: Pile
    var previous: SIMD2<Float>
    var isUnderMenuBar = false            // no room above it, so it catches nothing
    var velocity = SIMD2<Float>.zero
    var slideSpeed: Float = 0
    var slideOffset: Float = 0
    var over = SIMD2<Float>.zero          // snow waiting to pour off the left (x) and right (y) edge
    public internal(set) var plow: Plow?
    var plowRest: Float = 0               // seconds before another plow may come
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
}

public struct SnowWorld: Sendable {
    public let width, height, topInset: Float
    public internal(set) var windows: [SnowWindow] = []   // back → front
    public internal(set) var flakes: [Flake] = []
    public internal(set) var lumps: [Lump] = []
    public internal(set) var time: Float = 0
    public var spawnsSnow = true
    public var plows = true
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
        moveFlakes(dt: dt)
        for i in windows.indices { windows[i].previous = SIMD2(windows[i].frame.x, windows[i].frame.y) }
    }

    private mutating func clearPiles() {
        for i in windows.indices { windows[i].clearSnow() }
        for i in stash.indices { stash[i].clearSnow() }
        for i in closing.indices { closing[i].window.clearSnow() }
        lumps = []
        flakes.removeAll { $0.ride != nil }
    }

    /// Whether a window in front of `index` hides the point.
    func isCovered(_ point: SIMD2<Float>, above index: Int) -> Bool {
        windows.dropFirst(index + 1).contains { $0.frame.contains(point) }
    }
}

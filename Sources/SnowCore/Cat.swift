import Foundation

/// A black cat that lives at the bottom of the screen, with the Dock to climb onto: it mostly sits and
/// watches the cursor, now and then runs or rolls, and steals the head of a passing snowman.
public struct Cat: Sendable {
    /// The names are the picture files'.
    public enum Frame: String, CaseIterable, Sendable {
        case sit, blink, swipe, peek, peek2, crouch, roll, rollKick, play, run1, run2, run3, run4, run5, run6
        case walk1, walk2, ready, leap, fly, land, rear, paw, dig, shake
    }

    /// Everything needed to draw it. Unchanged means there is nothing to redraw.
    public struct Look: Equatable, Sendable {
        public internal(set) var frame = Frame.sit
        public internal(set) var position = SIMD2<Float>.zero   // centre
        public internal(set) var facing: Float = 1              // 1 rightwards, -1 leftwards
        public internal(set) var eyes = SIMD2<Float>.zero       // pupils' offset toward the cursor, pt
    }

    public static let size = SIMD2<Float>(88, 80)
    /// The sitting cat's eyes from the centre of its picture: the pupils are drawn there.
    public static let eyeCentres: [SIMD2<Float>] = [SIMD2(-12.5, -5), SIMD2(4.25, -5)]
    private static let speed: Float = 170, pull: Float = 450, run: [Frame] = [.run1, .run2, .run3, .run4, .run5, .run6]

    /// How far to each side of the Dock's end a jump takes off and lands.
    private static let reach: Float = 30

    private enum Act: Equatable { case sit, crouch, run(to: Float), roll, chase, play, jump, swipe, peek, frolic }

    public private(set) var look = Look()
    public var isMoving: Bool { switch act { case .crouch, .run, .chase, .jump: true; default: false } }
    /// Where it is stirring up snow in this step, if it is.
    public private(set) var kick: SIMD2<Float>?
    private var act = Act.sit
    private var x: Float
    private var age: Float = 0        // in the current act
    private var velocity: Float = 0
    private var target: Float = 0     // where it will run once it has crouched
    private var left: Float = 8       // until it gets up from sitting
    private var turn = 0              // what to do after sitting: run, roll, peek, frolic in the snow
    private var peeksNext = false     // it is running to the screen's edge to peek from there
    private var swipeRest: Float = 0  // until it minds the cursor again
    private var creeping = false
    private var onPerch: Bool?        // nil until the first step finds where it is
    private var takeoff = SIMD2<Float>.zero, landing: Float = 0   // of the jump: x and feet, then x
    private var resume = Act.sit      // what it was doing when it jumped
    private var rng: SplitMix64

    public init(width: Float, seed: UInt64) {
        rng = SplitMix64(seed: seed)
        x = width * 0.7
    }

    /// `ground` is the y of the floor, `perch` the Dock if it shows. `calm`: the snow is resting and every change costs a
    /// whole-screen redraw, so no blinking or tail, and the eyes only glance.
    public mutating func step(dt: Float, width: Float, ground: Float, perch: Rect? = nil, cursor: SIMD2<Float>,
                              holiday: inout Holiday, calm: Bool = false) {
        age += dt
        swipeRest -= dt
        kick = nil
        creeping = false
        let margin = Cat.size.x / 2
        let dock = perch.flatMap { $0.w > 4 * Cat.reach ? $0 : nil }
        if onPerch == nil { onPerch = dock.map { x > $0.x && x < $0.x + $0.w } ?? false }
        let feet = onPerch == true ? dock?.y ?? ground : ground
        let prey = holiday.visitors.first {
            $0.kind == .snowman && !$0.isHeadless && $0.position.x > margin && $0.position.x < width - margin
        }
        if let prey, act != .crouch, act != .chase, act != .play, act != .jump {
            look.facing = prey.position.x > x ? 1 : -1
            peeksNext = false
            begin(.crouch)
        }
        switch act {
        case .sit:
            let head = SIMD2(x, feet - Cat.size.y * 0.65)
            if !calm, age > 0.5, swipeRest <= 0, ((cursor - head) * (cursor - head)).sum() < 55 * 55 {
                look.facing = cursor.x >= x ? 1 : -1
                swipeRest = 12
                begin(.swipe)
            } else if age >= left {
                switch turn % 4 {
                case 1: begin(.roll)
                case 3: begin(.frolic)
                default:
                    peeksNext = turn % 4 == 2
                    target = !peeksNext ? margin + rng.unit() * max(0, width - 2 * margin)
                        : x < width / 2 ? margin : width - margin
                    look.facing = target > x ? 1 : -1
                    begin(.crouch)
                }
                turn += 1
            }
        case .crouch:     // gathers itself before it springs
            if age >= 0.35 { begin(prey == nil ? .run(to: target) : .chase) }
        case .run(let target):
            if move(toward: target, dt: dt, over: dock, feet: feet) {
                if peeksNext {
                    peeksNext = false
                    look.facing = x < width / 2 ? 1 : -1
                    begin(.peek)
                } else {
                    sitDown()
                }
            }
        case .roll:
            if age >= 4 { sitDown() }
        case .chase:
            if let prey {
                creeping = abs(prey.position.x - x) < 220
                if move(toward: prey.position.x, dt: dt, over: dock, feet: feet, top: creeping ? 60 : Cat.speed),
                   holiday.takeHead() { begin(.play) }
            } else {
                sitDown()
            }
        case .play:
            if age >= 8 { sitDown() }
        case .swipe:
            if age >= 1.2 { sitDown() }
        case .peek:
            if age >= 5 { sitDown() }
        case .frolic:
            if age >= 5 { sitDown() }
        case .jump:
            if age >= 0.85 { begin(resume) }
        }
        // the Dock moved, hid or came back under it: hop to where it belongs
        if act != .jump {
            if onPerch == true {
                if let dock, x >= dock.x, x <= dock.x + dock.w {} else { jump(to: x, from: feet, perched: false) }
            } else if let dock, x > dock.x - Cat.reach + 1, x < dock.x + dock.w + Cat.reach - 1 {
                jump(to: min(max(x, dock.x + Cat.reach), dock.x + dock.w - Cat.reach), from: feet, perched: true)
            }
        }
        x = min(max(x, margin), max(margin, width - margin))
        var under = onPerch == true ? dock?.y ?? ground : ground
        if act == .jump {       // crouches 0.2 s, flies 0.45 s in an arc, lands 0.2 s
            let t = min(max((age - 0.2) / 0.45, 0), 1)
            x = takeoff.x + (landing - takeoff.x) * t
            under = takeoff.y + (under - takeoff.y) * t - 120 * t * (1 - t)
        }
        look.position = SIMD2(x, under - Cat.size.y / 2)
        let landed = act == .jump && age >= 0.65 && age - dt < 0.65
        let digging = act == .frolic && age < 3.6 && Int(age * 4) != Int((age - dt) * 4)
        if !calm, landed || digging {
            kick = SIMD2(x + (landed ? 0 : look.facing * 22), under - 8)
        }
        look.eyes = .zero
        switch act {
        case .sit:
            look.frame = !calm && age.truncatingRemainder(dividingBy: 4.3) > 4.15 ? .blink : .sit
            if look.frame != .blink {
                let to = cursor - (look.position + SIMD2(-4.5, -5))
                let glance = to / max(120, (to * to).sum().squareRoot()) * 1.5
                let step: Float = calm ? 0.67 : 2                 // steps per point
                look.eyes = SIMD2((glance.x * step).rounded() / step, (glance.y * step).rounded() / step)
                look.facing = 1
            }
        case .crouch: look.frame = .crouch
        case .run, .chase:
            look.frame = creeping ? (Int(age * 4) % 2 == 0 ? .walk1 : .walk2) : Cat.run[Int(age * 12) % Cat.run.count]
        case .roll: look.frame = Int(age * 2) % 2 == 0 ? .roll : .rollKick
        case .play: look.frame = .play
        case .swipe:
            look.frame = .swipe
            look.position.y -= abs(sin(age * 8)) * 4
        case .peek: look.frame = Int(age / 1.2) % 2 == 0 ? .peek : .peek2
        case .frolic:     // paws at the snow, digs in head first, shakes itself dry
            look.frame = age < 1.6 ? .paw : age < 3.6 ? .dig : .shake
            if look.frame == .shake { look.position.x += Int(age * 16) % 2 == 0 ? 1.5 : -1.5 }
        case .jump:
            let up = (onPerch == true)
            let second = age > 0.42
            look.frame = age < 0.2 ? .ready : age > 0.65 ? .land
                : up ? (second ? .leap : .rear) : (second ? .fly : .leap)
        }
    }

    private mutating func jump(to target: Float, from feet: Float, perched: Bool) {
        takeoff = SIMD2(x, feet)
        landing = target
        if target != x { look.facing = target > x ? 1 : -1 }
        onPerch = perched
        // a roll or a peek cut short by the Dock is simply over
        if act != .jump { resume = act == .chase || act == .play || isRunning ? act : .sit }
        if resume == .sit { left = 8 + rng.unit() * 17 }
        begin(.jump)
    }

    private var isRunning: Bool { if case .run = act { true } else { false } }

    /// Speeds up from rest and slows before the spot. True once it has got there.
    private mutating func move(toward goal: Float, dt: Float, over dock: Rect?, feet: Float,
                               top: Float = Cat.speed) -> Bool {
        // nowhere near the Dock's ends is a place to stop; the end in the way is where it jumps
        var target = goal, stop = goal
        if let dock {
            let ends = (dock.x, dock.x + dock.w), r = Cat.reach
            if abs(target - ends.0) < r { target = ends.0 + r }
            if abs(target - ends.1) < r { target = ends.1 - r }
            if onPerch == true { stop = min(max(target, ends.0 + r), ends.1 - r) }
            else if x < ends.0 { stop = min(target, ends.0 - r) }
            else { stop = max(target, ends.1 + r) }
        }
        let gap = stop - x
        if gap != 0 { look.facing = gap > 0 ? 1 : -1 }
        velocity = min(top, velocity + Cat.pull * dt, max(40, (2 * Cat.pull * abs(gap)).squareRoot()))
        let stride = velocity * dt
        x += abs(gap) <= stride ? gap : look.facing * stride
        // to peek it must be right at the edge; otherwise near enough will do
        guard stop != target, let dock else { return abs(gap) <= max(stride, peeksNext ? 0 : 16) }
        if abs(stop - x) < 1 {
            let up = onPerch != true, inward: Float = target > x ? 1 : -1
            let edge = abs(x - dock.x) < abs(x - dock.x - dock.w) ? dock.x : dock.x + dock.w
            jump(to: edge + inward * Cat.reach, from: feet, perched: up)
        }
        return false
    }

    private mutating func begin(_ next: Act) {
        (act, age) = (next, 0)
        velocity = 0
    }

    private mutating func sitDown() {
        begin(.sit)
        left = 8 + rng.unit() * 17
    }
}

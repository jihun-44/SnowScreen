import Foundation

/// A black cat that lives at the bottom of the screen, with the Dock to climb onto: it mostly sits and
/// follows the cursor with its eyes, now and then runs or rolls, steals the head of a passing snowman, and leaps to hang
/// from a cursor brought near.
public struct Cat: Sendable {
    /// The names are the picture files'.
    public enum Frame: String, CaseIterable, Sendable {
        case sit, half, blink, swipe
        case peek, peek2, peek3, peek4                                     // leaning out, further each
        case play, play2, play3, play4                                     // with a snowball
        case paw, paw2, dig, dig2, shake, shake2
        case rise1, rise2, rise3, rise4, rise5, rise6, rise7, rise8          // from sitting to standing
        case roll1, roll2, roll3, roll4, roll5, roll6, roll7, roll8
        case run1, run2, run3, run4, run5, run6, run7, run8, walk1, walk2, walk3, walk4, walk5, walk6, walk7
        case ready, ready2, leap, soar, fly, drop, land, land2               // a jump, in order
        case swing1, swing2, swing3, swing6, swing7, hang3, fall, fall2, pet
    }

    /// Everything needed to draw it. Unchanged means there is nothing to redraw.
    public struct Look: Equatable, Sendable {
        public internal(set) var frame = Frame.sit
        public internal(set) var position = SIMD2<Float>.zero   // centre
        public internal(set) var facing: Float = 1              // 1 rightwards, -1 leftwards
        public internal(set) var squash: Float = 0              // how much shorter it stands, 0.1 = a tenth
        public internal(set) var angle: Float = 0               // swung about its centre, radians, clockwise
        public internal(set) var eyes = SIMD2<Float>.zero       // the sitting cat's pupils, off the middle of its eyes
    }

    public static let size = SIMD2<Float>(88, 112)
    /// The sitting picture's eyes from its centre: the pupils are drawn there.
    public static let eyeCentres: [SIMD2<Float>] = [SIMD2(-9.75, 16.5), SIMD2(6.75, 16.5)]
    /// Where the raised paws are in each hanging picture, from its centre: that spot holds the cursor's tip.
    public static func paw(_ frame: Frame) -> SIMD2<Float> {
        SIMD2(frame == .hang3 ? 15 : 0, -49)
    }
    private static let speed: Float = 170, pull: Float = 450
    private static let run: [Frame] = [.run1, .run2, .run3, .run4, .run5, .run6, .run7, .run8]
    private static let walk: [Frame] = [.walk1, .walk2, .walk3, .walk4, .walk5, .walk6, .walk7]

    private static let peeking: [Frame] = [.peek, .peek2, .peek2, .peek3, .peek2, .peek4]
    private static let playing: [Frame] = [.play, .play2, .play3, .play, .play2, .play3, .play4, .play4]
    private static let rise: [Frame] = [.rise1, .rise2, .rise3, .rise4, .rise5, .rise6, .rise7, .rise8]
    private static let air: [Frame] = [.leap, .soar, .fly, .drop]
    private static let rising: Float = 0.4       // s, to stand up or to sit down

    /// How far to each side of the Dock's end a jump takes off and lands.
    private static let reach: Float = 30

    private enum Act: Equatable { case sit, crouch, run(to: Float), roll, chase, play, jump, happy, peek, frolic, leap, hang, fall }

    public private(set) var look = Look()
    public var isMoving: Bool { isAirborne || { switch act { case .crouch, .run, .chase, .jump, .roll, .happy, .frolic: true; default: false } }() }
    private var isAirborne: Bool { act == .leap || act == .hang || act == .fall }
    /// Where it is stirring up snow in this step, if it is.
    public private(set) var kick: SIMD2<Float>?
    private var act = Act.sit
    private var x: Float
    private var age: Float = 0        // in the current act
    private var velocity: Float = 0
    private var gone: Float = 0       // ground covered in the current act: the legs go by it
    private var settles = false       // it sat down out of a run
    private var target: Float = 0     // where it will run once it has crouched
    private var left: Float = 8       // until it gets up from sitting
    private var turn = 0              // what to do after sitting: run, roll, peek, frolic in the snow
    private var peeksNext = false     // it is running to the screen's edge to peek from there
    private var rest: Float = 0       // until it will leap at the cursor again
    private var lure: Float = -1      // how long the cursor has been close; negative until it has been away
    private var rub: Float = 0        // how long it has been stroked
    private var lastCursor: SIMD2<Float>?
    private var fallSpeed = SIMD2<Float>.zero, swing: Float = 0, swingSpeed: Float = 0
    private var lean = 0              // which hanging picture: -2...2, by how far its legs trail
    private var carried: (velocity: Float, gone: Float) = (0, 0)   // of a run, over a jump
    private var shake: Float = 0        // how long the cursor has been shaken hard under it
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
        rest -= dt
        let moved = lastCursor.map { cursor - $0 } ?? .zero
        lastCursor = cursor
        let pace = (moved * moved).sum().squareRoot() / max(dt, 0.001)    // of the cursor, pt/s
        let jerked = pace > 1500
        kick = nil
        creeping = false
        let margin = Cat.size.x / 2
        let dock = perch.flatMap { $0.w > 4 * Cat.reach ? $0 : nil }
        if onPerch == nil { onPerch = dock.map { x > $0.x && x < $0.x + $0.w } ?? false }
        let feet = onPerch == true ? dock?.y ?? ground : ground
        let prey = holiday.visitors.first {
            $0.kind == .snowman && !$0.isHeadless && $0.position.x > margin && $0.position.x < width - margin
        }
        if let prey, !isAirborne, act != .crouch, act != .chase, act != .play, act != .jump {
            look.facing = prey.position.x > x ? 1 : -1
            peeksNext = false
            begin(.crouch)
        }
        // close by but not on it: a toy to jump at. On it and moving gently: a stroke.
        let from = cursor - SIMD2(x, feet - 40), height = feet - cursor.y
        let onIt = abs(from.x) < 36 && abs(from.y) < 36
        rub = !calm && onIt && pace > 0 && pace < 300 ? rub + dt : max(0, rub - dt)
        if calm || onIt || jerked || height < 60 || height > 220 || (from * from).sum() > 130 * 130 {
            lure = 0
        } else if lure >= 0 {
            lure += dt
        }
        if act == .sit || act == .happy {
            if rub >= 0.8 {
                rub = 0
                begin(.roll)
            } else if lure >= 0.3 {
                lure = -1       // once for each time it comes close
                if act == .sit, rest <= 0 {
                    rest = 25
                    fallSpeed = .zero
                    (swing, swingSpeed, shake, lean) = (0, 0, 0, 0)
                    takeoff = SIMD2(x, feet)
                    begin(.leap)
                }
            }
        }
        switch act {
        case .sit:
            if age >= left {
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
            if age >= Cat.rising { begin(prey == nil ? .run(to: target) : .chase) }
        case .run(let target):
            if move(toward: target, dt: dt, over: dock, feet: feet) {
                if peeksNext {
                    peeksNext = false
                    look.facing = x < width / 2 ? 1 : -1
                    begin(.peek)
                } else {
                    sitDown()
                    settles = true
                }
            }
        case .roll:
            if age >= 4 {
                sitDown()
                settles = true      // it ends on its feet
            }
        case .chase:
            if let prey {
                creeping = abs(prey.position.x - x) < 220
                if move(toward: prey.position.x, dt: dt, over: dock, feet: feet, top: creeping ? 60 : Cat.speed,
                        near: 16),
                   holiday.takeHead() { begin(.play) }
            } else {
                sitDown()
            }
        case .play:
            if age >= 8 { sitDown() }
        case .happy:
            if age >= 1.2 { sitDown() }
        case .peek:
            if age >= 5 { sitDown() }
        case .frolic:
            if age >= 5 { sitDown() }
        case .jump:
            if age >= 0.85 {
                begin(resume)
                (velocity, gone) = carried      // it runs on at the speed it took off with
            }
        case .leap, .hang, .fall: break
        }
        if isAirborne {
            // one flick will not do: it takes hard shaking to get it off
            shake = pace > 2500 ? shake + dt : max(0, shake - dt)
            fly(dt: dt, width: width, ground: ground, dock: dock, cursor: cursor,
                drift: moved.x / max(dt, 0.001),
                letGo: calm || shake >= 0.3 || ground - cursor.y > 600 || cursor.x < 0 || cursor.x > width, calm: calm)
            return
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
        look.squash = 0
        look.angle = 0
        look.eyes = .zero
        switch act {
        case .sit:
            let beat = age.truncatingRemainder(dividingBy: 4.3)
            let to = cursor - SIMD2(x, under - 40)      // from between its eyes
            if calm {
                look.frame = .sit
            } else if settles, age < Cat.rising {
                look.frame = Cat.rise[max(0, 7 - Int(age / Cat.rising * 8))]
            } else if beat > 4.05 {      // lids half down, shut, half up
                look.frame = beat > 4.11 && beat < 4.21 ? .blink : .half
            } else {
                look.frame = .sit
            }
            if look.frame == .sit {       // the pupils are drawn apart, and follow the cursor
                let glance = to / max(120, (to * to).sum().squareRoot())
                let step: Float = calm ? 1 : 2     // steps per point: whole Retina pixels, coarser while resting
                look.eyes = SIMD2((glance.x * 2.5 * step).rounded() / step, (glance.y * 2.2 * step).rounded() / step)
            }
            look.facing = 1
        case .crouch:     // gets to its feet
            look.frame = Cat.rise[min(Int(age / Cat.rising * 8), 7)]
        case .run, .chase:
            // by ground covered, not time, or the feet slide; at full speed a running picture lasts two
            // steps of 1/30 s, and creeping a walking one lasts three
            look.frame = creeping ? Cat.walk[Int(gone / 6) % Cat.walk.count]
                : Cat.run[Int((gone + 0.5) * 3 / 34) % Cat.run.count]
        case .roll:       // down, over onto its back, kicking, and up again
            look.frame = age < 0.15 ? .roll1 : age < 0.3 ? .roll2
                : age < 3.55 ? [Frame.roll3, .roll4, .roll5, .roll4][Int(age * 8) % 4]
                : age < 3.7 ? .roll6 : age < 3.85 ? .roll7 : .roll8
        case .play: look.frame = Cat.playing[min(Int(age), Cat.playing.count - 1)]
        case .happy:
            look.frame = .swipe
            look.position.y -= abs(sin(age * 8)) * 4
        case .peek: look.frame = Cat.peeking[min(Int(age / 0.85), Cat.peeking.count - 1)]
        case .frolic:     // paws at the snow, digs in head first, shakes itself dry
            look.frame = age < 1.6 ? (Int(age * 3) % 2 == 0 ? .paw2 : .paw)
                : age < 3.6 ? (Int(age * 8) % 2 == 0 ? .dig : .dig2)
                : Int(age * 8) % 2 == 0 ? .shake : .shake2
            if age >= 3.6 { look.position.x += Int(age * 15 + 0.5) % 2 == 0 ? 1.5 : -1.5 }
        case .jump:
            look.frame = age < 0.1 ? .ready : age < 0.2 ? .ready2
                : age < 0.65 ? Cat.air[min(Int((age - 0.2) / 0.45 * 4), 3)] : age < 0.75 ? .land : .land2
        case .leap, .hang, .fall: break
        }
        // it gives a little where it comes down, and with every scrape of its digging
        if settles, act == .happy, age < 0.25 { look.squash = 0.1 * sin(.pi * age / 0.25) }
        if act == .jump, age > 0.65 { look.squash = 0.1 * sin(.pi * min((age - 0.65) / 0.2, 1)) }
        if look.frame == .dig || look.frame == .dig2 { look.squash = 0.05 * abs(sin(age * .pi * 4)) }
        if calm { look.squash = 0 }
    }

    /// Off the ground after the cursor: crouches and leaps, hangs on swinging, then drops.
    private mutating func fly(dt: Float, width: Float, ground: Float, dock: Rect?, cursor: SIMD2<Float>,
                              drift: Float, letGo: Bool, calm: Bool) {
        let half = Cat.size.y / 2
        var position = look.position
        look.squash = 0
        if act != .fall, letGo || (act == .hang && age >= 15) {
            fallSpeed = .zero
            begin(.fall)
        }
        // the body trails behind a moving cursor like a weight on a string
        if act == .hang {
            let step = min(dt, 1 / 30)      // a longer one would fling the spring about
            swingSpeed += (60 * (min(max(drift * 0.002, -0.6), 0.6) - swing) - 6 * swingSpeed) * step
            swing += swingSpeed * step
            if abs(swing) < 0.01, abs(swingSpeed) < 0.05 { (swing, swingSpeed) = (0, 0) }
        }
        switch act {
        case .leap where age < 0.25:
            look.facing = cursor.x >= x ? 1 : -1
            look.frame = .ready2
            look.squash = 0.08 * age / 0.25
            position = SIMD2(x, takeoff.y - half)
        case .leap:
            let t = min((age - 0.25) / 0.35, 1)
            look.frame = t < 0.6 ? .soar : .swing1
            if t >= 0.6 { look.facing = 1 }
            look.angle = 0
            let from = SIMD2(takeoff.x, takeoff.y - half)
            position = from + (hold(cursor, .swing1, 0) - from) * t
            position.y -= 160 * t * (1 - t)
            if t >= 1 { begin(.hang) }
        case .hang:
            // about to lose its grip, it is down to one paw. Dragged, its legs trail; left be, one
            // picture turns like a pendulum, smooth at every step.
            // a picture is left a little later than it was taken up, so none flickers at the line between two
            let far = abs(swing), held = abs(lean)
            let level = far > (held == 2 ? 0.25 : 0.3) ? 2 : far > (held >= 1 ? 0.08 : 0.12) ? 1 : 0
            lean = swing < 0 ? -level : level
            look.frame = age >= 13.5 ? .hang3 : [Frame.swing7, .swing6, .swing1, .swing2, .swing3][lean + 2]
            look.facing = 1
            // the sway fades out as the legs trail, rather than stopping short
            look.angle = swing * 0.25 + max(0, 1 - far / 0.12) * sin(age * 4) * 0.12
            position = hold(cursor, look.frame, look.angle)
            position.y = min(position.y, ground - half)    // a low cursor drags it along the floor
        default:
            look.angle *= max(0, 1 - 10 * dt)
            let before = position.y + half
            fallSpeed.y += 1400 * dt
            position += fallSpeed * dt
            let onDock = dock.map { position.x > $0.x && position.x < $0.x + $0.w && before <= $0.y + 1 } ?? false
            let floor = onDock ? dock?.y ?? ground : ground
            look.frame = floor - (position.y + half) < 70 ? .fall2 : .fall      // legs reach for the ground
            if position.y + half >= floor {
                position.y = floor - half
                position.x = min(max(position.x, half), max(half, width - half))
                onPerch = onDock
                look.angle = 0
                look.frame = .land
                if !calm { kick = SIMD2(position.x, floor - 8) }
                begin(.happy)
                settles = true
            }
        }
        x = position.x
        look.position = position
    }

    /// The centre that puts the raised paws on the cursor's tip when turned by `angle`.
    private func hold(_ cursor: SIMD2<Float>, _ frame: Frame, _ angle: Float) -> SIMD2<Float> {
        let p = Cat.paw(frame) * SIMD2(look.facing, 1), s = sin(angle), c = cos(angle)
        return cursor - SIMD2(p.x * c - p.y * s, p.x * s + p.y * c)
    }

    private mutating func jump(to target: Float, from feet: Float, perched: Bool) {
        takeoff = SIMD2(x, feet)
        landing = target
        if target != x { look.facing = target > x ? 1 : -1 }
        onPerch = perched
        // a roll or a peek cut short by the Dock is simply over
        if act != .jump { carried = (velocity, gone) }
        if act != .jump { resume = act == .chase || act == .play || isRunning ? act : .sit }
        if resume == .sit { left = 8 + rng.unit() * 17 }
        begin(.jump)
    }

    private var isRunning: Bool { if case .run = act { true } else { false } }

    /// Speeds up from rest and slows before the spot. True once it has got there.
    private mutating func move(toward goal: Float, dt: Float, over dock: Rect?, feet: Float,
                               top: Float = Cat.speed, near: Float = 1) -> Bool {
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
        // a lower top (creeping up) is eased down to as well
        velocity = min(velocity + Cat.pull * dt, max(top, velocity - Cat.pull * dt),
                       max(40, (2 * Cat.pull * abs(target - x)).squareRoot()))     // no braking for a jump's take-off
        let stride = velocity * dt
        let moved = min(stride, abs(gap))
        x += look.facing * moved
        gone += moved
        guard stop != target, let dock else { return abs(gap) <= max(stride, near) }
        if abs(stop - x) < 1 {
            let up = onPerch != true, inward: Float = target > x ? 1 : -1
            let edge = abs(x - dock.x) < abs(x - dock.x - dock.w) ? dock.x : dock.x + dock.w
            jump(to: edge + inward * Cat.reach, from: feet, perched: up)
        }
        return false
    }

    private mutating func begin(_ next: Act) {
        (act, age) = (next, 0)
        (velocity, gone, settles) = (0, 0, false)
    }

    private mutating func sitDown() {
        begin(.sit)
        left = 8 + rng.unit() * 17
    }
}

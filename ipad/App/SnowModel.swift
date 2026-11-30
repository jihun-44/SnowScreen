import SwiftUI

/// A card on the screen; to the snow it is a window.
struct Card: Identifiable, Equatable {
    let id: UInt32
    var origin: CGPoint
    var size = CGSize(width: 280, height: 180)
}

/// Owns the cards, the settings and the snow world.
@MainActor
final class SnowModel: ObservableObject {
    @Published var cards: [Card] = []        // back → front
    @Published var isOn = true
    @Published var piles = UserDefaults.standard.object(forKey: "piles") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(piles, forKey: "piles")
            world?.pilesSnow = piles
        }
    }
    @Published var amount = UserDefaults.standard.string(forKey: "amount").flatMap(SnowAmount.init) ?? .normal {
        didSet {
            UserDefaults.standard.set(amount.rawValue, forKey: "amount")
            world?.amount = amount
        }
    }

    private(set) var world: SnowWorld?
    private var nextID: UInt32 = 1
    private var lastFinger: SIMD2<Float>?
    /// While a card is under a finger the screen draws at 60 frames a second.
    private(set) var isDragging = false

    /// Starts the snow at the screen's size; again after a rotation.
    func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if let world, world.width == Float(size.width), world.height == Float(size.height) { return }
        var fresh = SnowWorld(width: Float(size.width), height: Float(size.height), topInset: 0,
                              seed: UInt64.random(in: .min ... .max), amount: amount)
        fresh.pilesSnow = piles
        fresh.plowOnly = WindowSnapshot.bottomSurface(width: fresh.width, height: fresh.height).id
        world = fresh
        if cards.isEmpty && nextID == 1 {
            addCard(in: size, at: CGPoint(x: size.width * 0.08, y: size.height * 0.34))
            addCard(in: size, at: CGPoint(x: size.width * 0.54, y: size.height * 0.56))
        } else {
            for i in cards.indices {   // keep every card on screen
                cards[i].origin.x = min(cards[i].origin.x, max(0, size.width - cards[i].size.width))
                cards[i].origin.y = min(cards[i].origin.y, max(0, size.height - cards[i].size.height))
            }
        }
    }

    func addCard(in size: CGSize, at origin: CGPoint? = nil) {
        let place = origin ?? CGPoint(x: CGFloat.random(in: 0...max(1, size.width - 300)),
                                      y: CGFloat.random(in: 120...max(121, size.height - 220)))
        cards.append(Card(id: nextID, origin: place))
        nextID += 1
    }

    func close(_ card: Card) { cards.removeAll { $0.id == card.id } }

    func drag(_ card: Card, to origin: CGPoint) {
        guard let i = cards.firstIndex(where: { $0.id == card.id }) else { return }
        var moved = cards.remove(at: i)
        moved.origin = origin
        cards.append(moved)              // a touched card comes to the front
        isDragging = true
    }

    func endDrag() { isDragging = false }

    /// A finger brushing through the snow.
    func sweep(to point: CGPoint) {
        let now = SIMD2(Float(point.x), Float(point.y))
        if let last = lastFinger { world?.sweep(at: now, dx: now.x - last.x) }
        lastFinger = now
    }

    func endSweep() { lastFinger = nil }

    func blow() { world?.blow() }

    func settle() { world?.settle() }

    /// One frame: follow the cards, then let the snow fall.
    func advance(dt: Float) -> SnowWorld? {
        guard var current = world else { return nil }
        world = nil                      // hand over, so arrays change in place rather than being copied
        // the bottom of the screen sits behind every card
        current.sync([.bottomSurface(width: current.width, height: current.height)] + cards.map { card in
            WindowSnapshot(id: card.id, frame: Rect(x: Float(card.origin.x), y: Float(card.origin.y),
                                                    w: Float(card.size.width), h: Float(card.size.height)))
        })
        current.step(dt: dt)
        world = current
        return current
    }
}

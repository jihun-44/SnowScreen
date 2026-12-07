import Metal
import SnowCore

/// Draws a `SnowWorld` on a transparent background.
public final class Renderer {
    enum Failure: Error { case noQueue, noTexture }

    private struct Sprite {
        var center: SIMD2<Float>
        var size, angle, alpha: Float
        var slice: UInt32
    }

    private struct Picture {
        var center, size: SIMD2<Float>
        var angle, facing: Float
    }

    private struct Solid {
        var position: SIMD2<Float>
        var edge: Float          // points below the soft top edge; 1 and more is solid
        var color: SIMD4<Float>
    }

    /// Memory the drawing is written into. One goes round again once the frame that used it is drawn.
    struct Arena {
        var buffer: MTLBuffer
        var frame: MTLCommandBuffer
        var used = 0
    }

    private(set) var arenas: [Arena] = []
    private var current = 0
    private let device: MTLDevice
    private let atlas: MTLTexture
    private let spritePipeline, solidPipeline, erasePipeline, picturePipeline: MTLRenderPipelineState
    private let sleigh, snowman, truck: MTLTexture

    public init(device: MTLDevice, pixelFormat: MTLPixelFormat) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw Failure.noQueue }
        atlas = try SpriteAtlas.make(device: device, queue: queue)
        let library = try device.makeLibrary(source: shaderSource, options: nil)

        func pipeline(_ name: String, source: MTLBlendFactor) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: name + "Vertex")
            descriptor.fragmentFunction = library.makeFunction(name: name + "Fragment")
            let target = descriptor.colorAttachments[0]!
            target.pixelFormat = pixelFormat
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = source
            target.sourceAlphaBlendFactor = source
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        spritePipeline = try pipeline("sprite", source: .one)
        solidPipeline = try pipeline("solid", source: .one)
        erasePipeline = try pipeline("erase", source: .zero)   // only takes away what is behind
        picturePipeline = try pipeline("picture", source: .one)
        sleigh = try VisitorArt.make(device: device, kind: .sleigh)
        snowman = try VisitorArt.make(device: device, kind: .snowman)
        truck = try VisitorArt.plow(device: device)
    }

    /// `viewSize` is in points. Visitors pass in front of everything; `world` is nil while the snow rests.
    public func draw(_ world: SnowWorld?, visitors: [Holiday.Visitor] = [], pass: MTLRenderPassDescriptor,
                     commandBuffer: MTLCommandBuffer, viewSize: SIMD2<Float>) {
        guard takeArena(for: commandBuffer),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        var view = viewSize
        encoder.setVertexBytes(&view, length: MemoryLayout.size(ofValue: view), index: 1)
        encoder.setFragmentTexture(atlas, index: 0)
        defer { draw(visitors, with: encoder) }
        guard let world else { return }

        var behind: [Sprite] = []
        var riding: [UInt32: [Sprite]] = [:]
        for lump in world.lumps { append(lump, to: &behind) }
        for flake in world.flakes {
            let sprite = sprite(for: flake, time: world.time)
            if let ride = flake.ride { riding[ride.window, default: []].append(sprite) }
            else { behind.append(sprite) }
        }

        // back to front: each window wipes what is behind it, then wears its own snow
        draw(behind, with: encoder)
        for window in world.windows {
            erase(window, with: encoder)
            draw(pile(of: window), with: encoder)
            draw(riding[window.id] ?? [], with: encoder)
            if let plow = window.plow { draw(plow, on: window, with: encoder) }
        }
    }

    private func draw(_ visitors: [Holiday.Visitor], with encoder: MTLRenderCommandEncoder) {
        for visitor in visitors {
            var picture = Picture(center: visitor.position, size: visitor.size, angle: visitor.tilt,
                                  facing: visitor.facing)
            encoder.setRenderPipelineState(picturePipeline)
            encoder.setFragmentTexture(visitor.kind == .sleigh ? sleigh : snowman, index: 1)
            encoder.setVertexBytes(&picture, length: MemoryLayout<Picture>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    private func draw(_ plow: SnowWindow.Plow, on window: SnowWindow, with encoder: MTLRenderCommandEncoder) {
        let drop = window.drop(at: plow.at)
        let lean = atan((window.drop(at: plow.at + 8) - window.drop(at: plow.at - 8)) / 16)
        var picture = Picture(center: SIMD2(window.frame.x + plow.at, window.frame.y + drop - 14),
                              size: SIMD2(44, 30), angle: lean, facing: plow.direction)
        encoder.setRenderPipelineState(picturePipeline)
        encoder.setFragmentTexture(truck, index: 1)
        encoder.setVertexBytes(&picture, length: MemoryLayout<Picture>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func sprite(for flake: Flake, time: Float) -> Sprite {
        let z = flake.z
        let size: Float = switch flake.kind {
        case .dot: 0.8 + z * 1.3
        case .soft: 2 + z * 2.8
        case .star: 3 + z * 2.5
        case .crystal: 4.5 + z * 4.5
        }
        let spins = flake.kind == .star || flake.kind == .crystal
        return Sprite(center: flake.position, size: size, angle: spins ? flake.phase + time * flake.spin : 0,
                      alpha: 0.35 + 0.65 * z, slice: UInt32(flake.kind.rawValue))
    }

    /// A clod is a loose bunch of powder that opens up as it falls.
    private func append(_ lump: Lump, to sprites: inout [Sprite]) {
        let open = 1 + lump.age * 1.6, tall = open * (1 + min(0.8, lump.age * 2))
        let alpha = max(0.55, 1 - lump.age * 0.5)
        for bit in lump.bits {
            let offset = SIMD2(bit.x * open, bit.y * tall) * lump.radius
            sprites.append(Sprite(center: lump.position + offset, size: bit.z, angle: 0, alpha: alpha,
                                  slice: UInt32(Flake.Kind.dot.rawValue)))
        }
    }

    // shortcut: no multisampling; add 4x MSAA if the pile outline looks jagged on a 1x display
    private func pile(of window: SnowWindow) -> [Solid] {
        let h = window.pile.h, n = h.count
        // average neighbours for drawing only, so the outline has no teeth
        func at(_ c: Int) -> Float {
            (-3...3).reduce(Float(0)) { $0 + h[max(0, min(n - 1, c + $1))] } / 7
        }
        guard n > 0 else { return [] }
        let x = window.frame.x, y = window.frame.y
        // the pile's underside follows the window's rounded corners
        func drop(_ px: Float) -> Float { window.drop(at: px - x) }
        func base(_ px: Float) -> Float { y + 1 + drop(px) }
        var top: [SIMD2<Float>] = []
        var start = SIMD2(x, base(x))
        var tallest: Float = 0
        for c in stride(from: 0, to: n, by: 2) {
            let v = at(c), next = at(min(n - 1, c + 2))
            tallest = max(tallest, v)
            let left = x + Float(c) * Pile.column, right = x + Float(c + 1) * Pile.column
            let control = SIMD2(left, y + drop(left) - v)
            let end = SIMD2(right, y + drop(right) - (v + next) / 2)
            for step in 0..<4 {
                let t = Float(step) / 4, u = 1 - t
                top.append(start * (u * u) + control * (2 * u * t) + end * (t * t))
            }
            start = end
        }
        top.append(start)
        let last = x + Float(n) * Pile.column
        top.append(SIMD2(last, base(last)))
        guard tallest >= 0.3 else { return [] }

        func vertex(_ p: SIMD2<Float>, edge: Float) -> Solid {
            // white at the crest, shading to #cfdcf0 at the window's edge
            let t = min(max((p.y - (y + drop(p.x) - tallest)) / tallest, 0), 1)
            let low = SIMD4<Float>(207.0 / 255, 220.0 / 255, 240.0 / 255, 1)
            return Solid(position: p, edge: edge, color: SIMD4<Float>(repeating: 1) * (1 - t) + low * t)
        }
        var vertices: [Solid] = []
        vertices.reserveCapacity(top.count * 6)
        for (a, b) in zip(top, top.dropFirst()) {
            // half a point higher than the surface, so that the fade is centred on it
            let lift = SIMD2<Float>(0, 0.5)
            let floorA = SIMD2(a.x, base(a.x)), floorB = SIMD2(b.x, base(b.x))
            let topA = vertex(a - lift, edge: 0), topB = vertex(b - lift, edge: 0)
            let lowA = vertex(floorA, edge: floorA.y - a.y + 0.5), lowB = vertex(floorB, edge: floorB.y - b.y + 0.5)
            vertices += [topA, topB, lowB, topA, lowB, lowA]
        }
        return vertices
    }

    private func draw(_ sprites: [Sprite], with encoder: MTLRenderCommandEncoder) {
        guard !sprites.isEmpty, let (buffer, offset) = write(sprites) else { return }
        encoder.setRenderPipelineState(spritePipeline)
        encoder.setVertexBuffer(buffer, offset: offset, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: sprites.count)
    }

    private func draw(_ vertices: [Solid], with encoder: MTLRenderCommandEncoder) {
        guard !vertices.isEmpty, let (buffer, offset) = write(vertices) else { return }
        encoder.setRenderPipelineState(solidPipeline)
        encoder.setVertexBuffer(buffer, offset: offset, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
    }

    private func erase(_ window: SnowWindow, with encoder: MTLRenderCommandEncoder) {
        let frame = window.frame
        var rect = SIMD4(frame.x, frame.y, frame.w, frame.h)
        var radius = window.corner
        encoder.setRenderPipelineState(erasePipeline)
        encoder.setVertexBytes(&rect, length: MemoryLayout.size(ofValue: rect), index: 0)
        encoder.setFragmentBytes(&radius, length: MemoryLayout.size(ofValue: radius), index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func makeBuffer(_ length: Int) -> MTLBuffer? {
        device.makeBuffer(length: length, options: .storageModeShared)
    }

    /// Picks memory the graphics chip has finished with, or makes one more.
    private func takeArena(for frame: MTLCommandBuffer) -> Bool {
        if let free = arenas.firstIndex(where: { $0.frame.status == .completed || $0.frame.status == .error }) {
            current = free
            (arenas[free].frame, arenas[free].used) = (frame, 0)
        } else {
            guard let buffer = makeBuffer(1 << 18) else { return false }
            current = arenas.count
            arenas.append(Arena(buffer: buffer, frame: frame))
        }
        return true
    }

    /// Copies `values` into this frame's memory and says where.
    private func write<T>(_ values: [T]) -> (MTLBuffer, Int)? {
        let length = values.count * MemoryLayout<T>.stride
        var start = (arenas[current].used + 255) & ~255     // offsets Metal accepts on every Mac
        if start + length > arenas[current].buffer.length {
            // what was already drawn keeps hold of the old buffer until the frame is done
            guard let bigger = makeBuffer(max(arenas[current].buffer.length * 2, length)) else { return nil }
            arenas[current].buffer = bigger
            start = 0
        }
        let buffer = arenas[current].buffer
        values.withUnsafeBytes { buffer.contents().advanced(by: start).copyMemory(from: $0.baseAddress!, byteCount: length) }
        arenas[current].used = start + length
        return (buffer, start)
    }
}

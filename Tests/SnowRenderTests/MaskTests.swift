import Metal
import Testing
@testable import SnowCore
@testable import SnowRender

/// Draws a 400×400 pt world off screen and returns the alpha of the asked pixels.
private func alpha(_ world: SnowWorld, visitors: [Holiday.Visitor] = [], at points: [(Int, Int)]) throws -> [UInt8] {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let renderer = try Renderer(device: device, pixelFormat: .bgra8Unorm)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 400, height: 400, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let texture = try #require(device.makeTexture(descriptor: descriptor))
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    let queue = try #require(device.makeCommandQueue())
    let buffer = try #require(queue.makeCommandBuffer())
    renderer.draw(world, visitors: visitors, pass: pass, commandBuffer: buffer, viewSize: SIMD2(400, 400))
    buffer.commit()
    buffer.waitUntilCompleted()
    #expect(buffer.error == nil)
    return points.map { x, y in
        var pixel = [UInt8](repeating: 0, count: 4)
        texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
        return pixel[3]
    }
}

private let back = WindowSnapshot(id: 1, frame: Rect(x: 100, y: 200, w: 200, h: 100))

private func world(_ windows: [WindowSnapshot]) -> SnowWorld {
    var world = SnowWorld(width: 400, height: 400, topInset: 0, seed: 2)
    world.flakes = []
    world.sync(windows)
    return world
}

private func flake(z: Float, at position: SIMD2<Float> = SIMD2(200.5, 250.5), in world: inout SnowWorld) {
    var flake = Flake.grain(rng: &world.rng)
    flake.z = z
    flake.kind = .soft
    flake.position = position
    world.flakes = [flake]
}

@Test func rearFlakeIsHiddenByWindow() throws {
    var open = world([])
    flake(z: 0.5, in: &open)
    #expect(try alpha(open, at: [(200, 250)])[0] > 0)
    var hidden = world([back])
    flake(z: 0.5, in: &hidden)
    #expect(try alpha(hidden, at: [(200, 250)])[0] == 0)
}

@Test func nearFlakeIsHiddenByWindowToo() throws {
    var scene = world([back])
    flake(z: 0.95, in: &scene)
    #expect(try alpha(scene, at: [(200, 250)])[0] == 0)
}

@Test func pileShowsAboveItsWindow() throws {
    var scene = world([back])
    scene.windows[0].pile.fill(ratio: 1)
    let result = try alpha(scene, at: [(200, 197), (200, 150)])
    #expect(result[0] > 200)
    #expect(result[1] == 0)
}

@Test func frontWindowHidesBackPile() throws {
    var scene = world([back, WindowSnapshot(id: 2, frame: Rect(x: 150, y: 150, w: 200, h: 100))])
    scene.windows[0].pile.fill(ratio: 1)
    let result = try alpha(scene, at: [(200, 197), (120, 197)])
    #expect(result[0] == 0)
    #expect(result[1] > 200)
}

@Test func visitorsPassInFrontOfWindows() throws {
    var scene = world([back])
    scene.windows[0].pile.fill(ratio: 0)
    var holiday = Holiday(seed: 3)
    for _ in 0..<(30 * 365) { holiday.step(dt: 1 / 30, width: 400, height: 400, ground: 277) }
    var snowman = try #require(holiday.visitors.first { $0.kind == .snowman })
    snowman.position = SIMD2(200, 250)
    snowman.tilt = 0
    #expect(try alpha(scene, visitors: [snowman], at: [(200, 255)])[0] > 200)
}

@Test func snowDrapesOverTheRoundedCorner() throws {
    var scene = world([back])
    scene.windows[0].pile.fill(ratio: 1)
    // 2 pt in from the left edge the surface has dropped about 8 pt below the window's top
    #expect(try alpha(scene, at: [(102, 207)])[0] > 100)
}

@Test func drawingMemoryIsReusedOnceTheGraphicsChipIsDoneWithIt() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let renderer = try Renderer(device: device, pixelFormat: .bgra8Unorm)
    let queue = try #require(device.makeCommandQueue())
    var scene = world([back])
    scene.windows[0].pile.fill(ratio: 1)
    func texture() throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 400, height: 400, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        return try #require(device.makeTexture(descriptor: descriptor))
    }
    func draw(_ scene: SnowWorld, into texture: MTLTexture) throws -> MTLCommandBuffer {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let buffer = try #require(queue.makeCommandBuffer())
        renderer.draw(scene, pass: pass, commandBuffer: buffer, viewSize: SIMD2(400, 400))
        return buffer
    }
    for _ in 0..<5 {
        let buffer = try draw(scene, into: texture())
        buffer.commit()
        buffer.waitUntilCompleted()
    }
    #expect(renderer.arenas.count == 1)

    // two frames waiting at once must not write over each other
    var bare = world([back])
    bare.windows[0].pile.fill(ratio: 0)
    let first = try texture()
    let a = try draw(scene, into: first), b = try draw(bare, into: texture())
    a.commit()
    b.commit()
    b.waitUntilCompleted()
    var pixel = [UInt8](repeating: 0, count: 4)
    first.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(200, 197, 1, 1), mipmapLevel: 0)
    #expect(pixel[3] > 200)
    #expect(renderer.arenas.count == 2)
}

@Test func aFrameTooBigForTheMemoryStillDrawsWhole() throws {
    var scene = world([back])
    flake(z: 0.5, in: &scene)
    var below = scene.flakes[0]
    below.position = SIMD2(200.5, 350.5)
    // enough flakes to outgrow the first buffer, with the one to look for last
    scene.flakes = Array(repeating: scene.flakes[0], count: 20_000) + [below]
    scene.windows[0].pile.fill(ratio: 1)
    let result = try alpha(scene, at: [(200, 350), (200, 197)])
    #expect(result[0] > 0)
    #expect(result[1] > 200)
}

// a hard edge turns a gently sloping surface into a row of little squares
@Test func thePilesTopEdgeFadesInsteadOfSteppingByWholePixels() throws {
    func edgeAlpha(height: Float) throws -> (edge: UInt8, body: UInt8, above: UInt8) {
        var scene = world([back])
        scene.windows[0].pile.h = scene.windows[0].pile.h.map { _ in height }
        // the surface lies at 200 - height; row 194 straddles it for the heights asked here
        let a = try alpha(scene, at: [(200, 194), (200, 197), (200, 192)])
        return (a[0], a[1], a[2])
    }
    let low = try edgeAlpha(height: 5.3), high = try edgeAlpha(height: 5.7)
    #expect(low.edge > 30 && low.edge < high.edge && high.edge < 230, "\(low.edge) \(high.edge)")
    #expect(low.body == 255 && high.body == 255)
    #expect(low.above == 0 && high.above == 0)
}

private let square = WindowSnapshot(id: 1, frame: Rect(x: 100, y: 200, w: 200, h: 100), corner: 0)

@Test func snowStaysOnTopOfASquareCorner() throws {
    var scene = world([square])
    scene.windows[0].pile.fill(ratio: 1)
    #expect(try alpha(scene, at: [(102, 207)])[0] == 0)
}

@Test func aSquareCornerHidesSnowRightIntoTheCorner() throws {
    var scene = world([square])
    flake(z: 0.95, at: SIMD2(101, 201), in: &scene)
    #expect(try alpha(scene, at: [(101, 201)])[0] == 0)
}

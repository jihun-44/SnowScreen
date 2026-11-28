import MetalKit
import SwiftUI

/// The transparent snow layer above the cards.
struct MetalSnowView: UIViewRepresentable {
    let model: SnowModel
    let paused: Bool

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.colorPixelFormat = .bgra8Unorm
        view.isUserInteractionEnabled = false
        view.preferredFramesPerSecond = 20
        view.contentScaleFactor = 1   // battery first: a quarter of the pixels, soft flakes hardly show it
        context.coordinator.prepare(view)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        if view.isPaused != paused {
            view.isPaused = paused
            if !paused {
                model.settle()
                context.coordinator.lastTime = nil
            }
        }
        view.isHidden = paused
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private let model: SnowModel
        private var renderer: Renderer?
        private var queue: MTLCommandQueue?
        var lastTime: CFTimeInterval?

        init(model: SnowModel) { self.model = model }

        func prepare(_ view: MTKView) {
            guard let device = view.device else { return }
            queue = device.makeCommandQueue()
            renderer = try? Renderer(device: device, pixelFormat: view.colorPixelFormat)
        }

        nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        nonisolated func draw(in view: MTKView) {
            MainActor.assumeIsolated { frame(in: view) }
        }

        private func frame(in view: MTKView) {
            // battery first: 20 frames a second for drifting snow, 60 while a card is being dragged
            view.preferredFramesPerSecond = Int(Pace.framesPerSecond(quick: model.isDragging))
            let now = CACurrentMediaTime()
            let elapsed = lastTime.map { now - $0 } ?? 1 / 60
            lastTime = now
            if elapsed > 0.5 { model.settle() }
            guard let renderer, let world = model.advance(dt: Pace.step(elapsed: elapsed)),
                  let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let buffer = queue?.makeCommandBuffer() else { return }
            renderer.draw(world, pass: pass, commandBuffer: buffer,
                          viewSize: SIMD2(Float(view.bounds.width), Float(view.bounds.height)))
            buffer.present(drawable)
            buffer.commit()
        }
    }
}

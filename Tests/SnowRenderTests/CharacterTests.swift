import Foundation
import QuartzCore
import Testing
@testable import SnowCore
@testable import SnowRender

private let art = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appending(path: "../../Resources/art").standardizedFileURL

@MainActor @Test func charactersAreSharpLayersPlacedFromTheTop() throws {
    let characters = try Characters(art: art)
    var look = Cat.Look()
    look.position = SIMD2(100, 150)
    characters.update(cat: look, visitors: [], height: 200)
    let shown = (characters.layer.sublayers ?? []).filter { !$0.isHidden }
    #expect(shown.count == 3)                                    // the cat and its two pupils
    #expect(shown[0].position == CGPoint(x: 100, y: 50) && shown[0].bounds.width == CGFloat(Cat.size.x))
    let image = shown[0].contents as! CGImage
    #expect(image.width == Int(Cat.size.x) * 2)                 // a pixel for every Retina pixel
    characters.update(cat: nil, visitors: [], height: 200)
    let left = (characters.layer.sublayers ?? []).filter { !$0.isHidden }.count
    #expect(left == 0)
}

@MainActor @Test func aSquashedCatStaysOnItsFeet() throws {
    let characters = try Characters(art: art)
    var look = Cat.Look()
    look.position = SIMD2(100, 150)
    look.squash = 0.2
    characters.update(cat: look, visitors: [], height: 200)
    let shown = (characters.layer.sublayers ?? []).filter { !$0.isHidden }
    #expect(abs(shown[0].frame.minY + 6) < 0.3 && abs(shown[0].frame.height - 89.6) < 0.01)    // feet where they were
}

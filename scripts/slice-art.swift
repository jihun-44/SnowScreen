// Cuts green-screen sheets into the app's pictures (feet at the bottom of each canvas).
//   swift scripts/slice-art.swift <cat poses> <cat run> <snowmen> <sleigh> <cat tricks> <cat jumps>
import AppKit

// pose sheet, left to right, top to bottom; nil is a picture that is not used
let poses: [String?] = [nil, nil, nil, "crouch", "roll", "rollKick", "play", nil]
let tricks = ["peek", "peek2", "sit", nil, "swipe", nil, "walk1", "walk2"]
let jumps = ["ready", "leap", "fly", "land", "rear", "paw", "dig", "shake"]
// Gemini's star in the lower right corner lies over a cat: where it is, grey goes back to fur
let watermark = (x: 1175...1270, y: 595...685)
let runs = ["run1", "run2", "run3", "run4", "run5", "run6"]

// the colour of each sheet's sticker border: nothing else is taken off
func white(_ r: Int, _ g: Int, _ b: Int) -> Bool { min(r, g, b) > 170 && max(r, g, b) - min(r, g, b) < 40 }
func cream(_ r: Int, _ g: Int, _ b: Int) -> Bool { r > 150 && g > 140 && r - b > 20 && g * 10 > r * 8 }
func pale(_ r: Int, _ g: Int, _ b: Int) -> Bool { min(r, g, b) > 90 && max(r, g, b) - min(r, g, b) < 45 }

func sheet(_ path: String, _ names: [String?], scale: Double, darken: Bool = false, depth: Int = 8,
           border: (Int, Int, Int) -> Bool = white, canvas: (w: Int, h: Int) = (176, 160), marked: Bool = false,
           mirrored: Set<String> = [], leftAligned: Set<String> = [], mounds: [Double] = []) {        // twice the size in points
    let image = NSImage(contentsOfFile: path)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let (w, h) = (image.width, image.height)
    var p = [UInt8](repeating: 0, count: w * h * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedLast.rawValue
    CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
              bitmapInfo: info)!.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    for i in 0..<w * h {                              // green screen to alpha, green spill taken off the edges
        let r = Int(p[i * 4]), g = Int(p[i * 4 + 1]), b = Int(p[i * 4 + 2])
        let key = g - max(r, b)
        let a = key <= 20 ? 255 : key >= 120 ? 0 : (120 - key) * 255 / 100
        p[i * 4] = UInt8(r * a / 255)
        p[i * 4 + 1] = UInt8(min(g, max(r, b)) * a / 255)
        p[i * 4 + 2] = UInt8(b * a / 255)
        p[i * 4 + 3] = UInt8(a)
    }
    if marked {
        for y in watermark.y where y < h {
            for x in watermark.x where x < w {
                let i = (y * w + x) * 4
                let (r, g, b) = (Int(p[i]), Int(p[i + 1]), Int(p[i + 2]))
                if p[i + 3] == 255, max(r, g, b) > 30, max(r, g, b) < 200, max(r, g, b) - min(r, g, b) < 28 {
                    (p[i], p[i + 1], p[i + 2]) = (14, 14, 16)
                }
            }
        }
    }
    // the sticker border: peel the pale band off the outside, stopping at the drawn outline
    var rim: [Int] = (0..<w * h).filter { p[$0 * 4 + 3] <= 40 }
    for _ in 0..<depth {
        var next: [Int] = []
        for i in rim {
            for n in [i - 1, i + 1, i - w, i + w] where n >= 0 && n < w * h && p[n * 4 + 3] > 40 {
                if border(Int(p[n * 4]), Int(p[n * 4 + 1]), Int(p[n * 4 + 2])) {
                    (p[n * 4], p[n * 4 + 1], p[n * 4 + 2], p[n * 4 + 3]) = (0, 0, 0, 0)
                    next.append(n)
                }
            }
        }
        rim = next
    }
    // the half-tones left between the border and the outline: fade them instead of leaving a fringe
    var fringe: [Int] = []
    for i in w..<w * h - w where p[i * 4 + 3] > 0 && [i - 1, i + 1, i - w, i + w].contains(where: { p[$0 * 4 + 3] == 0 })
        && Int(p[i * 4]) + Int(p[i * 4 + 1]) > 180 { fringe.append(i) }
    for i in fringe { for c in 0..<4 { p[i * 4 + c] /= 3 } }
    // the snow drawn under each snowman goes (the app draws its own): low down, only the bottom ball
    // stays, and gets back the outline the snow was covering
    if !mounds.isEmpty {
        for y in 610..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let d = mounds.map { pow((Double(x) - $0) / 160, 2) + pow(Double(y - 572) / 96, 2) }.min()!
                if d > 1 { for c in 0..<4 { p[i + c] = 0 } }
                else if d > 0.92, y > 630, p[i + 3] > 0 { (p[i], p[i + 1], p[i + 2], p[i + 3]) = (92, 118, 142, 255) }
            }
        }
    }
    if darken {                                       // grey fur down to the other sheet's black, gradually
        for i in 0..<w * h {
            let top = Int(max(p[i * 4], p[i * 4 + 1], p[i * 4 + 2]))
            guard top < 120 else { continue }
            let keep = 40 + max(0, top - 60)          // percent: 40 up to 60, then back to all by 120
            for c in 0..<3 { p[i * 4 + c] = UInt8(Int(p[i * 4 + c]) * keep / 100) }
        }
    }
    // the cat is black, so pale crumbs of the border still clinging beside black fur are left-overs
    if names.count > 2 {
        for _ in 0..<5 {
            var crumbs: [Int] = []
            for y in 6..<h - 6 {
                for x in 6..<w - 6 {
                    let i = y * w + x
                    let (r, g) = (Int(p[i * 4]), Int(p[i * 4 + 1]))
                    guard p[i * 4 + 3] > 0, r + g > 150, g * 10 > r * 7,
                          [i - 1, i + 1, i - w, i + w].contains(where: { p[$0 * 4 + 3] < 128 }),
                          (-5...5).contains(where: { dy in (-5...5).contains { dx in
                              let n = i + dy * w + dx
                              return p[n * 4 + 3] == 255 && max(p[n * 4], p[n * 4 + 1], p[n * 4 + 2]) < 30
                          } })
                    else { continue }
                    crumbs.append(i)
                }
            }
            for i in crumbs { for c in 0..<4 { p[i * 4 + c] = 0 } }
        }
    }
    // the separate pictures are the big connected blobs
    var label = [Int](repeating: 0, count: w * h)
    var blobs: [(id: Int, size: Int, x0: Int, y0: Int, x1: Int, y1: Int)] = []
    for start in 0..<w * h where p[start * 4 + 3] > 40 && label[start] == 0 {
        let id = blobs.count + 1
        var blob = (id: id, size: 0, x0: w, y0: h, x1: 0, y1: 0)
        var stack = [start]
        label[start] = id
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            blob.size += 1
            (blob.x0, blob.y0, blob.x1, blob.y1) = (min(blob.x0, x), min(blob.y0, y), max(blob.x1, x), max(blob.y1, y))
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && ny >= 0 && nx < w && ny < h && label[ny * w + nx] == 0 && p[(ny * w + nx) * 4 + 3] > 40 {
                label[ny * w + nx] = id
                stack.append(ny * w + nx)
            }
        }
        blobs.append(blob)
    }
    let big = blobs.filter { $0.size > 8000 }.sorted {
        abs($0.y0 - $1.y0) > h / 4 ? $0.y0 < $1.y0 : $0.x0 < $1.x0
    }
    precondition(big.count == names.count, "\(path): found \(big.count) pictures, expected \(names.count)")
    for (blob, name) in zip(big, names) {
        guard let name else { continue }
        let (cw, ch) = (blob.x1 - blob.x0 + 1, blob.y1 - blob.y0 + 1)
        var cut = [UInt8](repeating: 0, count: cw * ch * 4)
        for y in 0..<ch {
            for x in 0..<cw {
                let i = (y + blob.y0) * w + x + blob.x0
                if label[i] == blob.id { for c in 0..<4 { cut[(y * cw + x) * 4 + c] = p[i * 4 + c] } }
            }
        }
        let piece = CGContext(data: &cut, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
                              space: space, bitmapInfo: info)!.makeImage()!
        let (dw, dh) = (Double(cw) * scale, Double(ch) * scale)
        precondition(dw <= Double(canvas.w) && dh <= Double(canvas.h), "\(name) does not fit: \(dw) x \(dh)")
        let out = CGContext(data: nil, width: canvas.w, height: canvas.h, bitsPerComponent: 8,
                            bytesPerRow: canvas.w * 4, space: space, bitmapInfo: info)!
        out.interpolationQuality = .high
        if mirrored.contains(name) {
            out.translateBy(x: Double(canvas.w), y: 0)
            out.scaleBy(x: -1, y: 1)
        }
        // a peeking cat holds on to the screen's edge
        out.draw(piece, in: CGRect(x: leftAligned.contains(name) ? 0 : (Double(canvas.w) - dw) / 2, y: 0,
                                   width: dw, height: dh))
        let png = NSBitmapImageRep(cgImage: out.makeImage()!).representation(using: .png, properties: [:])!
        try! png.write(to: URL(fileURLWithPath: "Resources/art/\(name).png"))
        print(name, cw, ch, "->", Int(dw), Int(dh))
    }
}

/// A cut picture's pixels, and where its two yellow eyes are (pixels from the top left, left one first).
func eyes(of name: String) -> (context: CGContext, image: CGImage, eyes: [(x: Double, y: Double, rx: Double, ry: Double)]) {
    let image = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "Resources/art/\(name).png")))!.cgImage!
    let (w, h) = (image.width, image.height)
    let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let p = context.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    var seen = [Bool](repeating: false, count: w * h)
    func yellow(_ i: Int) -> Bool { p[i * 4] > 200 && p[i * 4 + 1] > 160 && p[i * 4 + 2] < 130 && p[i * 4 + 3] == 255 }
    var found: [(x0: Int, y0: Int, x1: Int, y1: Int, size: Int)] = []
    for start in 0..<w * h * 2 / 3 where !seen[start] && yellow(start) {
        var eye = (x0: w, y0: h, x1: 0, y1: 0, size: 0), stack = [start]
        seen[start] = true
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            eye = (min(eye.x0, x), min(eye.y0, y), max(eye.x1, x), max(eye.y1, y), eye.size + 1)
            for n in [i - 1, i + 1, i - w, i + w] where n >= 0 && n < w * h && !seen[n] && yellow(n) {
                seen[n] = true
                stack.append(n)
            }
        }
        found.append(eye)
    }
    let two = found.sorted { $0.size > $1.size }.prefix(2).sorted { $0.x0 < $1.x0 }
    return (context, image, two.map {
        (Double($0.x0 + $0.x1 + 1) / 2, Double($0.y0 + $0.y1 + 1) / 2,
         Double($0.x1 - $0.x0 + 1) / 2, Double($0.y1 - $0.y0 + 1) / 2)
    })
}

func save(_ image: CGImage, _ name: String) {
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "Resources/art/\(name).png"))
}

/// "blink" is "sit" with its eyes painted over. Prints where the eyes are, for `Cat.eyeCentres`.
func finishSitting() {
    let sit = eyes(of: "sit")
    let (w, h) = (sit.image.width, sit.image.height)
    for eye in sit.eyes {
        print("eye centre (pt):", (eye.x - Double(w) / 2) / 2, (eye.y - Double(h) / 2) / 2)
        let y = Double(h) - eye.y, rx = eye.rx + 1.5, ry = eye.ry + 1.5
        sit.context.setFillColor(CGColor(srgbRed: 0.055, green: 0.055, blue: 0.063, alpha: 1))
        sit.context.fillEllipse(in: CGRect(x: eye.x - rx, y: y - ry, width: rx * 2, height: ry * 2))
        sit.context.setStrokeColor(CGColor(srgbRed: 0.6, green: 0.6, blue: 0.65, alpha: 1))
        sit.context.setLineWidth(2)
        sit.context.setLineCap(.round)
        sit.context.addArc(center: CGPoint(x: eye.x, y: y + ry * 0.45), radius: rx * 0.8,
                           startAngle: .pi * 1.2, endAngle: .pi * 1.8, clockwise: false)
        sit.context.strokePath()
    }
    save(sit.context.makeImage()!, "blink")
}

let args = CommandLine.arguments
try! FileManager.default.createDirectory(atPath: "Resources/art", withIntermediateDirectories: true)
sheet(args[1], poses, scale: 0.49, depth: 10, border: cream)
sheet(args[2], runs.map { $0 }, scale: 0.62, darken: true, depth: 5, border: pale)   // drawn smaller, and greyer
sheet(args[3], ["snowman", "headless"], scale: 0.245, canvas: (112, 156), mounds: [359, 982])
sheet(args[4], ["sleigh"], scale: 0.325, depth: 11, canvas: (440, 160))
sheet(args[5], tricks, scale: 0.5, border: cream, marked: true, mirrored: ["walk2"], leftAligned: ["peek", "peek2"])
sheet(args[6], jumps.map { $0 }, scale: 0.5, border: cream, marked: true)
finishSitting()

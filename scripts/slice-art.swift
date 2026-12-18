// Cuts green-screen sheets into the app's pictures (feet at the bottom of each canvas).
//   swift scripts/slice-art.swift [hang=<5 hanging>] [act=, peek=, run=, walk=, idle=, stand=, jump=, roll=, swing=<8 frames each>] [snowman=<sheet>]
// Only the sheets named are cut again.
import AppKit

// Which pose of which sheet each of the cat's pictures is, until every motion has drawings of its own.
// Sheets run left to right, top to bottom.
let acts = ["dig", "dig2", "paw2", "paw", "shake", "shake2", "fall", "fall2"]
let peeks = ["peek", "peek2", "peek3", "peek4", "play", "play2", "play3", "play4"]   // the last four with a snowball
let jumps = ["ready", "ready2", "leap", "soar", "fly", "drop", "land", "land2"]
let idle: [String?] = ["sit", "half", "blink", nil, "lookLeft", "lookRight", "lookUp", "tilt"]
let runs = (1...8).map { "run\($0)" }
let walks: [String?] = [nil] + (1...7).map { "walk\($0)" }     // the sheet's first cat is lying down
let rises = (1...8).map { "rise\($0)" }, rolls = (1...8).map { "roll\($0)" }
let hanging: [String?] = [nil, nil, "hang3", nil, "pet"]
let swings: [String?] = ["swing1", "swing2", "swing3", nil, nil, "swing6", "swing7", nil]
let hangingCopies = ["pet": ["swipe"]]

// the colour of each sheet's sticker border: nothing else is taken off
func white(_ r: Int, _ g: Int, _ b: Int) -> Bool { min(r, g, b) > 170 && max(r, g, b) - min(r, g, b) < 40 }
func cream(_ r: Int, _ g: Int, _ b: Int) -> Bool { r > 150 && g > 140 && r - b > 20 && g * 10 > r * 8 }
func pale(_ r: Int, _ g: Int, _ b: Int) -> Bool { min(r, g, b) > 90 && max(r, g, b) - min(r, g, b) < 45 }

func sheet(_ path: String, _ names: [String?], scale: Double, depth: Int = 8,
           border: (Int, Int, Int) -> Bool = white, canvas: (w: Int, h: Int) = (176, 224),
           watermark: (x: ClosedRange<Int>, y: ClosedRange<Int>)? = nil, copies: [String: [String]] = [:],
           leftAligned: Set<String> = [], steady: Bool = false, centred: Bool = false, byPaws: Bool = false, mounds: [Double] = []) {        // twice the size in points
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
    if let watermark {      // Gemini's star: where it lies over black fur, grey goes back to fur
        for y in watermark.y where y < h {
            for x in watermark.x where x < w {
                let i = (y * w + x) * 4
                let (r, g, b) = (Int(p[i]), Int(p[i + 1]), Int(p[i + 2]))
                if p[i + 3] == 255, max(r, g, b) > 30, max(r, g, b) < 200, max(r, g, b) - min(r, g, b) < 28 {
                    (p[i], p[i + 1], p[i + 2]) = (1, 1, 2)
                }
                // and where it lies over the red bow, take its white back out (the bow's green is about 35)
                if p[i + 3] == 255, (60...170).contains(g), abs(g - b) < 30, r - g > 50 {
                    let white = Double(g - 35) / 220
                    let clean = { (c: Int) in UInt8(max(0, min(255, (Double(c) - 255 * white) / (1 - white)))) }
                    (p[i], p[i + 1], p[i + 2]) = (clean(r), clean(g), clean(b))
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
    var big = blobs.filter { $0.size > 8000 }.sorted {
        abs($0.y0 - $1.y0) > h / 4 ? $0.y0 < $1.y0 : $0.x0 < $1.x0
    }
    // a hat knocked off, a drop of sweat, motion lines: small pieces go with the picture they are beside
    var owner = [Int: Int]()
    for blob in blobs where blob.size > 40 && blob.size <= 8000 {
        if let i = big.indices.first(where: {
            blob.x1 > big[$0].x0 - 30 && blob.x0 < big[$0].x1 + 30 && blob.y1 > big[$0].y0 - 90 && blob.y0 < big[$0].y1 + 30
        }) { owner[blob.id] = i }
    }
    for blob in blobs {
        guard let i = owner[blob.id] else { continue }
        (big[i].x0, big[i].y0, big[i].x1, big[i].y1) = (min(big[i].x0, blob.x0), min(big[i].y0, blob.y0),
                                                        max(big[i].x1, blob.x1), max(big[i].y1, blob.y1))
    }
    precondition(big.count == names.count, "\(path): found \(big.count) pictures, expected \(names.count)")
    // where a picture's eyes are, from its left side: a moving cat's head is held still by them
    func eyes(_ n: Int) -> Double {
        var sum = 0, count = 0
        for y in big[n].y0...big[n].y1 {
            for x in big[n].x0...big[n].x1 where label[y * w + x] == big[n].id {
                let i = (y * w + x) * 4
                if p[i] > 225, p[i + 1] > 210, p[i + 2] > 120, p[i + 2] < 215 { sum += x - big[n].x0; count += 1 }
            }
        }
        precondition(count > 100, "\(path): no eyes in picture \(n)")
        return Double(sum) / Double(count)
    }
    // where its weight is, from its left side
    func weight(_ n: Int) -> Double {
        var sum = 0, count = 0
        for y in big[n].y0...big[n].y1 {
            for x in big[n].x0...big[n].x1 where label[y * w + x] == big[n].id { sum += x - big[n].x0; count += 1 }
        }
        return Double(sum) / Double(count)
    }
    let used = names.indices.filter { names[$0] != nil }
    // how far ahead of its weight the eyes are, on average: a running cat's body then sits where a still one's does
    let lean = !steady ? 0 : used.reduce(0.0) { $0 + eyes($1) - weight($1) } / Double(used.count)
    // if the widest would hang over the left side, the whole set moves over together
    let shift = !steady ? 0 : max(0, -used.map { Double(canvas.w) / 2 + (lean - eyes($0)) * scale }.min()!)
    for (n, (blob, name)) in zip(big, names).enumerated() {
        guard let name else { continue }
        let (cw, ch) = (blob.x1 - blob.x0 + 1, blob.y1 - blob.y0 + 1)
        var cut = [UInt8](repeating: 0, count: cw * ch * 4)
        for y in 0..<ch {
            for x in 0..<cw {
                let i = (y + blob.y0) * w + x + blob.x0
                if label[i] == blob.id || owner[label[i]] == n { for c in 0..<4 { cut[(y * cw + x) * 4 + c] = p[i * 4 + c] } }
            }
        }
        let piece = CGContext(data: &cut, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
                              space: space, bitmapInfo: info)!.makeImage()!
        let (dw, dh) = (Double(cw) * scale, Double(ch) * scale)
        precondition(dw <= Double(canvas.w) && dh <= Double(canvas.h), "\(name) does not fit: \(dw) x \(dh)")
        let out = CGContext(data: nil, width: canvas.w, height: canvas.h, bitsPerComponent: 8,
                            bytesPerRow: canvas.w * 4, space: space, bitmapInfo: info)!
        out.interpolationQuality = .high
        // a peeking cat holds on to the screen's edge
        var (left, up) = ((Double(canvas.w) - dw) / 2, 0.0)
        if steady {      // eyes at one place, and as high off the row's ground as they were drawn
            left = Double(canvas.w) / 2 + (lean - eyes(n)) * scale + shift
            let ground = big.filter { abs($0.y0 - blob.y0) <= h / 4 }.map(\.y1).max()!
            up = Double(ground - blob.y1) * scale
            precondition(left >= 0 && left + dw <= Double(canvas.w), "\(name) is cut off: \(left), \(dw)")
        }
        if centred {     // by its weight, not its outline: a tail out to one side must not shift the body
            var sum = 0, count = 0
            for y in 0..<ch { for x in 0..<cw where cut[(y * cw + x) * 4 + 3] > 128 { sum += x; count += 1 } }
            left = min(max(Double(canvas.w) / 2 - Double(sum) / Double(count) * scale, 0), Double(canvas.w) - dw)
        }
        if byPaws {      // hanging: the two paws at the top stay where the cursor is
            let tops = (blob.y0...blob.y0 + 40).flatMap { y in (blob.x0...blob.x1).filter { label[y * w + $0] == blob.id } }
            let middle = Double(tops.reduce(0, +)) / Double(tops.count) - Double(blob.x0)
            (left, up) = (Double(canvas.w) / 2 - middle * scale, Double(canvas.h) - dh - 2)
            precondition(left >= 0 && left + dw <= Double(canvas.w) && up >= 0, "\(name) is cut off: \(left), \(dw), \(up)")
        }
        out.draw(piece, in: CGRect(x: left, y: up, width: dw, height: dh))
        for target in [name] + (copies[name] ?? []) {
            var picture = out.makeImage()!
            if leftAligned.contains(target) {       // a peeking cat holds on to the screen's edge
                let side = CGContext(data: nil, width: canvas.w, height: canvas.h, bitsPerComponent: 8,
                                     bytesPerRow: canvas.w * 4, space: space, bitmapInfo: info)!
                side.draw(picture, in: CGRect(x: -(Double(canvas.w) - dw) / 2, y: 0,
                                              width: Double(canvas.w), height: Double(canvas.h)))
                picture = side.makeImage()!
            }
            let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])!
            try! png.write(to: URL(fileURLWithPath: "Resources/art/\(target).png"))
        }
        print(name, cw, ch, "->", Int(dw), Int(dh))
    }
}

let given = Dictionary(uniqueKeysWithValues: CommandLine.arguments.dropFirst().map { argument -> (String, String) in
    let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
    precondition(parts.count == 2, "expected name=path, not \(argument)")
    return (parts[0], parts[1])
})
try! FileManager.default.createDirectory(atPath: "Resources/art", withIntermediateDirectories: true)
// drawn without a sticker border, so nothing is peeled: it would eat the snow
if let path = given["act"] {
    sheet(path, acts.map { $0 }, scale: 0.5, depth: 0, watermark: (1180...1260, 595...690), centred: true)
}
if let path = given["peek"] {
    sheet(path, peeks.map { $0 }, scale: 0.5, depth: 0, watermark: (1180...1260, 595...690),
          leftAligned: ["peek", "peek2", "peek3", "peek4"])
}
if let path = given["jump"] {
    sheet(path, jumps.map { $0 }, scale: 0.54, watermark: (1180...1260, 595...690))
}
if let path = given["idle"] { sheet(path, idle, scale: 0.42, watermark: (1180...1260, 595...690), centred: true) }
if let path = given["stand"] { sheet(path, rises.map { $0 }, scale: 0.42, watermark: (1180...1260, 595...690), centred: true) }
if let path = given["roll"] { sheet(path, rolls.map { $0 }, scale: 0.54, watermark: (1180...1260, 595...690), centred: true) }
if let path = given["run"] {
    sheet(path, runs.map { $0 }, scale: 0.5, watermark: (1180...1260, 595...690), steady: true)
}
if let path = given["walk"] {
    sheet(path, walks, scale: 0.5, watermark: (1180...1260, 595...690), steady: true)
}
if let path = given["hang"] {
    sheet(path, hanging, scale: 0.43, depth: 16, border: cream, watermark: (1335...1405, 495...570),
          copies: hangingCopies)
}
if let path = given["swing"] {
    sheet(path, swings, scale: 0.65, canvas: (224, 224), watermark: (1195...1250, 610...665), byPaws: true)
}
if let path = given["snowman"] {
    sheet(path, ["snowman", "headless"], scale: 0.245, canvas: (112, 156), mounds: [359, 982])
}

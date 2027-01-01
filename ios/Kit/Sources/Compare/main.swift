// The game's renderer on the Mac, without a simulator or a window. `just ios-compare` calls it.
//   Compare stills <folder of a pack> <stills.json> <out>
//   Compare sheets <one folder> <other folder> <out>
import CoreGraphics
import Drawing
import Foundation
import Game
import ImageIO
import Metal
import Rendering
import UniformTypeIdentifiers

func image(_ pixels: [UInt8], _ w: Int, _ h: Int) -> CGImage {
    CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}
func save(_ image: CGImage, _ url: URL) throws {
    guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw RenderingError("\(url.path) can’t be written") }
    CGImageDestinationAddImage(d, image, nil)
    guard CGImageDestinationFinalize(d) else { throw RenderingError("\(url.path) can’t be written") }
}
func read(_ url: URL) throws -> (pixels: [UInt8], w: Int, h: Int) {
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw RenderingError("\(url.path) can’t be read") }
    var pixels = [UInt8](repeating: 0, count: i.width * i.height * 4)
    pixels.withUnsafeMutableBytes {
        CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    }
    return (pixels, i.width, i.height)
}

func makeSheets(_ one: URL, _ other: URL, _ out: URL) throws {
    for file in try FileManager.default.contentsOfDirectory(atPath: one.path).sorted() where file.hasSuffix(".png") {
        let a = try read(one.appendingPathComponent(file)), b = try read(other.appendingPathComponent(file))
        guard a.w == b.w, a.h == b.h else { throw RenderingError("\(file) has two sizes") }
        // Side by side, and then how far they are apart, eight times as strong.
        var sheet = [UInt8](repeating: 0, count: a.w * 3 * a.h * 4), sum = 0, most = 0, off = 0
        for y in 0 ..< a.h { for x in 0 ..< a.w {
            let i = (y * a.w + x) * 4
            var worst = 0
            for c in 0 ..< 3 {
                let d = abs(Int(a.pixels[i + c]) - Int(b.pixels[i + c]))
                sum += d
                worst = max(worst, d)
                sheet[(y * a.w * 3 + x) * 4 + c] = a.pixels[i + c]
                sheet[(y * a.w * 3 + a.w + x) * 4 + c] = b.pixels[i + c]
                sheet[(y * a.w * 3 + 2 * a.w + x) * 4 + c] = UInt8(min(255, d * 8))
            }
            most = max(most, worst)
            if worst > 8 { off += 1 }
        } }
        let n = a.w * a.h
        print(String(format: "%@  mean %.2f of 255, most %d, %.2f%% of the pixels are off by more than 8", file.padding(toLength: 22, withPad: " ", startingAt: 0), Double(sum) / Double(n * 3), most, Double(off) / Double(n) * 100))
        try save(image(sheet, a.w * 3, a.h), out.appendingPathComponent(file))
    }
}

extension Textures {
    /// Takes or paints these pictures, whose files are in a folder.
    func have(_ arts: Set<Art>, from folder: URL) throws {
        for art in arts where !has(art) {
            func file(_ art: Art) throws -> Data { try Data(contentsOf: folder.appending(path: art.path!)) }
            if art.path != nil { try keep(file(art), as: art) } else if art.isPaintedAhead {
                _ = try paint(art, from: Dictionary(uniqueKeysWithValues: art.parts.map { ($0, try file($0)) }))
            } else { draw(art) }
        }
    }
}

/// The collection, after all that the still has the player do. load hears of the pictures that it wants.
func play(_ steps: [Still.Step], _ shelf: Shelf, view: Viewport, load: @escaping (Set<Art>) throws -> Void) throws -> Picture {
    var failure: (any Error)?
    func have(_ arts: Set<Art>) { do { try load(arts) } catch { failure = error } }
    let tabs = Tabs(view: view, seed: 1, listener: .init(
        took: {}, chose: { _ in }, letOut: {}, seen: { _ in }, finished: {}, arrived: { _, _ in }, felt: { _ in }, told: { _ in },
        wanted: { arts, done in
            have(arts)
            done([])
        },
        forgot: { _ in }
    ))
    tabs.turn(to: .collection)
    tabs.show(HomeInfo(store: .init(nextPurchase: 1, coinPrice: 60, lanes: [])), shelf)
    have(tabs.collected)
    for step in steps {
        if case let .collection(page) = tabs.screen {
            if let i = step.spine { tabs.press(page.buttons[i].id) }
            if let i = step.pocket { tabs.press(page.buttons[i].id) }
        }
        if let by = step.turn { tabs.press(.turn(by)) }
        if let drag = step.drag {
            tabs.down(Touch(x: drag.x, y: drag.y, t: 0))
            tabs.move(Touch(x: drag.x + drag.z, y: drag.y, t: 1))
        }
        for _ in 0 ..< Int((step.seconds * 60).rounded()) { tabs.step(1 / 60) }
    }
    if let failure { throw failure }
    var picture = tabs.picture
    picture.sparks = []
    return picture
}

func drawStills(of pack: URL, _ stills: URL, _ out: URL) throws {
    let files = try JSONDecoder().decode(Still.Files.self, from: Data(contentsOf: pack.appending(path: "pack.json")))
    let shelf = try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: pack.appending(path: "shelf.json")))
    let renderer = try Renderer()
    for art in files.all { try renderer.textures.keep(Data(contentsOf: pack.appending(path: art.path!)), as: art) }
    // The web's pictures have this size, and begin below the status bar. The tabs are those of the web game as an app.
    let view = Viewport(width: 402, height: 812, top: 0, bottom: 89), w = Int(view.width) * 2, h = Int(view.height) * 2
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: w, height: h, mipmapped: false)
    d.usage = .renderTarget
    d.storageMode = .shared
    let texture = renderer.device.makeTexture(descriptor: d)!
    for still in try JSONDecoder().decode([Still].self, from: Data(contentsOf: stills)) {
        let picture = try still.collection.map { try play($0, shelf, view: view) { try renderer.textures.have($0, from: pack) } } ?? still.picture(of: files, view: view)
        let commands = renderer.draw(picture, view: view, into: texture)
        commands?.waitUntilCompleted()
        if let error = commands?.error { throw error }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        try save(image(pixels, w, h), out.appending(path: "\(still.name).png"))
    }
}

do {
    let args = CommandLine.arguments
    guard args.count == 5 else { throw RenderingError("see the top of Sources/Compare/main.swift for what to call it with") }
    let (one, other, out) = (URL(filePath: args[2]), URL(filePath: args[3]), URL(filePath: args[4]))
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    switch args[1] {
    case "stills": try drawStills(of: one, other, out)
    case "sheets": try makeSheets(one, other, out)
    default: throw RenderingError("there is no command \(args[1])")
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}

// The game's renderer on the Mac, without Xcode, a simulator or a window. ios/scripts builds and calls it.
//   pictures scenes <art> <shader> <out> [scene...]
//   pictures stills <art> <shader> <out> <stills.json>
//   pictures compare <one folder> <other folder> <out>
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

func image(_ pixels: [UInt8], _ w: Int, _ h: Int) -> CGImage {
    CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}
func save(_ image: CGImage, _ url: URL) throws {
    guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw GameError("\(url.path) can’t be written") }
    CGImageDestinationAddImage(d, image, nil)
    guard CGImageDestinationFinalize(d) else { throw GameError("\(url.path) can’t be written") }
}
func read(_ url: URL) throws -> (pixels: [UInt8], w: Int, h: Int) {
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw GameError("\(url.path) can’t be read") }
    var pixels = [UInt8](repeating: 0, count: i.width * i.height * 4)
    pixels.withUnsafeMutableBytes {
        CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    }
    return (pixels, i.width, i.height)
}

func compare(_ one: URL, _ other: URL, _ out: URL) throws {
    for file in try FileManager.default.contentsOfDirectory(atPath: one.path).sorted() where file.hasSuffix(".png") {
        let a = try read(one.appendingPathComponent(file)), b = try read(other.appendingPathComponent(file))
        guard a.w == b.w, a.h == b.h else { throw GameError("\(file) has two sizes") }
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

func main() throws {
    let args = CommandLine.arguments.dropFirst().map { $0 }
    func url(_ i: Int) throws -> URL {
        guard i < args.count else { throw GameError("usage: see the top of ios/Tools/main.swift") }
        return URL(fileURLWithPath: args[i])
    }
    let out = try url(3)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    if args[0] == "compare" { return try compare(try url(1), try url(2), out) }

    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw GameError("this Mac has no Metal") }
    let library = try device.makeLibrary(source: String(contentsOf: try url(2), encoding: .utf8), options: nil)
    let art = try Art(folder: try url(1), device: device, queue: queue)
    let renderer = try Renderer(device: device, queue: queue, library: library, art: art)
    let view = Viewport(), w = Int(view.width) * 2, h = Int(view.height) * 2
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: w, height: h, mipmapped: false)
    d.usage = .renderTarget
    d.storageMode = .shared
    let texture = device.makeTexture(descriptor: d)!

    func shoot(_ name: String, _ picture: Picture) throws {
        let commands = renderer.draw(picture, view: view, into: texture)
        commands?.waitUntilCompleted()
        if let error = commands?.error { throw error }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        try save(image(pixels, w, h), out.appendingPathComponent("\(name).png"))
        print("\(name).png")
    }
    switch args[0] {
    case "stills":
        for still in try JSONDecoder().decode([Still].self, from: Data(contentsOf: try url(4))) { try shoot(still.name, still.picture(art, view: view)) }
    case "scenes":
        for name in args.count > 4 ? Array(args[4...]) : GameScene.all.map(\.name) {
            guard let scene = GameScene.named(name) else { throw GameError("there is no scene \(name). There are \(GameScene.all.map(\.name).joined(separator: ", "))") }
            let opening = Opening(art: art, seed: 1)
            scene.play(opening)
            try shoot(name, opening.picture)
        }
    default: throw GameError("no such command: \(args[0])")
    }
}

do { try main() } catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}

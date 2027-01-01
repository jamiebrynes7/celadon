import CoreGraphics
import Drawing
import Foundation
import ImageIO
import Metal
import simd

public struct RenderingError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Draws a Picture. The structs are mirrored in Shaders.metal.
public final class Renderer {
    private struct Frame {
        var viewProjection: float4x4, environment: float4x4
        var eye: SIMD4<Float>, light: SIMD4<Float>
    }
    private struct CardLook { var model: float4x4, eye: SIMD4<Float>, look: SIMD4<Float> }
    private struct SheetLook { var model: float4x4, look: SIMD4<Float> }
    private struct BackdropLook { var tint: SIMD4<Float>, state: SIMD4<Float>, tilt: SIMD4<Float> }
    private struct GlowLook { var model: float4x4, colour: SIMD4<Float>, state: SIMD4<Float> }
    private struct FlatLook { var model: float4x4, size: SIMD2<Float>, a = SIMD4<Float>(), b = SIMD4<Float>(), c = SIMD4<Float>() }
    private struct EnamelLook { var model: float4x4, colour: SIMD4<Float>, state: SIMD4<Float> }
    private struct Mesh { var vertices: MTLBuffer, indices: MTLBuffer, count: Int }
    private enum Side: Int { case front = 0, back = 2 }

    public static let format = MTLPixelFormat.bgra8Unorm
    private static let samples = 4
    /// The most sparks that a picture may have.
    private static let mostSparks = 512
    /// As far across as a pack is torn, which is a little beyond its edge.
    private static let torn: Float = 1.06

    public let device: MTLDevice
    public let textures: Textures
    private let queue: MTLCommandQueue

    private let backdrop, sheet, far, face, edge, mouth, burst, spark: MTLRenderPipelineState
    private let table, veil, shadow, leak, bed, fan, enamel: MTLRenderPipelineState
    private let wall, hook, cast, stock, shade, label, hanger, dark: MTLRenderPipelineState
    private let tested, untested, cleared, seen: MTLDepthStencilState
    private let faceMesh, backMesh, edgeMesh, halfMesh, hubMesh, pegMesh, holderMesh: Mesh
    private let sheets: [Mesh] // front body, front strip, back body, back strip
    private let wrinkle, blank: MTLTexture
    private let studio: Studio
    private var colour: MTLTexture?, depth: MTLTexture?
    private var sparkBuffers: [MTLBuffer]
    private var turn = 0
    /// Three frames may be under way, and each has its own buffer of sparks.
    private let room = DispatchSemaphore(value: 3)

    /// Throws if the device has no Metal.
    public convenience init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw RenderingError("This device has no Metal") }
        try self.init(device: device, library: Renderer.library(device))
    }

    /// Xcode compiles the shaders into the package's bundle. `swift build` may only copy them there.
    private static func library(_ device: MTLDevice) throws -> MTLLibrary {
        if let library = try? device.makeDefaultLibrary(bundle: .module) { return library }
        guard let source = Bundle.module.url(forResource: "Shaders", withExtension: "metal") else { throw RenderingError("The shaders are missing") }
        return try device.makeLibrary(source: String(contentsOf: source, encoding: .utf8), options: nil)
    }

    private init(device: MTLDevice, library: MTLLibrary) throws {
        guard let queue = device.makeCommandQueue() else { throw RenderingError("Metal gave no queue") }
        self.device = device
        self.queue = queue
        textures = Textures(device: device, queue: queue)
        guard let file = Bundle.module.url(forResource: "wrinkle", withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RenderingError("The foil’s wrinkles are missing") }
        wrinkle = try textures.make(image, isColour: false)
        studio = try Studio(device: device, queue: queue, library: library)

        enum Blending { case none, coverage, add, hidden, cover, multiply }
        func pipeline(_ vertex: String, _ fragment: String, _ blending: Blending = .none) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = fragment
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.rasterSampleCount = Renderer.samples
            d.depthAttachmentPixelFormat = .depth32Float
            let c = d.colorAttachments[0]!
            c.pixelFormat = Renderer.format
            switch blending {
            case .none: break
            case .coverage: d.isAlphaToCoverageEnabled = true
            case .hidden: c.writeMask = []
            case .cover:
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .sourceAlpha
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            case .multiply:
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .zero
                c.destinationRGBBlendFactor = .sourceColor
                c.sourceAlphaBlendFactor = .zero
                c.destinationAlphaBlendFactor = .one
            case .add:
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one
                c.destinationRGBBlendFactor = .one
                c.sourceAlphaBlendFactor = .zero
                c.destinationAlphaBlendFactor = .one
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        backdrop = try pipeline("screen_vertex", "backdrop_fragment")
        sheet = try pipeline("sheet_vertex", "sheet_fragment")
        far = try pipeline("screen_far", "nothing", .hidden)
        face = try pipeline("face_vertex", "face_fragment", .coverage)
        edge = try pipeline("edge_vertex", "edge_fragment")
        mouth = try pipeline("mouth_vertex", "mouth_fragment", .add)
        burst = try pipeline("burst_vertex", "burst_fragment", .add)
        spark = try pipeline("spark_vertex", "spark_fragment", .add)
        table = try pipeline("flat_vertex", "table_fragment")
        veil = try pipeline("flat_vertex", "veil_fragment", .cover)
        shadow = try pipeline("flat_vertex", "shadow_fragment", .multiply)
        leak = try pipeline("flat_vertex", "leak_fragment", .add)
        bed = try pipeline("flat_vertex", "bed_fragment")
        fan = try pipeline("flat_vertex", "fan_fragment", .add)
        enamel = try pipeline("enamel_vertex", "enamel_fragment")
        wall = try pipeline("flat_vertex", "wall_fragment")
        hook = try pipeline("enamel_vertex", "chrome_fragment")
        cast = try pipeline("flat_vertex", "cast_fragment", .cover)
        stock = try pipeline("flat_vertex", "stock_fragment")
        shade = try pipeline("flat_vertex", "stock_fragment", .cover)
        label = try pipeline("flat_vertex", "sign_fragment", .cover)
        hanger = try pipeline("flat_vertex", "sign_fragment", .coverage)
        dark = try pipeline("flat_vertex", "dark_fragment", .cover)

        func depthState(_ compare: MTLCompareFunction, writes: Bool) -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: d)!
        }
        tested = depthState(.lessEqual, writes: true)
        seen = depthState(.lessEqual, writes: false)
        untested = depthState(.always, writes: false)
        cleared = depthState(.always, writes: true)

        func mesh(_ shape: Shapes.Shape) -> Mesh {
            Mesh(vertices: device.makeBuffer(bytes: shape.vertices, length: shape.vertices.count * MemoryLayout<SIMD4<Float>>.stride)!,
                 indices: device.makeBuffer(bytes: shape.indices, length: shape.indices.count * 2)!, count: shape.indices.count)
        }
        faceMesh = mesh(Shapes.face(isBack: false))
        backMesh = mesh(Shapes.face(isBack: true))
        edgeMesh = mesh(Shapes.edge())
        halfMesh = mesh(Shapes.ballHalf())
        hubMesh = mesh(Shapes.ballHub())
        pegMesh = mesh(Shapes.peg())
        holderMesh = mesh(Shapes.holder())
        sheets = [(1, false), (1, true), (-1, false), (-1, true)].map { mesh(Shapes.sheet(side: $0, isStrip: $1)) }
        sparkBuffers = (0 ..< 3).map { _ in device.makeBuffer(length: Renderer.mostSparks * MemoryLayout<Picture.Spark>.stride)! }

        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        blank = device.makeTexture(descriptor: d)!
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [0, 0, 0, 255] as [UInt8], bytesPerRow: 4)
    }

    private func makeTargets(_ width: Int, _ height: Int) {
        if let colour, colour.width == width, colour.height == height { return }
        func target(_ format: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            d.textureType = .type2DMultisample
            d.sampleCount = Renderer.samples
            d.usage = .renderTarget
            // Neither outlives the pass, so on Apple's chips they need no memory.
            #if targetEnvironment(simulator)
            d.storageMode = .private
            #else
            d.storageMode = device.supportsFamily(.apple2) ? .memoryless : .private
            #endif
            return device.makeTexture(descriptor: d)!
        }
        colour = target(Renderer.format)
        depth = target(.depth32Float)
    }

    /// Draws into a texture. present is called before the commands are committed.
    @discardableResult
    public func draw(_ picture: Picture, view: Viewport, into texture: MTLTexture, present: (MTLCommandBuffer) -> Void = { _ in }) -> MTLCommandBuffer? {
        makeTargets(texture.width, texture.height)
        let pass = MTLRenderPassDescriptor()
        let c = pass.colorAttachments[0]!
        c.texture = colour
        c.resolveTexture = texture
        c.loadAction = .clear
        c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        c.storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        room.wait()
        guard let commands = queue.makeCommandBuffer(), let e = commands.makeRenderCommandEncoder(descriptor: pass) else {
            room.signal()
            return nil
        }
        encode(picture, view: view, pixels: Float(texture.height), e)
        e.endEncoding()
        present(commands)
        let room = room
        commands.addCompletedHandler { @Sendable _ in room.signal() }
        commands.commit()
        return commands
    }

    private func encode(_ picture: Picture, view: Viewport, pixels: Float, _ e: MTLRenderCommandEncoder) {
        var away = matrix_identity_float4x4
        away[3] = SIMD4(-picture.eye, 1)
        var frame = Frame(
            viewProjection: perspective(fov: Viewport.fov, aspect: view.aspect, near: 1, far: 120) * away,
            environment: turning(picture.environment).transpose,
            eye: SIMD4(picture.eye, 1),
            light: [picture.light.x, picture.light.y, picture.time, Viewport.pointScale(pixels: pixels)]
        )
        e.setFrontFacing(.counterClockwise)
        e.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        e.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)

        if let b = picture.backdrop {
            var look = BackdropLook(tint: SIMD4(b.tint, 0), state: [picture.time, view.aspect, b.dark, b.flash], tilt: [b.tilt.x, b.tilt.y, 0, 0])
            e.setRenderPipelineState(backdrop)
            e.setDepthStencilState(untested)
            e.setFragmentBytes(&look, length: MemoryLayout<BackdropLook>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if let store = picture.store {
            draw(store, view, e)
            // Whatever comes now lies over it, however near its packs are.
            if picture.table != nil || !picture.packs.isEmpty || !picture.cards.isEmpty { clearDepth(e) }
        }
        if let table = picture.table { draw(table, e) }
        if let ball = picture.ball { draw(ball, e) }
        let packs = picture.packs.sorted { $0.order < $1.order }, veil = picture.veil
        for pack in packs where pack.order < veil?.order ?? .max { draw(pack, eye: picture.eye, e) }
        if let veil {
            draw(veil, view, e)
            for pack in packs where pack.order >= veil.order { draw(pack, eye: picture.eye, e) }
        }
        for card in picture.cards { draw(card, eye: picture.eye, e) }

        // Light adds up, so it comes last.
        e.setCullMode(.none)
        e.setDepthStencilState(seen)
        if let b = picture.burst {
            draw(burst, GlowLook(model: Pose(position: b.place).matrix, colour: SIMD4(b.colour, 0), state: [b.t, b.charge, b.strength, picture.time]), e)
        }
        for pack in packs {
            guard let l = pack.leak else { continue }
            let model = pack.model * Pose(position: [0, 0, 1]).matrix
            draw(leak, FlatLook(model: model, size: [Size.packW * 3, Size.packH * 2.6], a: [l.strength, l.rise, l.turned, l.drawn], b: [l.time, 0, 0, 0]), e)
        }
        for pack in packs where pack.glow > 0.01 {
            let model = pack.model * Pose(position: [0, Size.packH * 0.4 + 4.5, 0]).matrix
            draw(mouth, GlowLook(model: model, colour: [1, 0.84, 0.52, 0], state: [-Size.packW * 0.44, Size.packW * 0.5, pack.glow, picture.time]), e)
        }
        draw(picture.sparks, e)
    }

    /// Everything else is drawn over the table, so it needs no depth.
    private func draw(_ t: Picture.Table, _ e: MTLRenderCommandEncoder) {
        e.setCullMode(.none)
        e.setDepthStencilState(untested)
        draw(table, FlatLook(model: t.model, size: t.size, a: SIMD4(t.ball, 0), b: t.packs, c: [t.apart, t.shift, t.lit, 0]), e)
    }

    private func draw(_ v: Picture.Veil, _ view: Viewport, _ e: MTLRenderCommandEncoder) {
        e.setCullMode(.none)
        e.setDepthStencilState(untested)
        let model = Pose(position: [v.ball.x, v.ball.y, 0]).matrix
        draw(veil, FlatLook(model: model, size: [view.w * 2.4, view.h * 2.4], a: SIMD4(v.colour, 0), b: [v.ball.z, v.far, v.dark, v.cover], c: [Size.travel, 0, 0, 0]), e)
    }

    /// The halves and the hub lie over the lining, and that over the light that fans out below it.
    private func draw(_ ball: Picture.Ball, _ e: MTLRenderCommandEncoder) {
        let body = ball.model * ball.body.matrix, a = SIMD4(ball.lit, ball.time, ball.open, 0), b = SIMD4(ball.tilt.x, ball.tilt.y, ball.fan, ball.burst)
        e.setCullMode(.none)
        e.setDepthStencilState(untested)
        draw(fan, FlatLook(model: body, size: [5.2, 5.2], a: a, b: b), e)
        e.setDepthStencilState(tested)
        draw(bed, FlatLook(model: body * Pose(position: [0, 0, 0.01]).matrix, size: [2, 2], a: a, b: b), e)

        e.setRenderPipelineState(enamel)
        e.setCullMode(.back)
        e.setFragmentTextures([studio.cube, studio.dfg], range: 2 ..< 4)
        /// tip is how far the straight edge of each half tips up as it slides away.
        let tip: Float = 0.3, slid = Pose(position: [0, 1 + Size.travel * ball.open, 0], rotation: [-tip * ball.open, 0, 0]).matrix
        func part(_ mesh: Mesh, _ model: float4x4, _ hex: UInt32, isHub: Bool = false) {
            var look = EnamelLook(model: model, colour: SIMD4(linear(display(hex)), isHub ? 1 : 0), state: [ball.lit, ball.button, 0, 0])
            e.setVertexBytes(&look, length: MemoryLayout<EnamelLook>.stride, index: 2)
            e.setFragmentBytes(&look, length: MemoryLayout<EnamelLook>.stride, index: 2)
            draw(mesh, e)
        }
        let upper = body * slid, lower = body * Pose(rotation: [0, 0, .pi]).matrix * slid
        part(halfMesh, upper * Pose(position: [0, -1, 0]).matrix, 0xC22A22)
        part(halfMesh, lower * Pose(position: [0, -1, 0]).matrix, 0xF0E3C3)
        part(hubMesh, upper * Pose(position: [0, -1, Shapes.hubHeight]).matrix, 0xF0E3C3, isHub: true)
    }

    /// Back foil, then the cards, then the front foil over a cleared depth, so that the cards never poke through it.
    private func draw(_ pack: Picture.Pack, eye: SIMD3<Float>, _ e: MTLRenderCommandEncoder) {
        // Right before its pack and after those below, so it needs no depth.
        if let s = pack.shadow, s.dark > 0 {
            let model = pack.model * Pose(position: [0.18 + s.lift * 0.9, -0.42 - s.lift * 2.6, -0.6]).matrix
            e.setCullMode(.none)
            e.setDepthStencilState(untested)
            draw(shadow, FlatLook(model: model, size: [Size.packW * 2.3, Size.packH * 1.8], a: [s.lift, s.dark, 0, 0]), e)
        }
        guard !pack.isLight else { return }
        if pack.hasBack { draw(pack, .back, e) }
        for card in pack.inside { draw(card, eye: eye, e) }
        if !pack.inside.isEmpty { clearDepth(e) }
        draw(pack, .front, e)
    }

    private func clearDepth(_ e: MTLRenderCommandEncoder) {
        e.setRenderPipelineState(far)
        e.setDepthStencilState(cleared)
        e.setCullMode(.none)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func look(_ sheet: Picture.Store.Sheet) -> FlatLook { .init(model: sheet.model, size: [Size.packW * 0.98, Size.packH], a: [sheet.shade, 0, 0, 0]) }

    /// What is solid, and then what lets through what is behind it, from the back to the front.
    private func draw(_ store: Picture.Store, _ view: Viewport, _ e: MTLRenderCommandEncoder) {
        let w = store.wall, signs = 2
        e.setCullMode(.none)
        e.setDepthStencilState(tested)
        draw(wall, FlatLook(model: w.model, size: w.size, a: [w.scroll, w.pitch, w.s, w.floor], b: [w.peg, 0, 0, 0]), e)

        e.setRenderPipelineState(hook)
        e.setCullMode(.back)
        e.setFragmentTextures([studio.cube, studio.dfg], range: 2 ..< 4)
        for peg in store.pegs {
            var look = EnamelLook(model: peg.model, colour: SIMD4(linear(display(0xDFE6EA)), 0), state: .zero)
            e.setVertexBytes(&look, length: MemoryLayout<EnamelLook>.stride, index: 2)
            e.setFragmentBytes(&look, length: MemoryLayout<EnamelLook>.stride, index: 2)
            draw(pegMesh, e)
            draw(holderMesh, e)
        }
        for h in store.hangers {
            // Around the hole that it hangs by.
            let middle = Size.hangerHole - Size.hangerH / 2
            e.setCullMode(.back)
            for (art, pose) in [(h.front, Pose(position: [0, middle, 0])), (h.back, Pose(position: [0, middle, -0.03], rotation: [0, .pi, 0]))] {
                e.setFragmentTexture(textures.texture(for: art) ?? blank, index: signs)
                // The rounded corners, and the hole, in units of the hanger.
                draw(hanger, FlatLook(model: h.model * pose.matrix, size: [Size.hangerW, Size.hangerH], a: [0.022, 0.444, 0.233, 1], b: [Size.hangerH / 2 - Size.hangerHole, 0, 0, 0]), e)
            }
        }
        for pack in store.packs { draw(pack, eye: .zero, e) }
        e.setCullMode(.none)
        e.setDepthStencilState(tested)
        for sheet in store.stock { draw(stock, look(sheet), e) }

        e.setDepthStencilState(seen)
        for peg in store.pegs where peg.dark > 0.004 {
            let model = peg.model * Pose(position: [0.5, (-Size.packH / 2 - 0.9) * peg.shadow.y, Size.wall + 0.12]).matrix
            draw(cast, FlatLook(model: model, size: SIMD2(Size.packW * 1.7, Size.packH * 1.45) * peg.shadow, a: [peg.dark, 0, 0, 0]), e)
        }
        for peg in store.pegs where peg.shown > 0.01 {
            e.setFragmentTexture(textures.texture(for: peg.label) ?? blank, index: signs)
            draw(label, FlatLook(model: peg.tag, size: [Size.tagW, Size.tagH], a: [0.035, 0.185, 0, peg.shown]), e)
        }
        for sheet in store.shades { draw(shade, look(sheet), e) }
        if store.dark > 0 {
            draw(dark, FlatLook(model: Pose(position: [0, Viewport.middle, store.darkFrom]).matrix, size: SIMD2(view.w, view.h) * 1.4, a: [store.dark, 0, 0, 0]), e)
        }
    }

    private func draw(_ pack: Picture.Pack, _ side: Side, _ e: MTLRenderCommandEncoder) {
        e.setRenderPipelineState(sheet)
        e.setDepthStencilState(tested)
        e.setCullMode(.none)
        e.setFragmentTextures([textures.texture(for: side == .front ? pack.front : pack.back) ?? blank, wrinkle, studio.cube, studio.dfg], range: 0 ..< 4)
        var look = SheetLook(model: pack.model, look: [pack.isTorn ? Renderer.torn : 0, 0, 0, 0])
        e.setVertexBytes(&look, length: MemoryLayout<SheetLook>.stride, index: 2)
        draw(sheets[side.rawValue], e)
        if !pack.isTorn { draw(sheets[side.rawValue + 1], e) }
    }

    private func draw(_ card: Picture.Card, eye: SIMD3<Float>, _ e: MTLRenderCommandEncoder) {
        let mask = card.foil.flatMap { textures.texture(for: $0.mask) }
        var look = CardLook(model: card.model, eye: card.model.inverse * SIMD4(eye, 1), look: [card.bend, card.dim, mask == nil ? 0 : 1, 0])
        e.setDepthStencilState(tested)
        e.setRenderPipelineState(face)
        e.setCullMode(.back)
        e.setVertexBytes(&look, length: MemoryLayout<CardLook>.stride, index: 2)
        e.setFragmentBytes(&look, length: MemoryLayout<CardLook>.stride, index: 2)
        e.setFragmentTextures([textures.texture(for: card.face) ?? blank, mask ?? blank], range: 0 ..< 2)
        draw(faceMesh, e)
        look.look.z = 0
        e.setFragmentBytes(&look, length: MemoryLayout<CardLook>.stride, index: 2)
        e.setFragmentTexture(textures.texture(for: card.back) ?? blank, index: 0)
        draw(backMesh, e)
        e.setRenderPipelineState(edge)
        e.setCullMode(.none)
        draw(edgeMesh, e)
    }

    private func draw(_ sparks: [Picture.Spark], _ e: MTLRenderCommandEncoder) {
        let count = min(sparks.count, Renderer.mostSparks)
        guard count > 0 else { return }
        turn = (turn + 1) % sparkBuffers.count
        sparks.withUnsafeBytes { sparkBuffers[turn].contents().copyMemory(from: $0.baseAddress!, byteCount: count * MemoryLayout<Picture.Spark>.stride) }
        e.setRenderPipelineState(spark)
        e.setVertexBuffer(sparkBuffers[turn], offset: 0, index: 0)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
    }

    private func draw(_ mesh: Mesh, _ e: MTLRenderCommandEncoder) {
        e.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        e.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint16, indexBuffer: mesh.indices, indexBufferOffset: 0)
    }

    /// A flat thing with four corners, that says all of itself in a GlowLook or a FlatLook.
    private func draw<Look: BitwiseCopyable>(_ pipeline: MTLRenderPipelineState, _ look: Look, _ e: MTLRenderCommandEncoder) {
        var look = look
        e.setRenderPipelineState(pipeline)
        e.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 2)
        e.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 2)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}

/// Metal's depth goes from 0 to 1, where WebGL's starts at -1.
private func perspective(fov: Float, aspect: Float, near: Float, far: Float) -> float4x4 {
    let y = 1 / tan(fov / 2)
    return float4x4(columns: ([y / aspect, 0, 0, 0], [0, y, 0, 0], [0, 0, far / (near - far), -1], [0, 0, far * near / (near - far), 0]))
}

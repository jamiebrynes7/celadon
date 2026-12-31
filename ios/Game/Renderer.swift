import Metal
import simd

struct GameError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// The pictures that a pack is drawn with.
struct WrapperArt {
    var front: MTLTexture, back: MTLTexture
}

/// Draws a Picture. The structs are mirrored in Shaders.metal.
final class Renderer {
    private struct Frame {
        var viewProjection: float4x4, environment: float4x4
        var eye: SIMD4<Float>, light: SIMD4<Float>
    }
    private struct CardLook { var model: float4x4, eye: SIMD4<Float>, look: SIMD4<Float> }
    private struct SheetLook { var model: float4x4, look: SIMD4<Float> }
    private struct BackdropLook { var tint: SIMD4<Float>, state: SIMD4<Float>, tilt: SIMD4<Float> }
    private struct GlowLook { var model: float4x4, colour: SIMD4<Float>, state: SIMD4<Float> }
    private struct Mesh { var vertices: MTLBuffer, indices: MTLBuffer, count: Int }

    static let format = MTLPixelFormat.bgra8Unorm
    static let samples = 4

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let cardBack: MTLTexture
    private let wrapper: WrapperArt

    private let backdrop, sheet, far, face, edge, mouth, burst, spark, fleck: MTLRenderPipelineState
    private let tested, untested, cleared, seen: MTLDepthStencilState
    private let faceMesh, backMesh, edgeMesh: Mesh
    private let sheets: [Mesh] // front body, front strip, back body, back strip
    private let wrinkle, blank: MTLTexture
    private let studio: Studio
    private var colour: MTLTexture?, depth: MTLTexture?
    private var sparkBuffers: [MTLBuffer]
    private var turn = 0
    /// Three frames may be under way, and each has its own buffer of sparks.
    private let room = DispatchSemaphore(value: 3)

    init(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, art: Art) throws {
        self.device = device
        self.queue = queue
        wrinkle = art.wrinkle
        cardBack = art.cardBack
        wrapper = art.wrapper
        studio = try Studio(device: device, queue: queue, library: library)

        enum Blending { case none, coverage, add, hidden }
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
        fleck = try pipeline("fleck_vertex", "fleck_fragment")
        spark = try pipeline("spark_vertex", "spark_fragment", .add)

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

        func mesh(_ vertices: [SIMD4<Float>], _ indices: [UInt16]) -> Mesh {
            Mesh(vertices: device.makeBuffer(bytes: vertices, length: vertices.count * 16)!,
                 indices: device.makeBuffer(bytes: indices, length: indices.count * 2)!, count: indices.count)
        }
        let front = Shapes.face(isBack: false), back = Shapes.face(isBack: true), rim = Shapes.edge()
        faceMesh = mesh(front.vertices, front.indices)
        backMesh = mesh(back.vertices, back.indices)
        edgeMesh = mesh(rim.vertices, rim.indices)
        sheets = [(1, false), (1, true), (-1, false), (-1, true)].map { side, isStrip in
            let s = Shapes.sheet(side: side, isStrip: isStrip)
            return mesh(s.vertices, s.indices)
        }
        sparkBuffers = (0 ..< 3).map { _ in device.makeBuffer(length: Sparks.count * MemoryLayout<Picture.Spark>.stride)! }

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

    /// Draws into a texture. present is called before the commands are committed, and done with the seconds that the GPU took.
    @discardableResult
    func draw(_ picture: Picture, view: Viewport, into texture: MTLTexture, present: (MTLCommandBuffer) -> Void = { _ in }, done: @escaping @Sendable (Double) -> Void = { _ in }) -> MTLCommandBuffer? {
        makeTargets(texture.width, texture.height)
        room.wait()
        guard let commands = queue.makeCommandBuffer() else { room.signal(); return nil }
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
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { room.signal(); return nil }
        encode(picture, view: view, pixels: Float(texture.height), e)
        e.endEncoding()
        present(commands)
        let room = room
        commands.addCompletedHandler { b in
            room.signal()
            done(b.gpuEndTime - b.gpuStartTime)
        }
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
            light: [picture.light.x, picture.light.y, picture.time, view.pointScale(pixels: pixels)]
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

        // Back foil, then the cards, then the front foil over a cleared depth: the cards can never poke through the front, however the foil bends.
        if let pack = picture.pack { draw(pack, sheetsFrom: 2, art: wrapper.back, e) }
        for card in picture.cards { draw(card, eye: picture.eye, e) }
        if let pack = picture.pack {
            if pack.isLayered {
                e.setRenderPipelineState(far)
                e.setDepthStencilState(cleared)
                e.setCullMode(.none)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            draw(pack, sheetsFrom: 0, art: wrapper.front, e)
        }

        e.setCullMode(.none)
        if !picture.flecks.isEmpty {
            e.setRenderPipelineState(fleck)
            e.setDepthStencilState(tested)
            e.setVertexBytes(picture.flecks, length: picture.flecks.count * MemoryLayout<float4x4>.stride, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: picture.flecks.count)
        }
        // Light adds up, so it comes last.
        e.setDepthStencilState(seen)
        if let b = picture.burst {
            draw(burst, GlowLook(model: Pose(position: [0, 0.35, -3]).matrix, colour: SIMD4(b.colour, 0), state: [b.t, b.charge, b.strength, picture.time]), e)
        }
        if let pack = picture.pack, let m = pack.mouth, m.strength > 0.01 {
            let model = pack.pose.matrix * Pose(position: [0, Size.packH * 0.4 + 4.5, 0]).matrix
            draw(mouth, GlowLook(model: model, colour: [1, 0.84, 0.52, 0], state: [m.from, m.to, m.strength, picture.time]), e)
        }
        if !picture.sparks.isEmpty {
            turn = (turn + 1) % sparkBuffers.count
            let count = min(picture.sparks.count, Sparks.count)
            picture.sparks.withUnsafeBytes { sparkBuffers[turn].contents().copyMemory(from: $0.baseAddress!, byteCount: count * MemoryLayout<Picture.Spark>.stride) }
            e.setRenderPipelineState(spark)
            e.setVertexBuffer(sparkBuffers[turn], offset: 0, index: 0)
            e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
    }

    private func draw(_ mesh: Mesh, _ e: MTLRenderCommandEncoder) {
        e.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        e.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint16, indexBuffer: mesh.indices, indexBufferOffset: 0)
    }

    private func draw(_ pack: Picture.Pack, sheetsFrom first: Int, art: MTLTexture, _ e: MTLRenderCommandEncoder) {
        e.setRenderPipelineState(sheet)
        e.setDepthStencilState(tested)
        e.setCullMode(.none)
        e.setFragmentTextures([art, wrinkle, studio.cube, studio.dfg], range: 0 ..< 4)
        let model = pack.pose.matrix
        func draw(_ model: float4x4, _ mesh: Mesh) {
            var look = SheetLook(model: model, look: [pack.tear, pack.open, pack.direction, pack.hint])
            e.setVertexBytes(&look, length: MemoryLayout<SheetLook>.stride, index: 2)
            e.setFragmentBytes(&look, length: MemoryLayout<SheetLook>.stride, index: 2)
            self.draw(mesh, e)
        }
        draw(model, sheets[first])
        if let strip = pack.strip { draw(model * strip.matrix, sheets[first + 1]) }
    }

    private func draw(_ card: Picture.Card, eye: SIMD3<Float>, _ e: MTLRenderCommandEncoder) {
        let model = card.pose.matrix
        var look = CardLook(model: model, eye: model.inverse * SIMD4(eye, 1), look: [card.bend, card.dim, card.mask == nil ? 0 : 1, 0])
        e.setDepthStencilState(tested)
        e.setRenderPipelineState(face)
        e.setCullMode(.back)
        e.setVertexBytes(&look, length: MemoryLayout<CardLook>.stride, index: 2)
        e.setFragmentBytes(&look, length: MemoryLayout<CardLook>.stride, index: 2)
        e.setFragmentTextures([card.art ?? blank, card.mask ?? blank], range: 0 ..< 2)
        draw(faceMesh, e)
        look.look.z = 0
        e.setFragmentBytes(&look, length: MemoryLayout<CardLook>.stride, index: 2)
        e.setFragmentTexture(cardBack, index: 0)
        draw(backMesh, e)
        e.setRenderPipelineState(edge)
        e.setCullMode(.none)
        draw(edgeMesh, e)
    }

    private func draw(_ pipeline: MTLRenderPipelineState, _ look: GlowLook, _ e: MTLRenderCommandEncoder) {
        var look = look
        e.setRenderPipelineState(pipeline)
        e.setVertexBytes(&look, length: MemoryLayout<GlowLook>.stride, index: 2)
        e.setFragmentBytes(&look, length: MemoryLayout<GlowLook>.stride, index: 2)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}

import Drawing
import Metal
import simd

/// A dark studio with a few softboxes, for the foil to reflect (web/src/gl/studio.ts). It is drawn once at the start, and
/// filtered by roughness into the mip levels of a cube, as Three.js's PMREMGenerator does.
struct Studio {
    let cube: MTLTexture
    /// How much light a surface reflects, by its roughness and how it is turned.
    let dfg: MTLTexture

    private struct Softbox { var centre, x, y, colour: SIMD4<Float> }
    private static let size = 256, levels = 6

    /// A softbox faces the middle.
    private static func softbox(_ centre: SIMD3<Float>, _ w: Float, _ h: Float, _ hex: UInt32, _ strength: Float) -> Softbox {
        let z = normalize(-centre), x = normalize(cross([0, 1, 0], z)), y = cross(z, x)
        return Softbox(centre: SIMD4(centre, 0), x: SIMD4(x, w / 2), y: SIMD4(y, h / 2), colour: SIMD4(linear(display(hex)) * strength, 1))
    }

    init(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) throws {
        var boxes = [
            Studio.softbox([-7, 9, 11], 4, 13, 0xFFFFFF, 7),
            Studio.softbox([9, 4, 10], 2.2, 14, 0xE9F4FF, 6),
            Studio.softbox([0, 15, 3], 14, 5, 0xFFF2DF, 5),
            Studio.softbox([2, -12, 8], 12, 3, 0xBFE6D8, 2.2),
            Studio.softbox([-14, 0, -4], 5, 12, 0xFFFFFF, 3),
            Studio.softbox([14, 0, -4], 5, 12, 0xFFFFFF, 3),
        ]
        var count = UInt32(boxes.count), walls = SIMD4(linear(display(0x3D4A4C)), 1)

        func cubeTexture(levels: Int) throws -> MTLTexture {
            let d = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .rgba16Float, size: Studio.size, mipmapped: true)
            d.mipmapLevelCount = levels
            d.usage = [.shaderRead, .shaderWrite, .pixelFormatView]
            d.storageMode = .private
            guard let t = device.makeTexture(descriptor: d) else { throw RenderingError("Metal gave no cube texture") }
            return t
        }
        func kernel(_ name: String) throws -> MTLComputePipelineState {
            guard let f = library.makeFunction(name: name) else { throw RenderingError("the shader \(name) is missing") }
            return try device.makeComputePipelineState(function: f)
        }
        let source = try cubeTexture(levels: 9), cube = try cubeTexture(levels: Studio.levels)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 16, height: 16, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .private
        guard let dfg = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer() else { throw RenderingError("Metal gave no texture") }

        func run(_ pipeline: MTLComputePipelineState, _ size: MTLSize, _ prepare: (MTLComputeCommandEncoder) -> Void) {
            guard let e = commands.makeComputeCommandEncoder() else { return }
            e.setComputePipelineState(pipeline)
            prepare(e)
            let groups = MTLSize(width: (size.width + 7) / 8, height: (size.height + 7) / 8, depth: size.depth)
            e.dispatchThreadgroups(groups, threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            e.endEncoding()
        }
        /// A mip level as six layers, since not every device writes to cubes.
        func layers(_ t: MTLTexture, _ level: Int) -> MTLTexture? {
            t.__newTextureView(with: .rgba16Float, textureType: .type2DArray, levels: NSRange(location: level, length: 1), slices: NSRange(location: 0, length: 6))
        }

        run(try kernel("studio_draw"), MTLSize(width: Studio.size, height: Studio.size, depth: 6)) { e in
            e.setTexture(layers(source, 0), index: 0)
            e.setBytes(&boxes, length: boxes.count * MemoryLayout<Softbox>.stride, index: 0)
            e.setBytes(&count, length: 4, index: 1)
            e.setBytes(&walls, length: 16, index: 2)
        }
        if let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: source)
            blit.endEncoding()
        }
        let sharp = try kernel("studio_sharp"), rough = try kernel("studio_rough"), last = Studio.levels - 1
        for level in 0 ... last {
            var roughness = 1 - sqrt(1 - Float(level) / Float(last))
            let size = Studio.size >> level
            run(level > last - 3 ? rough : sharp, MTLSize(width: size, height: size, depth: 6)) { e in
                e.setTexture(layers(cube, level), index: 0)
                e.setTexture(source, index: 1)
                e.setBytes(&roughness, length: 4, index: 0)
            }
        }
        run(try kernel("dfg_draw"), MTLSize(width: 16, height: 16, depth: 1)) { $0.setTexture(dfg, index: 0) }
        commands.commit()
        self.cube = cube
        self.dfg = dfg
    }
}

private func linear(_ c: SIMD3<Float>) -> SIMD3<Float> {
    func one(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return SIMD3(one(c.x), one(c.y), one(c.z))
}

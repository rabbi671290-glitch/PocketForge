import Foundation
import Metal
import MetalKit
import simd

/// Draws the scene graph with a forward PBR shader, procedural studio lighting,
/// an infinite-feeling grid and selection / wireframe edge overlays.
final class Renderer: NSObject, MTKViewDelegate {

    let device: MTLDevice
    let queue: MTLCommandQueue
    weak var state: EditorState?

    let sampleCount: Int
    let colorFormat: MTLPixelFormat
    let depthFormat: MTLPixelFormat

    private var meshPipeline: MTLRenderPipelineState!
    private var linePipeline: MTLRenderPipelineState!
    private var backgroundPipeline: MTLRenderPipelineState!
    private var meshDepth: MTLDepthStencilState!
    private var lineDepth: MTLDepthStencilState!
    private var backgroundDepth: MTLDepthStencilState!

    private var gridBuffer: MTLBuffer?
    private var gridVertexCount = 0

    private struct CachedMesh {
        var revision: Int
        var modifiers: [MeshModifier]
        var baseVertexCount: Int
        var vertexBuffer: MTLBuffer
        var indexBuffer: MTLBuffer
        var indexCount: Int
        var wireBuffer: MTLBuffer?
        var wireCount: Int
    }

    private var cache: [UUID: CachedMesh] = [:]

    // MARK: Init

    init(device: MTLDevice, state: EditorState, sampleCount: Int,
         colorFormat: MTLPixelFormat, depthFormat: MTLPixelFormat) {
        self.device = device
        self.state = state
        self.sampleCount = sampleCount
        self.colorFormat = colorFormat
        self.depthFormat = depthFormat
        guard let queue = device.makeCommandQueue() else {
            fatalError("PocketForge: could not create a Metal command queue.")
        }
        self.queue = queue
        super.init()
        buildPipelines()
        buildDepthStates()
        buildGrid()
    }

    // MARK: Pipeline setup

    private func buildPipelines() {
        guard let library = device.makeDefaultLibrary() else {
            fatalError("PocketForge: Shaders.metal is not part of the app target.")
        }

        // Mesh pipeline
        let meshVD = MTLVertexDescriptor()
        meshVD.attributes[0].format = .float3
        meshVD.attributes[0].offset = 0
        meshVD.attributes[0].bufferIndex = 0
        meshVD.attributes[1].format = .float3
        meshVD.attributes[1].offset = 16
        meshVD.attributes[1].bufferIndex = 0
        meshVD.attributes[2].format = .float2
        meshVD.attributes[2].offset = 32
        meshVD.attributes[2].bufferIndex = 0
        meshVD.layouts[0].stride = MemoryLayout<Vertex>.stride
        meshVD.layouts[0].stepFunction = .perVertex

        let meshDesc = MTLRenderPipelineDescriptor()
        meshDesc.label = "PocketForge.Mesh"
        meshDesc.vertexFunction = library.makeFunction(name: "mesh_vertex")
        meshDesc.fragmentFunction = library.makeFunction(name: "mesh_fragment")
        meshDesc.vertexDescriptor = meshVD
        meshDesc.colorAttachments[0].pixelFormat = colorFormat
        meshDesc.depthAttachmentPixelFormat = depthFormat
        meshDesc.rasterSampleCount = sampleCount
        do {
            meshPipeline = try device.makeRenderPipelineState(descriptor: meshDesc)
        } catch {
            fatalError("PocketForge: mesh pipeline failed: \(error)")
        }

        // Line pipeline
        let lineVD = MTLVertexDescriptor()
        lineVD.attributes[0].format = .float3
        lineVD.attributes[0].offset = 0
        lineVD.attributes[0].bufferIndex = 0
        lineVD.attributes[1].format = .float4
        lineVD.attributes[1].offset = 16
        lineVD.attributes[1].bufferIndex = 0
        lineVD.layouts[0].stride = MemoryLayout<LineVertex>.stride
        lineVD.layouts[0].stepFunction = .perVertex

        let lineDesc = MTLRenderPipelineDescriptor()
        lineDesc.label = "PocketForge.Line"
        lineDesc.vertexFunction = library.makeFunction(name: "line_vertex")
        lineDesc.fragmentFunction = library.makeFunction(name: "line_fragment")
        lineDesc.vertexDescriptor = lineVD
        lineDesc.colorAttachments[0].pixelFormat = colorFormat
        lineDesc.depthAttachmentPixelFormat = depthFormat
        lineDesc.rasterSampleCount = sampleCount
        lineDesc.colorAttachments[0].isBlendingEnabled = true
        lineDesc.colorAttachments[0].rgbBlendOperation = .add
        lineDesc.colorAttachments[0].alphaBlendOperation = .add
        lineDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        lineDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        lineDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
        lineDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        do {
            linePipeline = try device.makeRenderPipelineState(descriptor: lineDesc)
        } catch {
            fatalError("PocketForge: line pipeline failed: \(error)")
        }

        // Background pipeline
        let bgDesc = MTLRenderPipelineDescriptor()
        bgDesc.label = "PocketForge.Background"
        bgDesc.vertexFunction = library.makeFunction(name: "background_vertex")
        bgDesc.fragmentFunction = library.makeFunction(name: "background_fragment")
        bgDesc.colorAttachments[0].pixelFormat = colorFormat
        bgDesc.depthAttachmentPixelFormat = depthFormat
        bgDesc.rasterSampleCount = sampleCount
        do {
            backgroundPipeline = try device.makeRenderPipelineState(descriptor: bgDesc)
        } catch {
            fatalError("PocketForge: background pipeline failed: \(error)")
        }
    }

    private func buildDepthStates() {
        let meshDS = MTLDepthStencilDescriptor()
        meshDS.depthCompareFunction = .less
        meshDS.isDepthWriteEnabled = true
        meshDepth = device.makeDepthStencilState(descriptor: meshDS)

        let lineDS = MTLDepthStencilDescriptor()
        lineDS.depthCompareFunction = .lessEqual
        lineDS.isDepthWriteEnabled = false
        lineDepth = device.makeDepthStencilState(descriptor: lineDS)

        let bgDS = MTLDepthStencilDescriptor()
        bgDS.depthCompareFunction = .always
        bgDS.isDepthWriteEnabled = false
        backgroundDepth = device.makeDepthStencilState(descriptor: bgDS)
    }

    private func buildGrid() {
        let extent: Float = 10
        let step: Float = 0.5
        var verts: [LineVertex] = []
        var v = -extent
        while v <= extent + 0.001 {
            // Lines along Z (constant x). x == 0 is the Z axis -> blue.
            let onZAxis = abs(v) < 0.001
            let zLineColor = onZAxis ? Float4(0.30, 0.50, 0.90, 0.80) : Float4(0.32, 0.34, 0.40, 0.36)
            verts.append(LineVertex(position: Float3(v, 0, -extent), color: zLineColor))
            verts.append(LineVertex(position: Float3(v, 0, extent), color: zLineColor))

            // Lines along X (constant z). z == 0 is the X axis -> red.
            let onXAxis = abs(v) < 0.001
            let xLineColor = onXAxis ? Float4(0.88, 0.34, 0.30, 0.80) : Float4(0.32, 0.34, 0.40, 0.36)
            verts.append(LineVertex(position: Float3(-extent, 0, v), color: xLineColor))
            verts.append(LineVertex(position: Float3(extent, 0, v), color: xLineColor))
            v += step
        }
        gridVertexCount = verts.count
        gridBuffer = device.makeBuffer(bytes: verts,
                                       length: verts.count * MemoryLayout<LineVertex>.stride,
                                       options: .storageModeShared)
    }

    // MARK: Mesh cache

    private func cachedMesh(for obj: SceneObject) -> CachedMesh? {
        if let existing = cache[obj.id],
           existing.revision == obj.revision,
           existing.modifiers == obj.modifiers,
           existing.baseVertexCount == obj.mesh.vertexCount {
            return existing
        }

        let evaluated = obj.evaluatedMesh()
        guard !evaluated.isEmpty else {
            cache.removeValue(forKey: obj.id)
            return nil
        }

        guard let vb = device.makeBuffer(bytes: evaluated.vertices,
                                         length: evaluated.vertices.count * MemoryLayout<Vertex>.stride,
                                         options: .storageModeShared),
              let ib = device.makeBuffer(bytes: evaluated.indices,
                                         length: evaluated.indices.count * MemoryLayout<UInt32>.stride,
                                         options: .storageModeShared) else {
            return nil
        }

        // Edge list for selection outline / wireframe mode.
        var wireBuffer: MTLBuffer?
        var wireCount = 0
        let edges = evaluated.edgePairs()
        if !edges.isEmpty {
            var wireVerts: [LineVertex] = []
            wireVerts.reserveCapacity(edges.count)
            let wireColor = Float4(1.0, 0.62, 0.22, 0.70)
            for idx in edges {
                let p = evaluated.vertices[Int(idx)].position
                wireVerts.append(LineVertex(position: p, color: wireColor))
            }
            wireCount = wireVerts.count
            wireBuffer = device.makeBuffer(bytes: wireVerts,
                                           length: wireVerts.count * MemoryLayout<LineVertex>.stride,
                                           options: .storageModeShared)
        }

        let entry = CachedMesh(revision: obj.revision,
                               modifiers: obj.modifiers,
                               baseVertexCount: obj.mesh.vertexCount,
                               vertexBuffer: vb,
                               indexBuffer: ib,
                               indexCount: evaluated.indices.count,
                               wireBuffer: wireBuffer,
                               wireCount: wireCount)
        cache[obj.id] = entry
        return entry
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let state = state,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = queue.makeCommandBuffer() else { return }

        let size = view.drawableSize
        guard size.width > 1, size.height > 1 else { return }
        let aspect = Float(size.width / size.height)

        var camera = CameraUniforms(
            viewProjection: state.camera.viewProjection(aspect: aspect),
            cameraPosition: Float4(state.camera.position, 1),
            lightDirection: Float4(Float3(-0.42, -1.0, -0.58).normalized, 3.3),
            lightColor: Float4(1.0, 0.94, 0.85, 1.0),
            params: Float4(state.currentTime, state.scene.exposure, aspect, 0)
        )

        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.02, green: 0.022, blue: 0.028, alpha: 1)
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1.0

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encodeScene(encoder, state: state, camera: &camera, size: size)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: Encoding

    private func encodeScene(_ encoder: MTLRenderCommandEncoder, state: EditorState,
                             camera: inout CameraUniforms, size: CGSize) {
        let time = state.currentTime

        // 1. Background gradient (no depth)
        encoder.label = "Background"
        encoder.setRenderPipelineState(backgroundPipeline)
        encoder.setDepthStencilState(backgroundDepth)
        encoder.setCullMode(.none)
        var viewport = Float4(Float(size.width), Float(size.height), 0, 0)
        encoder.setFragmentBytes(&viewport, length: MemoryLayout<Float4>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        // 2. Ground grid
        if state.showGrid, let grid = gridBuffer, gridVertexCount > 0 {
            encoder.label = "Grid"
            encoder.setRenderPipelineState(linePipeline)
            encoder.setDepthStencilState(lineDepth)
            encoder.setCullMode(.none)
            encoder.setVertexBuffer(grid, offset: 0, index: 0)
            encoder.setVertexBytes(&camera, length: MemoryLayout<CameraUniforms>.stride, index: 1)
            var identity = matrix_identity_float4x4
            encoder.setVertexBytes(&identity, length: MemoryLayout<Float4x4>.stride, index: 2)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: gridVertexCount)
        }

        // 3. Solid meshes
        encoder.label = "Meshes"
        encoder.setRenderPipelineState(meshPipeline)
        encoder.setDepthStencilState(meshDepth)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.back)

        var liveIDs = Set<UUID>()
        for obj in state.scene.objects where obj.isVisible {
            liveIDs.insert(obj.id)
            guard let cached = cachedMesh(for: obj) else { continue }

            let model = obj.transform(at: time).matrix
            let selected: Float = (obj.id == state.selection) ? 1 : 0
            // Surface colors are authored in sRGB; the shader works in linear light.
            let c = obj.surface.baseColor
            let linear = Float3(powf(clampf(c.x, 0, 1), 2.2),
                                powf(clampf(c.y, 0, 1), 2.2),
                                powf(clampf(c.z, 0, 1), 2.2))
            var uniforms = ObjectUniforms(
                model: model,
                normalMatrix: model.normalMatrix,
                baseColor: Float4(linear, 1),
                material: Float4(obj.surface.metallic, obj.surface.roughness, selected, obj.surface.emission)
            )

            encoder.setVertexBuffer(cached.vertexBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&camera, length: MemoryLayout<CameraUniforms>.stride, index: 1)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            encoder.setFragmentBytes(&camera, length: MemoryLayout<CameraUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ObjectUniforms>.stride, index: 2)
            encoder.drawIndexedPrimitives(type: .triangle,
                                          indexCount: cached.indexCount,
                                          indexType: .uint32,
                                          indexBuffer: cached.indexBuffer,
                                          indexBufferOffset: 0)
        }

        // 4. Edge overlays: selected object outline + optional wireframe for everything.
        encoder.label = "Wireframe"
        encoder.setRenderPipelineState(linePipeline)
        encoder.setDepthStencilState(lineDepth)
        encoder.setCullMode(.none)
        encoder.setDepthBias(0.0015, slopeScale: 1.5, clamp: 0.02)
        encoder.setVertexBytes(&camera, length: MemoryLayout<CameraUniforms>.stride, index: 1)

        for obj in state.scene.objects where obj.isVisible {
            let isSelected = obj.id == state.selection
            guard isSelected || state.wireframe else { continue }
            guard let cached = cache[obj.id], let wire = cached.wireBuffer, cached.wireCount > 0 else { continue }
            var model = obj.transform(at: time).matrix
            encoder.setVertexBuffer(wire, offset: 0, index: 0)
            encoder.setVertexBytes(&model, length: MemoryLayout<Float4x4>.stride, index: 2)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: cached.wireCount)
        }
        encoder.setDepthBias(0, slopeScale: 0, clamp: 0)

        // Evict GPU buffers of deleted objects.
        if cache.count > state.scene.objects.count + 2 {
            for key in Array(cache.keys) where !liveIDs.contains(key) {
                cache.removeValue(forKey: key)
            }
        }
    }
}

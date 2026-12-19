import Foundation
import Metal
import ModelIO
import MetalKit

enum FileIO {

    // MARK: - OBJ export

    static func exportOBJ(_ scene: SceneGraph, time: Float) -> String {
        var out = "# Exported by PocketForge\n# \(scene.name)\n"
        var vOffset = 0, vtOffset = 0, vnOffset = 0
        let posix = Locale(identifier: "en_US_POSIX")

        func f(_ v: Float) -> String { String(format: "%.5f", locale: posix, v) }

        for obj in scene.objects where obj.isVisible {
            let raw = obj.evaluatedMesh()
            if raw.isEmpty { continue }
            let mesh = raw.transformed(by: obj.transform(at: time).matrix)
            out += "o \(obj.name.replacingOccurrences(of: " ", with: "_"))\n"
            for v in mesh.vertices {
                out += "v \(f(v.position.x)) \(f(v.position.y)) \(f(v.position.z))\n"
            }
            for v in mesh.vertices {
                out += "vt \(f(v.uv.x)) \(f(1 - v.uv.y))\n"
            }
            for v in mesh.vertices {
                out += "vn \(f(v.normal.x)) \(f(v.normal.y)) \(f(v.normal.z))\n"
            }
            var i = 0
            while i + 2 < mesh.indices.count {
                let a = Int(mesh.indices[i]) + 1 + vOffset
                let b = Int(mesh.indices[i + 1]) + 1 + vOffset
                let c = Int(mesh.indices[i + 2]) + 1 + vOffset
                let at = Int(mesh.indices[i]) + 1 + vtOffset
                let bt = Int(mesh.indices[i + 1]) + 1 + vtOffset
                let ct = Int(mesh.indices[i + 2]) + 1 + vtOffset
                let an = Int(mesh.indices[i]) + 1 + vnOffset
                let bn = Int(mesh.indices[i + 1]) + 1 + vnOffset
                let cn = Int(mesh.indices[i + 2]) + 1 + vnOffset
                out += "f \(a)/\(at)/\(an) \(b)/\(bt)/\(bn) \(c)/\(ct)/\(cn)\n"
                i += 3
            }
            vOffset += mesh.vertices.count
            vtOffset += mesh.vertices.count
            vnOffset += mesh.vertices.count
        }
        return out
    }

    // MARK: - OBJ import

    static func parseOBJ(_ text: String) -> Mesh? {
        var positions: [Float3] = []
        var uvs: [Float2] = []
        var normals: [Float3] = []

        struct Key: Hashable { var p: Int; var t: Int; var n: Int }
        var map: [Key: UInt32] = [:]
        var verts: [Vertex] = []
        var indices: [UInt32] = []
        var anyNormal = false

        func resolve(_ token: Substring) -> UInt32? {
            let parts = token.split(separator: "/", omittingEmptySubsequences: false)
            guard let p = Int(parts[0]), p != 0 else { return nil }
            let t = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
            let n = parts.count > 2 ? (Int(parts[2]) ?? 0) : 0
            let pi = p > 0 ? p - 1 : positions.count + p
            let ti = t > 0 ? t - 1 : (t < 0 ? uvs.count + t : -1)
            let ni = n > 0 ? n - 1 : (n < 0 ? normals.count + n : -1)
            guard pi >= 0, pi < positions.count else { return nil }
            let key = Key(p: pi, t: ti, n: ni)
            if let existing = map[key] { return existing }
            let uv = (ti >= 0 && ti < uvs.count) ? Float2(uvs[ti].x, 1 - uvs[ti].y) : Float2.zero
            var normal = Float3.up
            if ni >= 0 && ni < normals.count { normal = normals[ni]; anyNormal = true }
            verts.append(Vertex(position: positions[pi], normal: normal, uv: uv))
            let idx = UInt32(verts.count - 1)
            map[key] = idx
            return idx
        }

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let cmd = parts.first else { continue }
            switch cmd {
            case "v":
                if parts.count >= 4, let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) {
                    positions.append(Float3(x, y, z))
                }
            case "vt":
                if parts.count >= 3, let u = Float(parts[1]), let v = Float(parts[2]) {
                    uvs.append(Float2(u, v))
                }
            case "vn":
                if parts.count >= 4, let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) {
                    normals.append(Float3(x, y, z))
                }
            case "f":
                if parts.count >= 4 {
                    var face: [UInt32] = []
                    for tok in parts.dropFirst() {
                        if let idx = resolve(tok) { face.append(idx) }
                    }
                    if face.count >= 3 {
                        for k in 1..<(face.count - 1) {
                            indices += [face[0], face[k], face[k + 1]]
                        }
                    }
                }
            default:
                break
            }
        }
        guard !positions.isEmpty, indices.count >= 3 else { return nil }
        var mesh = Mesh(vertices: verts, indices: indices)
        if !anyNormal { mesh.recomputeNormals() }
        return mesh
    }

    // MARK: - USDZ export (ModelIO)

    static func exportUSDZ(_ scene: SceneGraph, time: Float, to url: URL) throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw NSError(domain: "PocketForge", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Metal is not available on this device."])
        }
        let allocator = MTKMeshBufferAllocator(device: device)
        let asset = MDLAsset()
        for obj in scene.objects where obj.isVisible {
            let mesh = obj.evaluatedMesh().transformed(by: obj.transform(at: time).matrix)
            guard !mesh.isEmpty else { continue }
            guard let mdl = makeMDLMesh(mesh, allocator: allocator) else { continue }
            mdl.name = obj.name
            asset.add(mdl)
        }
        guard asset.count > 0 else {
            throw NSError(domain: "PocketForge", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "There are no visible meshes to export."])
        }
        try asset.export(to: url)
    }

    private static func makeMDLMesh(_ mesh: Mesh, allocator: MTKMeshBufferAllocator) -> MDLMesh? {
        let vd = MDLVertexDescriptor()
        vd.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
        vd.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeNormal, format: .float3, offset: 16, bufferIndex: 0)
        vd.attributes[2] = MDLVertexAttribute(name: MDLVertexAttributeTextureCoordinate, format: .float2, offset: 32, bufferIndex: 0)
        vd.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<Vertex>.stride)

        let vertexData = mesh.vertices.withUnsafeBufferPointer { Data(buffer: $0) }
        let indexData = mesh.indices.withUnsafeBufferPointer { Data(buffer: $0) }
        guard vertexData.count == mesh.vertices.count * MemoryLayout<Vertex>.stride else { return nil }

        let vb = allocator.newBuffer(with: vertexData, type: .vertex)
        let ib = allocator.newBuffer(with: indexData, type: .index)
        let submesh = MDLSubmesh(indexBuffer: ib, indexCount: mesh.indices.count,
                                 indexType: .uInt32, geometryType: .triangles, material: nil)
        return MDLMesh(vertexBuffer: vb, vertexCount: mesh.vertices.count, descriptor: vd, submeshes: [submesh])
    }

    // MARK: - Project (JSON) save / load

    static func encodeProject(_ scene: SceneGraph) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(scene)
    }

    static func decodeProject(_ data: Data) throws -> SceneGraph {
        try JSONDecoder().decode(SceneGraph.self, from: data)
    }

    // MARK: - Temp files

    static func tempURL(name: String, ext: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PocketForge", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = name.components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "_")
        return dir.appendingPathComponent("\(safe.isEmpty ? "scene" : safe).\(ext)")
    }
}

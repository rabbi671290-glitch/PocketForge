import Foundation
import simd

enum ModifierAxis: String, Codable, CaseIterable, Identifiable {
    case x = "X", y = "Y", z = "Z"
    var id: String { rawValue }
    var index: Int {
        switch self {
        case .x: return 0
        case .y: return 1
        case .z: return 2
        }
    }
}

enum ModifierKind: String, CaseIterable, Identifiable {
    case mirror, array, subdivision, smooth, solidify, displace
    var id: String { rawValue }

    var title: String {
        switch self {
        case .mirror: return "Mirror"
        case .array: return "Array"
        case .subdivision: return "Subdivision"
        case .smooth: return "Smooth"
        case .solidify: return "Solidify"
        case .displace: return "Displace"
        }
    }

    var icon: String {
        switch self {
        case .mirror: return "arrow.left.and.right"
        case .array: return "square.grid.3x3"
        case .subdivision: return "square.on.square.dashed"
        case .smooth: return "drop"
        case .solidify: return "square.stack.3d.down.right"
        case .displace: return "waveform.path"
        }
    }

    func make() -> MeshModifier {
        switch self {
        case .mirror: return .mirror(axis: .x)
        case .array: return .array(count: 3, offset: Float3(1.2, 0, 0))
        case .subdivision: return .subdivision(levels: 2)
        case .smooth: return .smooth(iterations: 4, factor: 0.5)
        case .solidify: return .solidify(thickness: 0.08)
        case .displace: return .displace(strength: 0.15, scale: 4.0)
        }
    }
}

/// Stackable procedural modifiers, applied in order on top of the base mesh.
enum MeshModifier: Codable, Equatable {
    case mirror(axis: ModifierAxis)
    case array(count: Int, offset: Float3)
    case subdivision(levels: Int)
    case smooth(iterations: Int, factor: Float)
    case solidify(thickness: Float)
    case displace(strength: Float, scale: Float)

    var title: String {
        switch self {
        case .mirror: return "Mirror"
        case .array: return "Array"
        case .subdivision: return "Subdivision"
        case .smooth: return "Smooth"
        case .solidify: return "Solidify"
        case .displace: return "Displace"
        }
    }

    var icon: String {
        switch self {
        case .mirror: return "arrow.left.and.right"
        case .array: return "square.grid.3x3"
        case .subdivision: return "square.on.square.dashed"
        case .smooth: return "drop"
        case .solidify: return "square.stack.3d.down.right"
        case .displace: return "waveform.path"
        }
    }

    var summary: String {
        switch self {
        case .mirror(let axis): return "Axis \(axis.rawValue)"
        case .array(let count, _): return "\(count) copies"
        case .subdivision(let levels): return "Level \(levels)"
        case .smooth(let iterations, _): return "\(iterations) iterations"
        case .solidify(let thickness): return String(format: "%.2f thick", thickness)
        case .displace(let strength, _): return String(format: "%.2f amp", strength)
        }
    }

    func apply(to input: Mesh) -> Mesh {
        switch self {
        case .mirror(let axis):
            return MeshOps.mirror(input, axis: axis.index)
        case .array(let count, let offset):
            return MeshOps.array(input, count: count, offset: offset)
        case .subdivision(let levels):
            return MeshOps.subdivide(input, levels: levels)
        case .smooth(let iterations, let factor):
            return MeshOps.laplacianSmooth(input, iterations: iterations, factor: factor)
        case .solidify(let thickness):
            return MeshOps.solidify(input, thickness: thickness)
        case .displace(let strength, let scale):
            return MeshOps.displace(input, strength: strength, scale: scale)
        }
    }
}

enum MeshOps {

    // MARK: Mirror

    static func mirror(_ mesh: Mesh, axis: Int) -> Mesh {
        guard !mesh.isEmpty else { return mesh }
        var out = mesh
        let n = mesh.vertices.count
        for v in mesh.vertices {
            var p = v.position, nn = v.normal
            p[axis] = -p[axis]
            nn[axis] = -nn[axis]
            out.vertices.append(Vertex(position: p, normal: nn, uv: v.uv))
        }
        var i = 0
        let offset = UInt32(n)
        while i + 2 < mesh.indices.count {
            out.indices += [offset + mesh.indices[i],
                            offset + mesh.indices[i + 2],
                            offset + mesh.indices[i + 1]]
            i += 3
        }
        return out
    }

    // MARK: Array

    static func array(_ mesh: Mesh, count: Int, offset: Float3) -> Mesh {
        guard !mesh.isEmpty else { return mesh }
        let c = max(1, min(count, 40))
        var out = Mesh()
        for k in 0..<c {
            let base = UInt32(out.vertices.count)
            let shift = offset * Float(k)
            for v in mesh.vertices {
                out.vertices.append(Vertex(position: v.position + shift, normal: v.normal, uv: v.uv))
            }
            for idx in mesh.indices { out.indices.append(idx + base) }
        }
        return out
    }

    // MARK: Weld / split / smooth / subdivide

    /// Merges vertices that share a position (needed before smoothing split faces).
    static func welded(_ mesh: Mesh, epsilon: Float = 1e-4) -> Mesh {
        let inv = 1.0 / max(epsilon, 1e-6)
        var map: [SIMD3<Int32>: UInt32] = [:]
        var newVerts: [Vertex] = []
        var remap = [UInt32](repeating: 0, count: mesh.vertices.count)
        for (i, v) in mesh.vertices.enumerated() {
            let key = SIMD3<Int32>(Int32((v.position.x * inv).rounded()),
                                   Int32((v.position.y * inv).rounded()),
                                   Int32((v.position.z * inv).rounded()))
            if let existing = map[key] {
                remap[i] = existing
            } else {
                let idx = UInt32(newVerts.count)
                map[key] = idx
                remap[i] = idx
                newVerts.append(v)
            }
        }
        var newIndices: [UInt32] = []
        var i = 0
        while i + 2 < mesh.indices.count {
            let a = remap[Int(mesh.indices[i])]
            let b = remap[Int(mesh.indices[i + 1])]
            let c = remap[Int(mesh.indices[i + 2])]
            if a != b && b != c && a != c {
                newIndices += [a, b, c]
            }
            i += 3
        }
        return Mesh(vertices: newVerts, indices: newIndices)
    }

    static func splitTriangles(_ mesh: Mesh) -> Mesh {
        var verts = mesh.vertices
        var indices: [UInt32] = []
        indices.reserveCapacity(mesh.indices.count * 4)
        var cache: [UInt64: UInt32] = [:]

        func midpoint(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let key = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
            if let existing = cache[key] { return existing }
            let va = verts[Int(a)], vb = verts[Int(b)]
            let nv = Vertex(position: (va.position + vb.position) * 0.5,
                            normal: (va.normal + vb.normal).normalized,
                            uv: (va.uv + vb.uv) * 0.5)
            verts.append(nv)
            let idx = UInt32(verts.count - 1)
            cache[key] = idx
            return idx
        }

        var i = 0
        while i + 2 < mesh.indices.count {
            let a = mesh.indices[i], b = mesh.indices[i + 1], c = mesh.indices[i + 2]
            let ab = midpoint(a, b), bc = midpoint(b, c), ca = midpoint(c, a)
            indices += [a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]
            i += 3
        }
        return Mesh(vertices: verts, indices: indices)
    }

    static func laplacianSmooth(_ mesh: Mesh, iterations: Int, factor: Float) -> Mesh {
        guard !mesh.isEmpty else { return mesh }
        let neighbors = mesh.neighborTable()
        var out = mesh
        let f = clampf(factor, 0, 1)
        for _ in 0..<max(0, min(iterations, 30)) {
            let old = out.vertices
            for i in 0..<old.count {
                let ns = neighbors[i]
                if ns.isEmpty { continue }
                var avg = Float3.zero
                for j in ns { avg += old[j].position }
                avg /= Float(ns.count)
                out.vertices[i].position = old[i].position + (avg - old[i].position) * f
            }
        }
        out.recomputeNormals()
        return out
    }

    /// Smooth subdivision: weld, split each triangle into 4, relax, repeat.
    static func subdivide(_ mesh: Mesh, levels: Int) -> Mesh {
        guard levels > 0, !mesh.isEmpty else { return mesh }
        var m = welded(mesh)
        m.recomputeNormals()
        for _ in 0..<min(levels, 3) {
            m = splitTriangles(m)
            m = laplacianSmooth(m, iterations: 1, factor: 0.32)
        }
        return m
    }

    // MARK: Solidify

    /// Two-sided shell. Topology is welded first (primitives duplicate vertices at
    /// seams / face borders), so rim faces are only created along true open boundaries.
    static func solidify(_ mesh: Mesh, thickness: Float) -> Mesh {
        guard !mesh.isEmpty, thickness > 1e-5 else { return mesh }
        let inv: Float = 10000
        var map: [SIMD3<Int32>: Int] = [:]
        var weldedPositions: [Float3] = []
        var remap = [Int](repeating: 0, count: mesh.vertices.count)
        var originalOfWelded: [Int] = []

        for (vi, v) in mesh.vertices.enumerated() {
            let key = SIMD3<Int32>(Int32((v.position.x * inv).rounded()),
                                   Int32((v.position.y * inv).rounded()),
                                   Int32((v.position.z * inv).rounded()))
            if let existing = map[key] {
                remap[vi] = existing
            } else {
                let idx = weldedPositions.count
                map[key] = idx
                remap[vi] = idx
                weldedPositions.append(v.position)
                originalOfWelded.append(vi)
            }
        }

        var weldedTris: [(Int, Int, Int)] = []
        var i = 0
        while i + 2 < mesh.indices.count {
            let a = remap[Int(mesh.indices[i])]
            let b = remap[Int(mesh.indices[i + 1])]
            let c = remap[Int(mesh.indices[i + 2])]
            if a != b && b != c && a != c { weldedTris.append((a, b, c)) }
            i += 3
        }

        // Area-weighted normals on the welded surface drive the inward offset.
        var acc = [Float3](repeating: .zero, count: weldedPositions.count)
        for (a, b, c) in weldedTris {
            let n = simd_cross(weldedPositions[b] - weldedPositions[a],
                               weldedPositions[c] - weldedPositions[a])
            acc[a] += n; acc[b] += n; acc[c] += n
        }
        var weldedNormals = [Float3](repeating: .up, count: weldedPositions.count)
        for k in 0..<weldedPositions.count {
            let l = simd_length(acc[k])
            if l > 1e-9 { weldedNormals[k] = acc[k] / l }
        }

        var counts: [UInt64: Int] = [:]
        var boundaryOrder: [(Int, Int)] = []
        for (a, b, c) in weldedTris {
            for (x, y) in [(a, b), (b, c), (c, a)] {
                let key = UInt64(min(x, y)) << 32 | UInt64(max(x, y))
                counts[key, default: 0] += 1
                if counts[key] == 1 { boundaryOrder.append((x, y)) }
            }
        }

        var out = mesh
        let offset = UInt32(mesh.vertices.count)
        for (vi, v) in mesh.vertices.enumerated() {
            let wn = weldedNormals[remap[vi]]
            out.vertices.append(Vertex(position: v.position - wn * thickness, normal: -wn, uv: v.uv))
        }
        i = 0
        while i + 2 < mesh.indices.count {
            out.indices += [offset + mesh.indices[i], offset + mesh.indices[i + 2], offset + mesh.indices[i + 1]]
            i += 3
        }
        for (x, y) in boundaryOrder {
            let key = UInt64(min(x, y)) << 32 | UInt64(max(x, y))
            guard counts[key] == 1 else { continue }
            let oa = UInt32(originalOfWelded[x])
            let ob = UInt32(originalOfWelded[y])
            let ia = offset + oa
            let ib = offset + ob
            out.indices += [ob, oa, ia, ob, ia, ib]
        }
        return out
    }

    // MARK: Displace

    static func displace(_ mesh: Mesh, strength: Float, scale: Float) -> Mesh {
        guard !mesh.isEmpty else { return mesh }
        var out = mesh
        let s = max(scale, 0.01)
        for i in 0..<out.vertices.count {
            let p = mesh.vertices[i].position
            let n = sin(p.x * s) * sin(p.y * s * 1.3 + 1.7) * sin(p.z * s * 0.8 + 3.1)
                + 0.5 * sin(p.x * s * 2.1 + 0.4) * sin(p.z * s * 1.9 + 2.2)
            out.vertices[i].position = p + mesh.vertices[i].normal * (n * strength)
        }
        out.recomputeNormals()
        return out
    }
}

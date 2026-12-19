import Foundation
import simd

struct Vertex: Codable, Equatable {
    var position: Float3
    var normal: Float3
    var uv: Float2

    init(position: Float3, normal: Float3 = .up, uv: Float2 = .zero) {
        self.position = position
        self.normal = normal
        self.uv = uv
    }
}

struct MeshHit {
    var distance: Float
    var position: Float3
    var normal: Float3
    var triangle: Int
}

/// Indexed triangle mesh in object space. Vertex layout is 48 bytes:
/// position (offset 0), normal (16), uv (32).
struct Mesh: Codable, Equatable {
    var vertices: [Vertex] = []
    var indices: [UInt32] = []

    var isEmpty: Bool { vertices.isEmpty || indices.isEmpty }
    var triangleCount: Int { indices.count / 3 }
    var vertexCount: Int { vertices.count }

    mutating func recomputeNormals() {
        guard !vertices.isEmpty else { return }
        var acc = [Float3](repeating: .zero, count: vertices.count)
        var i = 0
        while i + 2 < indices.count {
            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
            let n = simd_cross(vertices[b].position - vertices[a].position,
                               vertices[c].position - vertices[a].position)
            acc[a] += n; acc[b] += n; acc[c] += n
            i += 3
        }
        for j in 0..<vertices.count {
            let l = simd_length(acc[j])
            vertices[j].normal = l > 1e-9 ? acc[j] / l : .up
        }
    }

    /// Loads vertex normals from an array (unique vertices per normal).
    mutating func setNormals(_ normals: [Float3]) {
        for i in 0..<min(vertices.count, normals.count) {
            vertices[i].normal = normals[i].normalized
        }
    }

    var bounds: (min: Float3, max: Float3) {
        guard let first = vertices.first else { return (.zero, .zero) }
        var lo = first.position, hi = first.position
        for v in vertices {
            lo = simd_min(lo, v.position)
            hi = simd_max(hi, v.position)
        }
        return (lo, hi)
    }

    func transformed(by m: Float4x4) -> Mesh {
        let nm = m.normalMatrix
        var out = self
        for i in 0..<out.vertices.count {
            let p = m * Float4(out.vertices[i].position, 1)
            let n = nm * Float4(out.vertices[i].normal, 0)
            out.vertices[i].position = p.xyz
            let l = simd_length(n.xyz)
            if l > 1e-8 { out.vertices[i].normal = n.xyz / l }
        }
        if m.determinant < 0 { out.flipWinding() }
        return out
    }

    mutating func flipWinding() {
        var i = 0
        while i + 2 < indices.count {
            indices.swapAt(i + 1, i + 2)
            i += 3
        }
    }

    /// Closest ray hit in this mesh's local space.
    func raycast(_ ray: Ray) -> MeshHit? {
        var best: MeshHit?
        var bestT = Float.greatestFiniteMagnitude
        var i = 0
        while i + 2 < indices.count {
            let ia = Int(indices[i]), ib = Int(indices[i + 1]), ic = Int(indices[i + 2])
            let va = vertices[ia], vb = vertices[ib], vc = vertices[ic]
            if let h = rayTriangle(ray, va.position, vb.position, vc.position), h.distance < bestT {
                bestT = h.distance
                let w = 1 - h.u - h.v
                let n = (va.normal * w + vb.normal * h.u + vc.normal * h.v).normalized
                best = MeshHit(distance: h.distance,
                               position: ray.point(at: h.distance),
                               normal: n,
                               triangle: i / 3)
            }
            i += 3
        }
        return best
    }

    /// Flat pair list (a, b, a, b, ...) of unique edges, for wireframe rendering.
    func edgePairs() -> [UInt32] {
        var seen = Set<UInt64>()
        var out: [UInt32] = []
        func add(_ a: UInt32, _ b: UInt32) {
            if a == b { return }
            let lo = UInt64(min(a, b)), hi = UInt64(max(a, b))
            if seen.insert((lo << 32) | hi).inserted {
                out.append(a); out.append(b)
            }
        }
        var i = 0
        while i + 2 < indices.count {
            let a = indices[i], b = indices[i + 1], c = indices[i + 2]
            add(a, b); add(b, c); add(c, a)
            i += 3
        }
        return out
    }

    /// One-ring vertex adjacency table.
    func neighborTable() -> [[Int]] {
        var table = [[Int]](repeating: [], count: vertices.count)
        var i = 0
        while i + 2 < indices.count {
            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
            table[a].append(b); table[a].append(c)
            table[b].append(a); table[b].append(c)
            table[c].append(a); table[c].append(b)
            i += 3
        }
        for k in 0..<table.count {
            table[k] = Array(Set(table[k]))
        }
        return table
    }

    var memoryDescription: String {
        "\(vertexCount) verts / \(triangleCount) tris"
    }
}

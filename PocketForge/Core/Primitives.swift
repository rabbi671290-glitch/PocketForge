import Foundation
import simd

enum PrimitiveKind: String, CaseIterable, Identifiable, Codable {
    case cube, sphere, cylinder, cone, torus, plane, icosphere

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cube: return "Cube"
        case .sphere: return "UV Sphere"
        case .cylinder: return "Cylinder"
        case .cone: return "Cone"
        case .torus: return "Torus"
        case .plane: return "Plane"
        case .icosphere: return "Icosphere"
        }
    }

    var icon: String {
        switch self {
        case .cube: return "cube"
        case .sphere: return "circle.circle"
        case .cylinder: return "cylinder"
        case .cone: return "triangle"
        case .torus: return "circle.dashed"
        case .plane: return "square"
        case .icosphere: return "globe"
        }
    }

    func makeMesh() -> Mesh {
        switch self {
        case .cube: return Primitive.cube()
        case .sphere: return Primitive.sphere()
        case .cylinder: return Primitive.cylinder()
        case .cone: return Primitive.cone()
        case .torus: return Primitive.torus()
        case .plane: return Primitive.plane()
        case .icosphere: return Primitive.icosphere()
        }
    }
}

enum Primitive {

    // MARK: Cube

    static func cube(size: Float = 1.6) -> Mesh {
        let s = size * 0.5
        var verts: [Vertex] = []
        var indices: [UInt32] = []

        func face(_ n: Float3, _ a: Float3, _ b: Float3, _ c: Float3, _ d: Float3) {
            let base = UInt32(verts.count)
            let uv: [Float2] = [Float2(0, 1), Float2(1, 1), Float2(1, 0), Float2(0, 0)]
            for (i, p) in [a, b, c, d].enumerated() {
                verts.append(Vertex(position: p, normal: n, uv: uv[i]))
            }
            indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }

        face(Float3(0, 0, 1), Float3(-s, -s, s), Float3(s, -s, s), Float3(s, s, s), Float3(-s, s, s))
        face(Float3(0, 0, -1), Float3(s, -s, -s), Float3(-s, -s, -s), Float3(-s, s, -s), Float3(s, s, -s))
        face(Float3(1, 0, 0), Float3(s, -s, s), Float3(s, -s, -s), Float3(s, s, -s), Float3(s, s, s))
        face(Float3(-1, 0, 0), Float3(-s, -s, -s), Float3(-s, -s, s), Float3(-s, s, s), Float3(-s, s, -s))
        face(Float3(0, 1, 0), Float3(-s, s, s), Float3(s, s, s), Float3(s, s, -s), Float3(-s, s, -s))
        face(Float3(0, -1, 0), Float3(-s, -s, -s), Float3(s, -s, -s), Float3(s, -s, s), Float3(-s, -s, s))
        return Mesh(vertices: verts, indices: indices)
    }

    // MARK: Plane

    static func plane(size: Float = 2, subdivisions: Int = 8) -> Mesh {
        let n = max(1, subdivisions)
        var verts: [Vertex] = []
        for z in 0...n {
            for x in 0...n {
                let u = Float(x) / Float(n), v = Float(z) / Float(n)
                verts.append(Vertex(position: Float3((u - 0.5) * size, 0, (v - 0.5) * size),
                                    normal: .up,
                                    uv: Float2(u, 1 - v)))
            }
        }
        var indices: [UInt32] = []
        let stride = UInt32(n + 1)
        for z in 0..<n {
            for x in 0..<n {
                let a = UInt32(z) * stride + UInt32(x)
                let b = a + stride
                let c = b + 1
                let d = a + 1
                indices += [a, b, c, a, c, d]
            }
        }
        return Mesh(vertices: verts, indices: indices)
    }

    // MARK: Sphere

    static func sphere(radius: Float = 0.85, segments: Int = 32, rings: Int = 16) -> Mesh {
        var verts: [Vertex] = []
        for r in 0...rings {
            let v = Float(r) / Float(rings)
            let phi = v * .pi
            for s in 0...segments {
                let u = Float(s) / Float(segments)
                let theta = u * 2 * .pi
                let p = Float3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
                verts.append(Vertex(position: p * radius, normal: p, uv: Float2(u, 1 - v)))
            }
        }
        var indices: [UInt32] = []
        let stride = UInt32(segments + 1)
        for r in 0..<rings {
            for s in 0..<segments {
                let a = UInt32(r) * stride + UInt32(s)
                let b = a + 1
                let c = a + stride
                let d = c + 1
                if r > 0 { indices += [a, b, c] }
                if r < rings - 1 { indices += [b, d, c] }
            }
        }
        return Mesh(vertices: verts, indices: indices)
    }

    // MARK: Cylinder

    static func cylinder(radius: Float = 0.7, height: Float = 1.6, segments: Int = 32) -> Mesh {
        var verts: [Vertex] = []
        var indices: [UInt32] = []
        let h = height * 0.5

        // Side (duplicated seam vertices).
        for i in 0...segments {
            let t = Float(i) / Float(segments)
            let a = t * 2 * .pi
            let n = Float3(cos(a), 0, sin(a))
            verts.append(Vertex(position: Float3(n.x * radius, h, n.z * radius), normal: n, uv: Float2(t, 0)))
            verts.append(Vertex(position: Float3(n.x * radius, -h, n.z * radius), normal: n, uv: Float2(t, 1)))
        }
        for i in 0..<segments {
            let a = UInt32(i * 2), b = a + 1, c = a + 2, d = a + 3
            indices += [a, c, b, b, c, d]
        }

        // Caps.
        for (y, normal) in [(h, Float3(0, 1, 0)), (-h, Float3(0, -1, 0))] {
            let centerIndex = UInt32(verts.count)
            verts.append(Vertex(position: Float3(0, y, 0), normal: normal, uv: Float2(0.5, 0.5)))
            let ringStart = UInt32(verts.count)
            for i in 0..<segments {
                let a = Float(i) / Float(segments) * 2 * .pi
                let p = Float3(cos(a) * radius, y, sin(a) * radius)
                verts.append(Vertex(position: p, normal: normal,
                                    uv: Float2(0.5 + cos(a) * 0.5, 0.5 + sin(a) * 0.5)))
            }
            for i in 0..<segments {
                let p0 = ringStart + UInt32(i)
                let p1 = ringStart + UInt32((i + 1) % segments)
                if y > 0 {
                    indices += [centerIndex, p1, p0]
                } else {
                    indices += [centerIndex, p0, p1]
                }
            }
        }
        return Mesh(vertices: verts, indices: indices)
    }

    // MARK: Cone

    static func cone(radius: Float = 0.8, height: Float = 1.7, segments: Int = 32) -> Mesh {
        var verts: [Vertex] = []
        var indices: [UInt32] = []
        let h = height * 0.5
        let slope = radius / height

        // Side: apex + base ring, each segment has its own verts for clean normals/uvs.
        for i in 0..<segments {
            let a0 = Float(i) / Float(segments) * 2 * .pi
            let a1 = Float(i + 1) / Float(segments) * 2 * .pi
            let n0 = Float3(cos(a0), slope, sin(a0)).normalized
            let n1 = Float3(cos(a1), slope, sin(a1)).normalized
            let base = UInt32(verts.count)
            verts.append(Vertex(position: Float3(0, h, 0), normal: n0, uv: Float2(Float(i) / Float(segments), 0)))
            verts.append(Vertex(position: Float3(cos(a0) * radius, -h, sin(a0) * radius), normal: n0,
                                uv: Float2(Float(i) / Float(segments), 1)))
            verts.append(Vertex(position: Float3(cos(a1) * radius, -h, sin(a1) * radius), normal: n1,
                                uv: Float2(Float(i + 1) / Float(segments), 1)))
            // Winding: apex -> next ring vertex -> current ring vertex (outward).
            indices += [base, base + 2, base + 1]
        }

        // Base cap.
        let center = UInt32(verts.count)
        verts.append(Vertex(position: Float3(0, -h, 0), normal: Float3(0, -1, 0), uv: Float2(0.5, 0.5)))
        let ring = UInt32(verts.count)
        for i in 0..<segments {
            let a = Float(i) / Float(segments) * 2 * .pi
            verts.append(Vertex(position: Float3(cos(a) * radius, -h, sin(a) * radius),
                                normal: Float3(0, -1, 0),
                                uv: Float2(0.5 + cos(a) * 0.5, 0.5 + sin(a) * 0.5)))
        }
        for i in 0..<segments {
            indices += [center, ring + UInt32(i), ring + UInt32((i + 1) % segments)]
        }
        return Mesh(vertices: verts, indices: indices)
    }

    // MARK: Torus

    static func torus(majorRadius: Float = 0.75, minorRadius: Float = 0.3,
                      majorSegments: Int = 40, minorSegments: Int = 20) -> Mesh {
        var verts: [Vertex] = []
        for i in 0...majorSegments {
            let u = Float(i) / Float(majorSegments)
            let a = u * 2 * .pi
            for j in 0...minorSegments {
                let v = Float(j) / Float(minorSegments)
                let b = v * 2 * .pi
                let n = Float3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
                let p = Float3((majorRadius + minorRadius * cos(b)) * cos(a),
                               minorRadius * sin(b),
                               (majorRadius + minorRadius * cos(b)) * sin(a))
                verts.append(Vertex(position: p, normal: n, uv: Float2(u, v)))
            }
        }
        var indices: [UInt32] = []
        let stride = UInt32(minorSegments + 1)
        for i in 0..<majorSegments {
            for j in 0..<minorSegments {
                let a = UInt32(i) * stride + UInt32(j)
                let b = a + 1
                let c = a + stride
                let d = c + 1
                indices += [a, b, c, b, d, c]
            }
        }
        return Mesh(vertices: verts, indices: indices)
    }

    // MARK: Icosphere

    static func icosphere(radius: Float = 0.85, subdivisions: Int = 2) -> Mesh {
        let t = Float((1 + sqrt(5.0)) / 2)
        var pos: [Float3] = [
            Float3(-1, t, 0), Float3(1, t, 0), Float3(-1, -t, 0), Float3(1, -t, 0),
            Float3(0, -1, t), Float3(0, 1, t), Float3(0, -1, -t), Float3(0, 1, -t),
            Float3(t, 0, -1), Float3(t, 0, 1), Float3(-t, 0, -1), Float3(-t, 0, 1)
        ].map { $0.normalized }
        var tris: [(Int, Int, Int)] = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)
        ]

        for _ in 0..<max(0, min(subdivisions, 3)) {
            var cache: [UInt64: Int] = [:]
            var newTris: [(Int, Int, Int)] = []
            func midpoint(_ a: Int, _ b: Int) -> Int {
                let key = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
                if let existing = cache[key] { return existing }
                let m = ((pos[a] + pos[b]) * 0.5).normalized
                pos.append(m)
                cache[key] = pos.count - 1
                return pos.count - 1
            }
            for (a, b, c) in tris {
                let ab = midpoint(a, b), bc = midpoint(b, c), ca = midpoint(c, a)
                newTris += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
            }
            tris = newTris
        }

        var verts: [Vertex] = []
        for p in pos {
            verts.append(Vertex(position: p * radius, normal: p,
                                uv: Float2(0.5 + atan2(p.z, p.x) / (2 * .pi), 0.5 - asin(p.y) / .pi)))
        }
        var indices: [UInt32] = []
        for (a, b, c) in tris {
            indices += [UInt32(a), UInt32(b), UInt32(c)]
        }
        return Mesh(vertices: verts, indices: indices)
    }
}

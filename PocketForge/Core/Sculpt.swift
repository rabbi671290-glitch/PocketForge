import Foundation
import simd

enum SculptBrush: String, CaseIterable, Identifiable, Codable {
    case draw, grab, inflate, smooth, flatten, pinch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .draw: return "Draw"
        case .grab: return "Grab"
        case .inflate: return "Inflate"
        case .smooth: return "Smooth"
        case .flatten: return "Flatten"
        case .pinch: return "Pinch"
        }
    }

    var icon: String {
        switch self {
        case .draw: return "pencil.tip"
        case .grab: return "hand.draw"
        case .inflate: return "arrow.up.left.and.arrow.down.right"
        case .smooth: return "drop"
        case .flatten: return "rectangle.compress.vertical"
        case .pinch: return "arrow.down.right.and.arrow.up.left"
        }
    }

    var hint: String {
        switch self {
        case .draw: return "Drag on the surface to build up volume along the normal."
        case .grab: return "Drag to pull vertices with the falloff."
        case .inflate: return "Push vertices outward along their own normals."
        case .smooth: return "Relax vertices toward their neighbors."
        case .flatten: return "Press vertices toward the tangent plane."
        case .pinch: return "Pull vertices toward the brush center."
        }
    }
}

enum SculptEngine {

    @inline(__always)
    static func falloff(_ t: Float) -> Float {
        let x = clampf(1 - t, 0, 1)
        return x * x * (3 - 2 * x)
    }

    /// Applies one brush dab in object space.
    /// - Parameters:
    ///   - center: hit point in object space (contact point for Draw / plane point for others)
    ///   - normal: surface normal in object space at the hit
    ///   - delta: object-space drag movement since the previous event (used by Grab)
    ///   - radius: object-space brush radius
    ///   - strength: local units for Draw/Inflate, or 0...1 blend factor for Smooth/Flatten/Pinch
    static func apply(brush: SculptBrush,
                      to mesh: inout Mesh,
                      center: Float3,
                      normal: Float3,
                      delta: Float3,
                      radius: Float,
                      strength: Float,
                      neighbors: [[Int]]?) {
        guard !mesh.vertices.isEmpty else { return }
        let r = max(radius, 1e-4)
        let n = normal.normalized

        switch brush {
        case .grab:
            for i in 0..<mesh.vertices.count {
                let p = mesh.vertices[i].position
                let d = simd_distance(p, center)
                if d >= r { continue }
                let f = falloff(d / r)
                mesh.vertices[i].position = p + delta * f
            }

        case .draw:
            for i in 0..<mesh.vertices.count {
                let p = mesh.vertices[i].position
                let d = simd_distance(p, center)
                if d >= r { continue }
                let f = falloff(d / r)
                mesh.vertices[i].position = p + n * (strength * f)
            }

        case .inflate:
            for i in 0..<mesh.vertices.count {
                let p = mesh.vertices[i].position
                let d = simd_distance(p, center)
                if d >= r { continue }
                let f = falloff(d / r)
                mesh.vertices[i].position = p + mesh.vertices[i].normal * (strength * f)
            }

        case .smooth:
            guard let neighbors else { return }
            let old = mesh.vertices
            let amount = clampf(strength, 0, 1)
            for i in 0..<old.count {
                let p = old[i].position
                let d = simd_distance(p, center)
                if d >= r { continue }
                let ns = neighbors[i]
                if ns.isEmpty { continue }
                var avg = Float3.zero
                for j in ns { avg += old[j].position }
                avg /= Float(ns.count)
                let f = falloff(d / r) * amount
                mesh.vertices[i].position = p + (avg - p) * f
            }

        case .flatten:
            let amount = clampf(strength, 0, 1)
            let planeConstant = simd_dot(center, n)
            for i in 0..<mesh.vertices.count {
                let p = mesh.vertices[i].position
                let d = simd_distance(p, center)
                if d >= r { continue }
                let f = falloff(d / r) * amount
                let height = simd_dot(p, n) - planeConstant
                mesh.vertices[i].position = p - n * (height * f)
            }

        case .pinch:
            let amount = clampf(strength, 0, 1) * 0.6
            for i in 0..<mesh.vertices.count {
                let p = mesh.vertices[i].position
                let d = simd_distance(p, center)
                if d >= r { continue }
                let f = falloff(d / r) * amount
                var dir = center - p
                dir -= n * simd_dot(dir, n)
                mesh.vertices[i].position = p + dir * f
            }
        }
    }
}

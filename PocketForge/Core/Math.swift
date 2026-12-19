import Foundation
import simd

typealias Float2 = SIMD2<Float>
typealias Float3 = SIMD3<Float>
typealias Float4 = SIMD4<Float>
typealias Float4x4 = simd_float4x4

extension Float3 {
    static let one = Float3(repeating: 1)
    static let up = Float3(0, 1, 0)
    var length: Float { simd_length(self) }
    var normalized: Float3 {
        let l = simd_length(self)
        return l > 1e-7 ? self / l : .up
    }
    var xy: Float2 { Float2(x, y) }
}

extension Float4 {
    var xyz: Float3 { Float3(x, y, z) }
    init(_ v: Float3, _ w: Float) { self.init(v.x, v.y, v.z, w) }
}

func clampf(_ x: Float, _ lo: Float, _ hi: Float) -> Float { min(max(x, lo), hi) }
func lerpf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func lerp3(_ a: Float3, _ b: Float3, _ t: Float) -> Float3 { a + (b - a) * t }
func degToRad(_ d: Float) -> Float { d * .pi / 180 }
func radToDeg(_ r: Float) -> Float { r * 180 / .pi }

extension Float4x4 {
    init(translation t: Float3) {
        self = matrix_identity_float4x4
        columns.3 = Float4(t, 1)
    }

    init(scale s: Float3) {
        self = matrix_identity_float4x4
        columns.0.x = s.x
        columns.1.y = s.y
        columns.2.z = s.z
    }

    init(rotationX a: Float) {
        self = matrix_identity_float4x4
        let c = cos(a), s = sin(a)
        columns.1 = Float4(0, c, s, 0)
        columns.2 = Float4(0, -s, c, 0)
    }

    init(rotationY a: Float) {
        self = matrix_identity_float4x4
        let c = cos(a), s = sin(a)
        columns.0 = Float4(c, 0, -s, 0)
        columns.2 = Float4(s, 0, c, 0)
    }

    init(rotationZ a: Float) {
        self = matrix_identity_float4x4
        let c = cos(a), s = sin(a)
        columns.0 = Float4(c, s, 0, 0)
        columns.1 = Float4(-s, c, 0, 0)
    }

    /// Euler angles in degrees, applied Z then Y then X (matches Blender's default XYZ order).
    static func rotation(eulerDegrees e: Float3) -> Float4x4 {
        Float4x4(rotationZ: degToRad(e.z))
            * Float4x4(rotationY: degToRad(e.y))
            * Float4x4(rotationX: degToRad(e.x))
    }

    static func perspective(fovYDegrees: Float, aspect: Float, near: Float, far: Float) -> Float4x4 {
        let ys = 1 / tan(degToRad(fovYDegrees) * 0.5)
        let xs = ys / max(aspect, 1e-4)
        let zs = far / (near - far)
        return Float4x4(columns: (
            Float4(xs, 0, 0, 0),
            Float4(0, ys, 0, 0),
            Float4(0, 0, zs, -1),
            Float4(0, 0, zs * near, 0)
        ))
    }

    static func lookAt(eye: Float3, target: Float3, up: Float3) -> Float4x4 {
        let f = (target - eye).normalized
        let s = simd_cross(f, up).normalized
        let u = simd_cross(s, f)
        return Float4x4(columns: (
            Float4(s.x, u.x, -f.x, 0),
            Float4(s.y, u.y, -f.y, 0),
            Float4(s.z, u.z, -f.z, 0),
            Float4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        ))
    }

    /// Inverse-transpose for transforming normals.
    var normalMatrix: Float4x4 { inverse.transpose }
}

struct Ray {
    var origin: Float3
    var direction: Float3

    func point(at t: Float) -> Float3 { origin + direction * t }

    func transformed(by m: Float4x4) -> Ray {
        let o = m * Float4(origin, 1)
        let d = m * Float4(direction, 0)
        return Ray(origin: o.xyz, direction: d.xyz.normalized)
    }
}

struct RayTriangleHit {
    var distance: Float
    var u: Float
    var v: Float
}

/// Moller-Trumbore ray/triangle intersection.
func rayTriangle(_ ray: Ray, _ v0: Float3, _ v1: Float3, _ v2: Float3) -> RayTriangleHit? {
    let e1 = v1 - v0
    let e2 = v2 - v0
    let p = simd_cross(ray.direction, e2)
    let det = simd_dot(e1, p)
    if abs(det) < 1e-7 { return nil }
    let invDet = 1 / det
    let s = ray.origin - v0
    let u = simd_dot(s, p) * invDet
    if u < 0 || u > 1 { return nil }
    let q = simd_cross(s, e1)
    let v = simd_dot(ray.direction, q) * invDet
    if v < 0 || u + v > 1 { return nil }
    let t = simd_dot(e2, q) * invDet
    if t <= 1e-5 { return nil }
    return RayTriangleHit(distance: t, u: u, v: v)
}

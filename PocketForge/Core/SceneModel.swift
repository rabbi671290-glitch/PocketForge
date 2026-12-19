import Foundation
import simd

// MARK: - Surface (material)

struct Surface: Codable, Equatable {
    var name: String
    var baseColor: Float4
    var metallic: Float
    var roughness: Float
    var emission: Float

    static let presets: [Surface] = [
        Surface(name: "Clay", baseColor: Float4(0.72, 0.56, 0.42, 1), metallic: 0.0, roughness: 0.72, emission: 0),
        Surface(name: "Porcelain", baseColor: Float4(0.90, 0.88, 0.84, 1), metallic: 0.0, roughness: 0.22, emission: 0),
        Surface(name: "Gold", baseColor: Float4(1.00, 0.76, 0.33, 1), metallic: 1.0, roughness: 0.24, emission: 0),
        Surface(name: "Copper", baseColor: Float4(0.95, 0.52, 0.36, 1), metallic: 1.0, roughness: 0.32, emission: 0),
        Surface(name: "Chrome", baseColor: Float4(0.86, 0.88, 0.92, 1), metallic: 1.0, roughness: 0.08, emission: 0),
        Surface(name: "Jade", baseColor: Float4(0.22, 0.62, 0.48, 1), metallic: 0.0, roughness: 0.35, emission: 0),
        Surface(name: "Cobalt Glaze", baseColor: Float4(0.16, 0.35, 0.78, 1), metallic: 0.0, roughness: 0.15, emission: 0),
        Surface(name: "Coral", baseColor: Float4(0.93, 0.44, 0.36, 1), metallic: 0.0, roughness: 0.55, emission: 0),
        Surface(name: "Obsidian", baseColor: Float4(0.06, 0.065, 0.08, 1), metallic: 0.2, roughness: 0.12, emission: 0),
        Surface(name: "Matte Black", baseColor: Float4(0.04, 0.04, 0.045, 1), metallic: 0.0, roughness: 0.92, emission: 0),
        Surface(name: "Ember", baseColor: Float4(1.0, 0.36, 0.12, 1), metallic: 0.0, roughness: 0.5, emission: 1.0),
        Surface(name: "Mint", baseColor: Float4(0.62, 0.88, 0.78, 1), metallic: 0.0, roughness: 0.42, emission: 0)
    ]

    static func preset(_ index: Int) -> Surface {
        let i = ((index % presets.count) + presets.count) % presets.count
        return presets[i]
    }
}

// MARK: - Transform

struct ObjectTransform: Codable, Equatable {
    var position: Float3 = .zero
    var rotation: Float3 = .zero   // Euler degrees (XYZ)
    var scale: Float3 = .one

    var matrix: Float4x4 {
        Float4x4(translation: position)
            * Float4x4.rotation(eulerDegrees: rotation)
            * Float4x4(scale: scale)
    }

    static func lerp(_ a: ObjectTransform, _ b: ObjectTransform, _ t: Float) -> ObjectTransform {
        ObjectTransform(position: lerp3(a.position, b.position, t),
                        rotation: lerp3(a.rotation, b.rotation, t),
                        scale: lerp3(a.scale, b.scale, t))
    }
}

// MARK: - Animation

struct Keyframe: Codable, Equatable {
    var time: Float
    var transform: ObjectTransform
}

struct KeyframeTrack: Codable, Equatable {
    private(set) var keys: [Keyframe] = []

    mutating func setKey(_ key: Keyframe, tolerance: Float = 0.02) {
        keys.removeAll { abs($0.time - key.time) <= tolerance }
        keys.append(key)
        keys.sort { $0.time < $1.time }
    }

    mutating func removeKey(near time: Float, tolerance: Float = 0.03) {
        keys.removeAll { abs($0.time - time) <= tolerance }
    }

    func hasKey(near time: Float, tolerance: Float = 0.03) -> Bool {
        keys.contains { abs($0.time - time) <= tolerance }
    }

    func sample(at time: Float, fallback: ObjectTransform) -> ObjectTransform {
        guard !keys.isEmpty else { return fallback }
        if time <= keys[0].time { return keys[0].transform }
        if let last = keys.last, time >= last.time { return last.transform }
        for i in 0..<(keys.count - 1) {
            let a = keys[i], b = keys[i + 1]
            if time >= a.time && time <= b.time {
                let span = max(b.time - a.time, 1e-5)
                return ObjectTransform.lerp(a.transform, b.transform, (time - a.time) / span)
            }
        }
        return fallback
    }
}

// MARK: - Object

struct SceneObject: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var mesh: Mesh
    var transform = ObjectTransform()
    var surface = Surface.preset(0)
    var modifiers: [MeshModifier] = []
    var isVisible = true
    var track: KeyframeTrack? = nil
    /// Bumped whenever the base mesh changes so render caches can rebuild.
    var revision = 0

    var isSubdivided: Bool {
        modifiers.contains { if case .subdivision = $0 { return true } else { return false } }
    }

    func evaluatedMesh() -> Mesh {
        var m = mesh
        for mod in modifiers { m = mod.apply(to: m) }
        return m
    }

    func evaluatedMesh(baseOnly: Bool) -> Mesh {
        baseOnly ? mesh : evaluatedMesh()
    }

    func transform(at time: Float) -> ObjectTransform {
        track?.sample(at: time, fallback: transform) ?? transform
    }
}

// MARK: - Scene graph

struct SceneGraph: Codable, Equatable {
    var name: String = "Untitled"
    var objects: [SceneObject] = []
    var duration: Float = 10
    var fps: Float = 24
    var exposure: Float = 1.0

    var triangleCount: Int {
        objects.reduce(0) { $0 + $1.evaluatedMesh().triangleCount }
    }

    func index(of id: UUID) -> Int? {
        objects.firstIndex { $0.id == id }
    }
}

// MARK: - Orbit camera

struct OrbitCamera: Equatable {
    var target: Float3 = Float3(0, 0.55, 0)
    var distance: Float = 7.0
    var yaw: Float = -0.65
    var pitch: Float = 0.36
    var fov: Float = 45

    var position: Float3 {
        let cp = cos(pitch), sp = sin(pitch)
        let dir = Float3(sin(yaw) * cp, sp, cos(yaw) * cp)
        return target + dir * distance
    }

    var forward: Float3 { (target - position).normalized }
    var right: Float3 { simd_cross(forward, .up).normalized }
    var up: Float3 { simd_cross(right, forward).normalized }

    func viewMatrix() -> Float4x4 {
        Float4x4.lookAt(eye: position, target: target, up: .up)
    }

    func projectionMatrix(aspect: Float) -> Float4x4 {
        Float4x4.perspective(fovYDegrees: fov, aspect: aspect, near: 0.05, far: 300)
    }

    func viewProjection(aspect: Float) -> Float4x4 {
        projectionMatrix(aspect: aspect) * viewMatrix()
    }

    mutating func orbit(delta: Float2, sensitivity: Float = 0.008) {
        yaw -= delta.x * sensitivity
        pitch = clampf(pitch + delta.y * sensitivity, -1.5, 1.5)
    }

    mutating func pan(delta: Float2, viewportHeight: Float) {
        let scale = 2 * distance * tan(degToRad(fov) * 0.5) / max(viewportHeight, 1)
        target -= right * (delta.x * scale)
        target += up * (delta.y * scale)
    }

    mutating func zoom(factor: Float) {
        distance = clampf(distance / max(factor, 0.01), 0.6, 80)
    }

    mutating func frame(radius: Float) {
        distance = clampf(radius / tan(degToRad(fov) * 0.5) * 1.35, 1.2, 80)
    }

    /// Screen point (UIKit coords, origin top-left) -> world ray.
    func ray(at point: CGPoint, viewSize: CGSize) -> Ray {
        let aspect = Float(max(viewSize.width, 1) / max(viewSize.height, 1))
        let inv = viewProjection(aspect: aspect).inverse
        let ndcX = Float(point.x / max(viewSize.width, 1)) * 2 - 1
        let ndcY = 1 - Float(point.y / max(viewSize.height, 1)) * 2
        let nearH = inv * Float4(ndcX, ndcY, 0, 1)
        let farH = inv * Float4(ndcX, ndcY, 1, 1)
        let nearP = nearH.xyz / nearH.w
        let farP = farH.xyz / farH.w
        return Ray(origin: nearP, direction: (farP - nearP).normalized)
    }
}

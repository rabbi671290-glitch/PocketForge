import Foundation
import simd

/// Must match CameraUniforms in Shaders.metal (128 bytes).
struct CameraUniforms {
    var viewProjection: Float4x4
    var cameraPosition: Float4
    var lightDirection: Float4   // xyz: direction light travels, w: intensity
    var lightColor: Float4
    var params: Float4           // x: time, y: exposure, z: aspect, w: reserved
}

/// Must match ObjectUniforms in Shaders.metal (160 bytes).
struct ObjectUniforms {
    var model: Float4x4
    var normalMatrix: Float4x4
    var baseColor: Float4
    var material: Float4         // x: metallic, y: roughness, z: selected, w: emission
}

/// Must match LineVertexIn in Shaders.metal (32 bytes).
struct LineVertex {
    var position: Float3
    var color: Float4
}

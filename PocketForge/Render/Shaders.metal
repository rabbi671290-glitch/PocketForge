#include <metal_stdlib>
using namespace metal;

struct CameraUniforms {
    float4x4 viewProjection;
    float4 cameraPosition;
    float4 lightDirection;   // xyz: travel direction of key light, w: intensity
    float4 lightColor;
    float4 params;           // x: time, y: exposure, z: aspect, w: reserved
};

struct ObjectUniforms {
    float4x4 model;
    float4x4 normalMatrix;
    float4 baseColor;
    float4 material;         // x: metallic, y: roughness, z: selected, w: emission
};

struct MeshVertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
    float2 uv       [[attribute(2)]];
};

struct MeshVertexOut {
    float4 position [[position]];
    float3 worldPosition;
    float3 normal;
    float2 uv;
};

vertex MeshVertexOut mesh_vertex(MeshVertexIn in [[stage_in]],
                                 constant CameraUniforms &camera [[buffer(1)]],
                                 constant ObjectUniforms &object [[buffer(2)]]) {
    float4 world = object.model * float4(in.position, 1.0);
    MeshVertexOut out;
    out.position = camera.viewProjection * world;
    out.worldPosition = world.xyz;
    out.normal = (object.normalMatrix * float4(in.normal, 0.0)).xyz;
    out.uv = in.uv;
    return out;
}

constant float PF_PI = 3.14159265359;

static float distributionGGX(float NdotH, float roughness) {
    float a = roughness * roughness;
    float a2 = a * a;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PF_PI * d * d, 1e-5);
}

static float geometrySchlick(float NdotX, float roughness) {
    float r = roughness + 1.0;
    float k = (r * r) / 8.0;
    return NdotX / max(NdotX * (1.0 - k) + k, 1e-5);
}

static float3 fresnelSchlick(float cosTheta, float3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

static float3 skyRadiance(float3 dir, float3 sunDir) {
    float up = dir.y;
    float3 zenith = float3(0.055, 0.075, 0.11);
    float3 horizon = float3(0.20, 0.21, 0.24);
    float3 ground = float3(0.035, 0.03, 0.026);
    float3 col;
    if (up > 0.0) {
        col = mix(horizon, zenith, pow(clamp(up, 0.0, 1.0), 0.55));
    } else {
        col = mix(horizon * 0.55, ground, clamp(-up * 2.0, 0.0, 1.0));
    }
    float sunDot = clamp(dot(dir, sunDir), 0.0, 1.0);
    col += float3(1.0, 0.86, 0.68) * pow(sunDot, 380.0) * 9.0;
    col += float3(1.0, 0.72, 0.48) * pow(sunDot, 6.0) * 0.28;
    return col;
}

static float3 acesFilm(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

fragment float4 mesh_fragment(MeshVertexOut in [[stage_in]],
                              bool frontFacing [[front_facing]],
                              constant CameraUniforms &camera [[buffer(1)]],
                              constant ObjectUniforms &object [[buffer(2)]]) {
    float3 N = normalize(in.normal);
    if (!frontFacing) N = -N;
    float3 V = normalize(camera.cameraPosition.xyz - in.worldPosition);
    float3 L = normalize(-camera.lightDirection.xyz);
    float3 sunDir = L;
    float3 H = normalize(V + L);

    float metallic = clamp(object.material.x, 0.0, 1.0);
    float roughness = clamp(object.material.y, 0.045, 1.0);
    float selected = object.material.z;
    float emission = object.material.w;
    float3 albedo = object.baseColor.rgb;

    float NdotL = clamp(dot(N, L), 0.0, 1.0);
    float NdotV = max(dot(N, V), 1e-4);
    float NdotH = clamp(dot(N, H), 0.0, 1.0);
    float VdotH = clamp(dot(V, H), 0.0, 1.0);

    // Key light: Cook-Torrance GGX.
    float3 F0 = mix(float3(0.04), albedo, metallic);
    float D = distributionGGX(NdotH, roughness);
    float G = geometrySchlick(NdotV, roughness) * geometrySchlick(NdotL, roughness);
    float3 F = fresnelSchlick(VdotH, F0);
    float3 spec = (D * G * F) / max(4.0 * NdotV * NdotL, 1e-4);
    float3 kd = (1.0 - F) * (1.0 - metallic);
    float3 radiance = camera.lightColor.rgb * camera.lightDirection.w;
    float3 direct = (kd * albedo / PF_PI + spec) * radiance * NdotL;

    // Cool fill light from the left / back.
    float3 L2 = normalize(float3(-0.7, 0.35, 0.65));
    float fillNdotL = clamp(dot(N, L2), 0.0, 1.0);
    float3 fill = albedo * (1.0 - metallic) * float3(0.20, 0.26, 0.36) * fillNdotL * 0.55;

    // Image-based ambient from the procedural studio sky.
    float3 R = reflect(-V, N);
    float3 irradiance = skyRadiance(N, sunDir);
    float3 reflection = skyRadiance(R, sunDir) * 0.8;
    float3 ambientDiffuse = albedo * irradiance * (1.0 - metallic) * 0.55;
    float3 ambientSpec = reflection * F0 * (1.0 - roughness * 0.6) * 0.7;
    float fresnelRim = pow(1.0 - NdotV, 4.0);
    float3 ambient = ambientDiffuse + ambientSpec + reflection * fresnelRim * (0.25 + metallic * 0.4);

    float3 color = direct + fill + ambient + albedo * emission * 5.0;
    color *= max(camera.params.y, 0.0);

    // Selection: warm fresnel rim.
    color += float3(1.0, 0.48, 0.10) * fresnelRim * selected * 2.4;

    color = acesFilm(color);
    return float4(color, 1.0);
}

// MARK: - Lines (grid, wireframe)

struct LineVertexIn {
    float3 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
};

struct LineVertexOut {
    float4 position [[position]];
    float4 color;
};

vertex LineVertexOut line_vertex(LineVertexIn in [[stage_in]],
                                 constant CameraUniforms &camera [[buffer(1)]],
                                 constant float4x4 &model [[buffer(2)]]) {
    LineVertexOut out;
    float4 world = model * float4(in.position, 1.0);
    out.position = camera.viewProjection * world;
    out.color = in.color;
    return out;
}

fragment float4 line_fragment(LineVertexOut in [[stage_in]]) {
    return in.color;
}

// MARK: - Background gradient

struct BackgroundOut {
    float4 position [[position]];
};

vertex BackgroundOut background_vertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    BackgroundOut out;
    out.position = float4(p * 2.0 - 1.0, 1.0, 1.0);
    return out;
}

fragment float4 background_fragment(BackgroundOut in [[stage_in]],
                                    constant float4 &viewport [[buffer(0)]]) {
    float2 uv = in.position.xy / max(viewport.xy, float2(1.0, 1.0));
    float3 top = float3(0.040, 0.046, 0.058);
    float3 bottom = float3(0.012, 0.013, 0.017);
    float3 col = mix(top, bottom, smoothstep(0.0, 1.0, uv.y));
    float2 c = (uv - 0.5) * float2(viewport.x / max(viewport.y, 1.0), 1.0);
    col *= 1.0 - dot(c, c) * 0.55;
    return float4(col, 1.0);
}

// Compiled at run time: without Xcode there is no offline Metal compiler.
// All positions are in points with the origin at the top-left; colours are premultiplied.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

static float4 place(float2 point, float2 view) {
    return float4(point.x / view.x * 2 - 1, 1 - point.y / view.y * 2, 0, 1);
}

struct Sprite { float2 center; float size; float angle; float alpha; uint slice; };
struct SpriteOut { float4 position [[position]]; float2 uv; float alpha; uint slice [[flat]]; };

vertex SpriteOut spriteVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                              const device Sprite *sprites [[buffer(0)]], constant float2 &view [[buffer(1)]]) {
    Sprite s = sprites[instanceID];
    float2 corner = float2(vertexID & 1, vertexID >> 1);
    float2 local = (corner - 0.5) * s.size;
    float c = cos(s.angle), n = sin(s.angle);
    SpriteOut out;
    out.position = place(s.center + float2(local.x * c - local.y * n, local.x * n + local.y * c), view);
    out.uv = corner;
    out.alpha = s.alpha;
    out.slice = s.slice;
    return out;
}

fragment float4 spriteFragment(SpriteOut in [[stage_in]], texture2d_array<float> atlas [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear);
    return atlas.sample(smooth, in.uv, in.slice) * in.alpha;
}

struct Solid { float2 position; float edge; float4 color; };
struct SolidOut { float4 position [[position]]; float4 color; float edge; };

vertex SolidOut solidVertex(uint vertexID [[vertex_id]], const device Solid *vertices [[buffer(0)]],
                            constant float2 &view [[buffer(1)]]) {
    SolidOut out;
    out.position = place(vertices[vertexID].position, view);
    out.color = vertices[vertexID].color;
    out.edge = vertices[vertexID].edge;
    return out;
}

// `edge` is the depth below the surface in points: the topmost point of it fades in, so no stair steps
fragment float4 solidFragment(SolidOut in [[stage_in]]) { return in.color * saturate(in.edge); }

struct Picture { float2 center; float2 size; float angle; float facing; };
struct PictureOut { float4 position [[position]]; float2 uv; };

vertex PictureOut pictureVertex(uint vertexID [[vertex_id]], constant Picture &p [[buffer(0)]],
                                constant float2 &view [[buffer(1)]]) {
    float2 corner = float2(vertexID & 1, vertexID >> 1);
    float2 local = (corner - 0.5) * p.size;
    float c = cos(p.angle), n = sin(p.angle);
    PictureOut out;
    out.position = place(p.center + float2(local.x * c - local.y * n, local.x * n + local.y * c), view);
    out.uv = float2(p.facing < 0 ? 1 - corner.x : corner.x, corner.y);
    return out;
}

fragment float4 pictureFragment(PictureOut in [[stage_in]], texture2d<float> art [[texture(1)]]) {
    constexpr sampler smooth(filter::linear);
    return art.sample(smooth, in.uv);
}

struct EraseOut { float4 position [[position]]; float2 offset; float2 half_size [[flat]]; };

vertex EraseOut eraseVertex(uint vertexID [[vertex_id]], constant float4 &frame [[buffer(0)]],
                            constant float2 &view [[buffer(1)]]) {
    float2 corner = float2(vertexID & 1, vertexID >> 1);
    EraseOut out;
    out.position = place(frame.xy + corner * frame.zw, view);
    out.half_size = frame.zw / 2;
    out.offset = (corner - 0.5) * frame.zw;
    return out;
}

// the alpha is how much of this pixel the rounded window rectangle covers
fragment float4 eraseFragment(EraseOut in [[stage_in]]) {
    const float radius = 16;   // SnowWindow.corner
    float2 q = abs(in.offset) - in.half_size + radius;
    float distance = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    return float4(0, 0, 0, clamp(0.5 - distance / max(fwidth(distance), 0.001), 0.0, 1.0));
}
"""

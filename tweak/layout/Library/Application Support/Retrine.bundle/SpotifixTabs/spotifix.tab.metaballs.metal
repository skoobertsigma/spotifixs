#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, bass;
    float4 color0, color1, paramSlots, elementRects[32];
};

// Distance in points to the capsule or either tab platter.
float edge(float2 p, float4 rect, float2 size) {
    if (rect.z <= 0.0f) return 10000.0f;
    float2 h = rect.zw * size * 0.5f;
    float r = min(h.x, h.y);
    float2 q = abs(p - rect.xy * size - h) - h + r;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - r;
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    float d = min(edge(p, f.elementRects[0], f.viewSize),
                  min(edge(p, f.elementRects[16], f.viewSize), edge(p, f.elementRects[17], f.viewSize)));
    if (d > 16.0f) return float4(0.0f);
    float t = f.time * (0.34f * f.paramSlots.y);
    float2 uv = p / f.viewSize;
    float4 phase = float4(0.0f, 1.7f, 3.2f, 5.1f) + t * float4(1.0f, -0.8f, 1.3f, -1.1f);
    float4 x = (uv.x - 0.5f - 0.42f * cos(phase)) * f.viewSize.x;
    float4 y = (uv.y - 0.48f - 0.28f * sin(1.6f * phase)) * f.viewSize.y;
    float4 light = (2200.0f + f.bass * 1100.0f) / (x*x + y*y + 560.0f);
    float total = dot(light, float4(1.0f));
    float blend = (light.y + light.w) / total;
    float3 teal = mix(float3(0.07f, 0.96f, 1.0f), f.color0.rgb, 0.48f);
    float3 violet = mix(float3(0.95f, 0.23f, 1.0f), f.color1.rgb, 0.48f);
    float3 ink = mix(teal, violet, blend);
    float rim = 1.0f - smoothstep(0.0f, 2.7f, abs(d));
    float contour = 1.0f - smoothstep(0.0f, 0.2f, abs(total - 1.45f));
    float alpha = (0.07f + 0.14f * smoothstep(0.3f, 1.7f, total) + 0.45f * rim + 0.1f * contour)
                * (1.0f - smoothstep(0.0f, 16.0f, d)) * f.paramSlots.x;
    return float4(mix(ink, float3(1.0f), 0.38f * rim) * alpha, alpha);
}

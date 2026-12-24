#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, beat, beatPhase, beatConfidence;
    float4 color0, barTab, paramSlots, elementRects[32];
};

// Distance in points to the capsule or either tab platter.
float edge(float2 p, float4 rect, float2 size) {
    if (rect.z <= 0.0f) return 10000.0f;
    float2 h = rect.zw * size * 0.5f;
    float r = min(h.x, h.y);
    float2 q = abs(p - rect.xy * size - h) - h + r;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - r;
}

float ring(float travel) {
    float distanceToRing = abs(travel - round(travel));
    return 1.0f - smoothstep(0.0f, 0.13f, distanceToRing);
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    float d = min(edge(p, f.elementRects[0], f.viewSize),
                  min(edge(p, f.elementRects[16], f.viewSize), edge(p, f.elementRects[17], f.viewSize)));
    if (d > 12.0f) return float4(0.0f);
    float4 lit = f.elementRects[28];
    float4 art = f.elementRects[1].z > 0.0f ? f.elementRects[1] : lit;
    float2 source = (art.xy + art.zw * 0.5f) * f.viewSize;
    float2 selection = (lit.xy + lit.zw * 0.5f) * f.viewSize;
    float phase = f.beatConfidence > 0.3f ? f.beatPhase : f.time * 0.74f;
    float waves = ring(length(p - source) / 78.0f - phase);
    float age = f.barTab.z;
    float pulse = 0.0f;
    if (age < 1.35f) {
        float radius = length(p - selection);
        pulse = (1.0f - smoothstep(0.0f, 24.0f, abs(radius - age * 285.0f))) * (1.0f - age / 1.35f);
    }
    float rim = 1.0f - smoothstep(0.0f, 3.4f, abs(d));
    float light = 0.14f + waves * (0.47f + f.paramSlots.w * 0.4f * f.beat) + 0.9f * pulse;
    float alpha = min(1.0f, light) * (0.29f + 0.54f * rim) * (1.0f - smoothstep(0.0f, 12.0f, d));
    float3 tint = mix(f.paramSlots.rgb, f.color0.rgb, 0.28f);
    return float4(mix(tint, float3(1.0f), 0.55f * pulse + 0.25f * rim) * alpha, alpha);
}

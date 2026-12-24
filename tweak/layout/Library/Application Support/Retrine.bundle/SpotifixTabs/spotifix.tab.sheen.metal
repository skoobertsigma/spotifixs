#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, beatCount, beatPhase, beatConfidence;
    float4 barTab, paramSlots, elementRects[32];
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
    if (d > 2.0f) return float4(0.0f);
    // Let a tab change launch a fresh streak, then return to the four-beat sweep.
    float phase = f.beatConfidence > 0.3f ? fract((f.beatCount + f.beatPhase) * 0.25f) : fract(f.time * 0.31f);
    float travel = f.barTab.z < 0.8f ? f.barTab.z * 1.25f : phase;
    if (f.barTab.z < 0.8f && f.barTab.x > f.barTab.y) travel = 1.0f - travel;
    float width = f.paramSlots.w;
    float offset = p.x - 0.32f * (p.y - 0.5f * f.viewSize.y);
    float x = (offset - mix(-width - 45.0f, f.viewSize.x + width + 45.0f, travel)) / width;
    float glare = 1.0f - smoothstep(0.0f, 1.0f, abs(x));
    float glint = 1.0f - smoothstep(0.0f, 0.085f, abs(x + 0.33f));
    float rim = 1.0f - smoothstep(0.1f, 2.1f, abs(d));
    float alpha = (0.18f * glare + 0.16f * glint + rim * (0.09f + 0.6f * glare))
                * (1.0f - smoothstep(0.0f, 2.0f, d));
    float3 ink = mix(f.paramSlots.rgb, float3(1.0f), 0.7f * glint);
    return float4(ink * alpha, alpha);
}

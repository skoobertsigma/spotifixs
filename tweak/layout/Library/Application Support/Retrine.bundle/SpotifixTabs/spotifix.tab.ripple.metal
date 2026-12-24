#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, beat, beatPhase, beatConfidence;
    float4 color0, barTab, paramSlots, elementRects[32];
    float barRadii[32];
};

// Distance in points to a tab platter.
float edge(float2 p, float4 rect, float2 size, float radius) {
    if (rect.z <= 0.0f) return 10000.0f;
    float2 h = rect.zw * size * 0.5f;
    float r = min(h.x, h.y);
    if (radius > 0.0f) r = min(r, radius);
    float2 q = abs(p - rect.xy * size - h) - h + r;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - r;
}

float ring(float travel) {
    float distanceToRing = abs(travel - round(travel));
    return 1.0f - smoothstep(0.0f, 0.13f, distanceToRing);
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    float4 glass = f.elementRects[16];
    float d = edge(p, glass, f.viewSize, f.barRadii[16]);
    if (d >= 0.0f) {
        glass = f.elementRects[17];
        d = edge(p, glass, f.viewSize, f.barRadii[17]);
        if (d >= 0.0f) return float4(0.0f);
    }
    float2 span = glass.zw * f.viewSize;
    float2 local = p - glass.xy * f.viewSize;
    float inset = -d;
    float clip = smoothstep(0.0f, 1.0f, inset);
    float rim = 1.0f - smoothstep(0.8f, 3.0f, inset);
    float bevel = 1.0f - smoothstep(1.0f, 11.0f, inset);
    float4 lit = f.elementRects[28];
    if (lit.z == 0.0f) lit = glass;
    float2 origin = (lit.xy + lit.zw * 0.5f) * f.viewSize;
    float2 q = p - origin;
    // Elliptical wave fronts read as ripples in a shallow pool of glass.
    float radius = length(float2(q.x, q.y * 2.75f));
    float phase = f.beatConfidence > 0.3f ? f.beatPhase : f.time * 0.74f;
    float cycle = radius / 73.0f - phase;
    float crest = ring(cycle);
    float echo = ring(cycle + 0.115f);
    float pulse = 0.0f;
    float age = f.barTab.z;
    if (age < 1.35f)
        pulse = (1.0f - smoothstep(0.0f,18.0f,abs(radius-age*300.0f))) * (1.0f-age/1.35f);
    float energy = crest * (0.64f + 0.32f*f.beat*f.paramSlots.w) + 0.2f*echo + pulse;
    float spill = 1.0f - smoothstep(0.0f, 0.5f*span.x, abs(local.x - 0.5f*span.x));
    float alpha = (0.08f*bevel + (0.12f + 0.32f*bevel + 0.2f*rim)*energy + 0.26f*rim*spill);
    float3 tint = mix(f.paramSlots.rgb, float3(0.18f,0.38f,1.0f), 0.6f*echo);
    tint = mix(tint, f.color0.rgb, 0.15f);
    float3 ink = mix(tint, float3(1.0f), 0.42f * crest * bevel + 0.35f * pulse);
    alpha = min(0.9f, alpha) * clip;
    return float4(ink * alpha, alpha);
}

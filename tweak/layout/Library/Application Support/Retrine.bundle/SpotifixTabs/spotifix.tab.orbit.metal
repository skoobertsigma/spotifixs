#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, playing, beat;
    float4 barRect, barTab, paramSlots, elementRects[32];
};

float oval(float2 p, float2 radii) {
    return (length(p / radii) - 1.0f) * min(radii.x, radii.y);
}

float coverage(float d) {
    return 1.0f - smoothstep(-0.56f, 0.56f, d);
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    float4 lit = f.elementRects[28];
    if (lit.z <= 0.0f) lit = f.elementRects[16];
    if (lit.z <= 0.0f) return float4(0.0f);
    float top = (lit.y + lit.w) * f.viewSize.y;
    if (p.y < top - 11.0f || p.y > top + 24.0f) return float4(0.0f);
    float x = (lit.x + 0.5f * lit.z) * f.viewSize.x;
    float leap = 0.0f;
    if (f.barTab.z < 0.48f) {
        float t = saturate(f.barTab.z / 0.48f);
        if (f.barTab.x >= 0.0f && f.barTab.x < 6.0f) {
            float4 old = f.elementRects[22 + int(f.barTab.x)];
            if (old.z > 0.0f) x = mix((old.x + 0.5f * old.z) * f.viewSize.x, x, smoothstep(0.0f, 1.0f, t));
        }
        leap = 22.0f * t * (1.0f - t);
    }
    float bounce = f.paramSlots.w * f.playing * (2.8f * f.beat + sin(4.0f * f.time));
    float2 q = (p - float2(clamp(x, 20.0f, max(20.0f, f.viewSize.x - 20.0f)), top + 3.0f + leap + bounce)) / 0.68f;
    if (abs(q.x) > 28.0f || abs(q.y) > 24.0f) return float4(0.0f);

    // A tiny midnight-blue cat on a tilted orbit. The gold moon moves in
    // front of and behind its helmet as the cat follows the selected tab.
    float2 plane = float2(0.97f * q.x - 0.24f * q.y, 0.24f * q.x + 0.97f * q.y);
    float ring = coverage(abs(oval(plane, float2(23.0f, 7.5f))) - 0.72f);
    float angle = f.time * 1.9f;
    float moon = coverage(length(plane - float2(23.0f * cos(angle), 7.5f * sin(angle))) - 2.55f);
    float3 gold = float3(1.0f, 0.72f, 0.22f);
    float3 glow = f.paramSlots.rgb;
    float alpha = max(ring, moon);
    float3 ink = mix(glow, gold, moon);

    float2 a = float2(abs(q.x), q.y);
    float ear = max(max(a.x - 13.0f, 7.0f - a.y), 0.73f * (a.y - 15.0f) - a.x + 9.0f);
    ear = max(ear, a.y - 15.0f - 0.38f * (a.x - 13.0f));
    float face = min(oval(q, float2(15.0f, 12.8f)), ear);
    float3 fur = mix(float3(0.06f, 0.07f, 0.19f), float3(0.28f, 0.21f, 0.55f), saturate(q.y / 25.0f + 0.5f));
    fur = mix(fur, float3(1.0f, 0.46f, 0.59f), coverage(ear + 1.65f) * smoothstep(8.8f, 10.6f, q.y));
    float eye = oval(a - float2(5.9f, 1.2f), float2(1.65f, 2.75f));
    if (f.playing < 0.5f || fract(f.time * 0.31f) < 0.045f)
        eye = max(abs(a.y - 0.22f * (a.x - 5.9f) * (a.x - 5.9f)) - 0.62f, abs(a.x - 5.9f) - 2.4f);
    fur = mix(fur, glow, coverage(eye));
    fur = mix(fur, gold, coverage(a.x + abs(a.y + 1.9f) - 1.65f));
    fur = mix(fur, float3(0.93f, 0.44f, 0.58f), 0.55f * coverage(oval(a - float2(9.2f, -2.0f), float2(2.1f, 1.1f))));
    float border = coverage(face - 1.05f);
    ink = mix(ink, mix(glow, fur, coverage(face)), border);
    alpha = max(alpha, border);
    if (plane.y < 0.0f) ink = mix(ink, glow, ring);
    if (sin(angle) < 0.0f) ink = mix(ink, gold, moon);
    return float4(ink * alpha, alpha);
}

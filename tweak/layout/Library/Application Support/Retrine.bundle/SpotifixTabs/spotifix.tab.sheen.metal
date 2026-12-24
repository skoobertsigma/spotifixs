#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, playing, beat, beatCount;
    float4 color0, color1, barTab, barHits, paramSlots, elementRects[32];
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
    float remaining = max(f.barHits.x,max(f.barHits.y,f.barHits.z));
    float phase = f.playing>0.5f ? 0.18f+0.82f*smoothstep(0.0f,0.53f,1.0f-remaining) : fract(0.22f + f.time*0.31f);
    if (f.playing>0.5f && fract(f.beatCount*0.5f)>0.25f) phase = 1.0f-phase;
    float travel = f.barTab.z < 0.86f ? f.barTab.z / 0.86f : phase;
    if (f.barTab.z < 0.86f && f.barTab.x > f.barTab.y) travel = 1.0f - travel;
    float width = min(f.paramSlots.w*(1.0f+0.53f*f.beat), span.x * 0.6f);
    float offset = local.x - 0.58f * (local.y - 0.5f * span.y);
    float x = (offset - mix(-width - 16.0f, span.x + width + 16.0f, travel)) / width;
    float glare = 1.0f - smoothstep(0.0f, 1.0f, abs(x));
    float glint = 1.0f - smoothstep(0.0f, 0.10f, abs(x + 0.3f));
    float second = 1.0f - smoothstep(0.0f, 0.065f, abs(x - 0.32f));
    float3 tint = mix(f.color0.rgb,f.color1.rgb,smoothstep(-0.6f,0.6f,x));
    float3 ink = mix(tint, f.paramSlots.rgb, 0.1f * bevel);
    ink = mix(ink, float3(1.0f), 0.68f * glint);
    float alpha = rim * (0.12f + 0.4f*f.beat + 0.55f * glare) + (0.14f + 0.46f * bevel) * (glare + 0.6f * glint + 0.35f * second);
    alpha = min(0.95f, alpha) * clip;
    return float4(ink * alpha, alpha);
}

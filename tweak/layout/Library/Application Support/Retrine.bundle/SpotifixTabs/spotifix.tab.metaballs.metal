#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, time, bass;
    float4 color0, color1, paramSlots, barTab, elementRects[32];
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
    // Four pools anchored just outside the glass merge as they pass.
    // Compress their field vertically, leaving a clear band for the labels.
    float t = f.time * (0.54f * f.paramSlots.y);
    float4 phase = float4(0.0f, 1.7f, 3.2f, 5.1f) + t * float4(1.0f, -0.8f, 1.3f, -1.1f);
    float4 x = local.x - span.x * (0.5f + 0.46f * cos(phase));
    float4 y = (local.y - span.y * float4(1.0f,0.0f,1.0f,0.0f)) * 3.15f + 9.0f * sin(1.6f * phase);
    float4 field = (1420.0f + f.bass * 620.0f) / (x*x + y*y + 340.0f);
    float total = dot(field, float4(1.0f));
    float blend = (field.z + field.w) / total;
    float4 lit = f.elementRects[28];
    float dx = p.x - (lit.x + 0.5f * lit.z) * f.viewSize.x;
    total += (1.0f - smoothstep(0.0f, 1.1f, f.barTab.z)) * 1550.0f / (dx*dx + 12.0f*inset*inset + 360.0f);
    float3 ice = mix(float3(0.02f, 0.91f, 1.0f), f.color0.rgb, 0.17f);
    float3 berry = mix(float3(1.0f, 0.08f, 0.56f), f.color1.rgb, 0.17f);
    float3 ink = mix(ice, berry, smoothstep(0.24f, 0.76f, blend));
    ink = mix(ink, float3(0.48f,0.21f,1.0f), 0.84f * (1.0f - abs(2.0f*blend - 1.0f)));
    float body = smoothstep(0.42f, 1.85f, total);
    float lip = 1.0f - smoothstep(0.02f, 0.22f, abs(total - 1.15f));
    float alpha = (body * (0.14f + 0.56f * bevel) + lip * (0.08f + 0.42f * bevel)
                   + rim * (0.08f + 0.27f * body)) * f.paramSlots.x;
    ink = mix(ink, float3(1.0f), 0.28f * lip * bevel + 0.18f * rim);
    alpha = min(0.9f, alpha) * clip;
    return float4(ink * alpha, alpha);
}

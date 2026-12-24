#include <metal_stdlib>
using namespace metal;

vertex float4 cloverVertex(uint i [[vertex_id]]) {
    return float4(float2((i << 1) & 2u, i & 2u) * 2.0f - 1.0f, 0.0f, 1.0f);
}

struct Frame {
    float2 resolution, viewSize;
    float pixelRatio, level, playing, beat;
    float4 color0, color1, paramSlots, barTab, elementRects[32];
    float barRadii[32];
};

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]],
                               texture2d<float> cloverSoundTexture [[texture(3)]]) {
    float2 p = float2(pos.x, f.resolution.y - pos.y) / f.pixelRatio;
    int island = 16 + int(f.elementRects[17].z > 0.0f && p.x >= f.elementRects[17].x * f.viewSize.x);
    float4 glass = f.elementRects[island];
    if (glass.z <= 0.0f) return float4(0.0f);
    float2 h = glass.zw * f.viewSize * 0.5f;
    float2 center = glass.xy * f.viewSize + h;
    float radius = f.barRadii[island] > 0.0f ? f.barRadii[island] : min(h.x, h.y);
    float2 q = abs(p - center) - h + radius;
    float d = length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - radius;
    // Reserve the narrow lower lip of each separate piece of glass. Never
    // draw through the label baseline, including during a full-scale pulse.
    float fromBottom = p.y - (center.y - h.y);
    float band = min(9.0f, h.y * 0.31f);
    if (d >= 0.0f || fromBottom >= band) return float4(0.0f);
    constexpr sampler sampleWave(coord::normalized, filter::linear, address::clamp_to_edge);
    // Row one of the shared 256 x 2 sound texture holds the signed waveform.
    float u = p.x / f.viewSize.x;
    float wave = cloverSoundTexture.sample(sampleWave, float2(u, 0.75f), level(0.0f)).r;
    // A tab tap sends a visible pulse along the baseline even in silence.
    float4 tab = f.elementRects[28];
    float pulse = 0.0f;
    if (f.barTab.z < 1.4f) {
        float dx = abs(p.x - (tab.x + 0.5f * tab.z) * f.viewSize.x) - f.barTab.z * 310.0f;
        pulse = sin(dx * 0.18f) * (1.0f - smoothstep(0.0f, 56.0f, abs(dx)));
    }
    float signal = clamp(wave*f.playing*(1.5f+1.1f*f.beat)+pulse,-1.0f,1.0f);
    float y = band * (0.49f + 0.41f * signal * f.paramSlots.w);
    float dist = abs(fromBottom - y);
    float trace = 1.0f - smoothstep(0.3f, 1.55f, dist);
    float glow = 1.0f - smoothstep(0.0f, 4.6f, dist);
    float taper = smoothstep(0.0f, 0.8f, -d) * smoothstep(0.0f, 1.2f, band - fromBottom);
    float alpha = min(1.0f, 0.62f * trace + glow * (0.18f + 0.16f * f.level + 0.57f*f.beat)) * taper;
    float3 ink = mix(mix(f.color0.rgb,f.color1.rgb,u),f.paramSlots.rgb,0.08f);
    ink = mix(ink, float3(1.0f), 0.36f * abs(signal) * trace);
    return float4(ink * alpha, alpha);
}
